-- Revisão contra a especificação, seções 7 e 8 (compras e departamento pessoal).

-- 8.2 "O mesmo modelo de fluxo serve para demissão (pedido da obra → DP) e para transferência entre obras": a obra pede, o DP transfere.
alter table colaboradores add column transf_pedida_em timestamptz, add column transf_pedida_por text, add column transf_pedida_motivo text,
  add column transf_pedida_obra uuid references obras(id) on delete set null;
create index ix_colaboradores_transf_pedida_obra_fkey on colaboradores (transf_pedida_obra) where transf_pedida_obra is not null;

-- 8.7 Alojamento: "contrato de cada imóvel: locador, uso, vagas, valor mensal"
alter table alojamentos add column uso text;

CREATE OR REPLACE FUNCTION public.colaborador_transicao(p_id uuid, p_acao text, p_dados jsonb DEFAULT '{}'::jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c colaboradores; p perfil_t := meu_perfil(); novo text; falta int; v_data date; v_obra uuid;
begin
  select * into c from colaboradores where id = p_id for update;
  if not found or not acesso_pessoal(c.obra_id) then raise exception 'Colaborador não encontrado.'; end if;
  perform set_config('app.rpc', '1', true);
  if p_acao = 'enviar' and c.situacao in ('em_levantamento','devolvida') and p in ('adm','diretor','dp') then
    select count(*) into falta from generate_series(1, 14) d
      where not exists (select 1 from admissao_docs x where x.colaborador_id = p_id and x.doc = d and (x.path is not null or x.nao_aplica));
    if falta > 0 then raise exception 'Faltam % documento(s) do checklist admissional.', falta; end if;
    if coalesce((select salario from colaborador_privado where colaborador_id = p_id), 0) <= 0 then
      raise exception 'Informe o salário antes de enviar ao DP.'; end if;
    if length(regexp_replace(coalesce((select cpf from colaborador_privado where colaborador_id = p_id), ''), '\D', '', 'g')) <> 11 then
      raise exception 'Informe o CPF (11 dígitos) antes de enviar ao DP.'; end if;
    if (select exige_cnh from funcoes where id = c.funcao_id) and not exists (select 1 from admissao_docs x where x.colaborador_id = p_id and x.doc = 12 and x.path is not null) then
      raise exception 'A função deste colaborador exige CNH: anexe o documento (não vale "não se aplica").'; end if;
    novo := 'enviada_dp';
    update colaboradores set situacao = novo, motivo = null where id = p_id;
  elsif p_acao = 'conferir' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    novo := 'enviada_dp';
    update colaboradores set dp_conferida_em = now(), dp_conferida_por = meu_nome() where id = p_id;
    perform notificar('adm', null, c.obra_id, 'Documentação da admissão conferida pelo DP', c.nome || ' · em registro no eSocial', 'colaboradores');
  elsif p_acao = 'devolver' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    if coalesce(trim(p_dados->>'motivo'), '') = '' then raise exception 'Informe o motivo da devolução.'; end if;
    novo := 'devolvida';
    update colaboradores set situacao = novo, motivo = p_dados->>'motivo', dp_conferida_em = null, dp_conferida_por = null where id = p_id;
  elsif p_acao = 'finalizar' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    if coalesce(trim(p_dados->>'chapa'), '') = '' or (p_dados->>'admissao') is null then
      raise exception 'Informe a matrícula (chapa) e a data de admissão.'; end if;
    if coalesce(trim(p_dados->>'recibo'), '') = '' then raise exception 'Informe o número do recibo do eSocial da admissão.'; end if;
    novo := 'ativo';
    update colaboradores set situacao = novo, chapa = trim(p_dados->>'chapa'), admissao = (p_dados->>'admissao')::date,
           esocial_recibo = nullif(trim(p_dados->>'recibo'), ''), motivo = null where id = p_id;
  elsif p_acao = 'pedir_demissao' and c.situacao = 'ativo' and p in ('adm','engenheiro','diretor') then
    if coalesce(trim(p_dados->>'motivo'), '') = '' then raise exception 'Informe o motivo do pedido de demissão.'; end if;
    novo := 'ativo';
    update colaboradores set demissao_pedida_em = now(), demissao_pedida_por = meu_nome(), demissao_pedida_motivo = trim(p_dados->>'motivo') where id = p_id;
    perform notificar('dp', null, c.obra_id, 'Demissão pedida pela obra', c.nome || ' · ' || trim(p_dados->>'motivo'), 'colaboradores');
  elsif p_acao = 'pedir_transferencia' and c.situacao = 'ativo' and p in ('adm','engenheiro','diretor') then
    v_obra := nullif(p_dados->>'obra_id', '')::uuid;
    if coalesce(trim(p_dados->>'motivo'), '') = '' then raise exception 'Informe o motivo do pedido de transferência.'; end if;
    if v_obra is null or v_obra = c.obra_id or not exists (select 1 from obras where id = v_obra) then raise exception 'Escolha a obra de destino (diferente da atual).'; end if;
    novo := 'ativo';
    update colaboradores set transf_pedida_em = now(), transf_pedida_por = meu_nome(), transf_pedida_motivo = trim(p_dados->>'motivo'), transf_pedida_obra = v_obra where id = p_id;
    perform notificar('dp', null, c.obra_id, 'Transferência pedida pela obra', c.nome || ' → ' || (select o.codigo from obras o where o.id = v_obra) || ' · ' || trim(p_dados->>'motivo'), 'colaboradores');
  elsif p_acao = 'desligar' and c.situacao = 'ativo' and p in ('dp','diretor') then
    if (p_dados->>'demissao') is null then raise exception 'Informe a data de demissão.'; end if;
    if coalesce(trim(p_dados->>'recibo'), '') = '' then raise exception 'Informe o número do recibo do eSocial do desligamento.'; end if;
    if (p_dados->>'demissao')::date < c.admissao then raise exception 'A data de demissão não pode ser anterior à admissão.'; end if;
    if exists (select 1 from ponto_dias pd where pd.colaborador_id = p_id and pd.data > (p_dados->>'demissao')::date and pd.tipo in ('T','DT')) then
      raise exception 'Há dia trabalhado lançado no ponto depois de %: corrija o ponto ou a data de demissão.', to_char((p_dados->>'demissao')::date, 'DD/MM/YYYY'); end if;
    novo := 'desligado';
    update colaboradores set situacao = novo, demissao = (p_dados->>'demissao')::date, motivo = p_dados->>'motivo', esocial_recibo_deslig = nullif(trim(p_dados->>'recibo'), '') where id = p_id;
    perform notificar('adm', null, c.obra_id, 'Desligamento registrado pelo DP', c.nome || ' · último dia ' || to_char((p_dados->>'demissao')::date, 'DD/MM/YYYY'), 'colaboradores');
  elsif p_acao = 'transferir' and c.situacao = 'ativo' and p in ('dp','diretor') then
    v_obra := (p_dados->>'obra_id')::uuid; v_data := coalesce((p_dados->>'data')::date, current_date);
    if v_obra is null or v_obra = c.obra_id or not exists (select 1 from obras where id = v_obra) then raise exception 'Escolha a obra de destino (diferente da atual).'; end if;
    if v_data < c.admissao then raise exception 'A data da transferência não pode ser anterior à admissão.'; end if;
    if v_data > current_date then raise exception 'A transferência é registrada no dia em que passa a valer: a data não pode ser futura.'; end if;
    if nullif(p_dados->>'equipe_id', '') is not null and not exists (select 1 from equipes e where e.id = (p_dados->>'equipe_id')::uuid and e.obra_id = v_obra) then
      raise exception 'A equipe escolhida não é da obra de destino.'; end if;
    if exists (select 1 from ponto_dias where colaborador_id = p_id and obra_id = c.obra_id and data >= v_data) then
      raise exception 'Há ponto lançado na obra atual a partir de %; a transferência vale a partir do dia seguinte ao último ponto.', to_char(v_data, 'DD/MM/YYYY'); end if;
    novo := 'ativo';
    insert into colab_transferencias (colaborador_id, de_obra, para_obra, data) values (p_id, c.obra_id, v_obra, v_data);
    update colaboradores set obra_id = v_obra, equipe_id = nullif(p_dados->>'equipe_id', '')::uuid,
      transf_pedida_em = null, transf_pedida_por = null, transf_pedida_motivo = null, transf_pedida_obra = null where id = p_id;
    perform notificar('adm', null, v_obra, 'Colaborador transferido para esta obra', c.nome || ' · a partir de ' || to_char(v_data, 'DD/MM/YYYY'), 'colaboradores');
    perform notificar('adm', null, c.obra_id, 'Colaborador transferido para outra obra', c.nome || ' · a partir de ' || to_char(v_data, 'DD/MM/YYYY'), 'colaboradores');
  else
    raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, c.situacao;
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $function$;

-- 7.2 "Negociações de preço seguem a mesma aprovação engenheiro → diretor antes de valer": passa a ser o padrão (a regra continua podendo ser desligada).
CREATE OR REPLACE FUNCTION public.negociacao_aplicar(p_id uuid, p_recurso uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n negociacoes_preco; v_onde text; v_antes numeric;
begin
  select * into n from negociacoes_preco where id = p_id for update;
  if not found or meu_perfil() not in ('engenheiro','diretor') or not acesso_obra(n.obra_id) then raise exception 'Negociação não encontrada.'; end if;
  if n.aplicada_em is not null then raise exception 'Negociação já aplicada.'; end if;
  if n.aplica = 'historico' then raise exception 'Esta negociação é só histórico: mude “onde se aplica” para planejamento ou projeção.'; end if;
  if regra_b('negociacao_exige_aprovacao', true, n.obra_id) and n.aprovada_em is null then raise exception 'Pela regra da empresa, a negociação precisa da aprovação do diretor antes de ser aplicada.'; end if;
  if n.validade is not null and n.validade < current_date then raise exception 'A negociação venceu em %.', to_char(n.validade, 'DD/MM/YYYY'); end if;
  perform set_config('app.rpc', '1', true);
  if n.aplica = 'planejamento' then
    select r.preco, 'planejamento ' || p.ano || ' v' || p.versao || ' · ' || s.servico || ' · ' || r.descricao into v_antes, v_onde
    from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id join planejamentos p on p.id = s.plan_id where r.id = p_recurso and p.obra_id = n.obra_id and p.status = 'rascunho';
    if not found then raise exception 'Escolha um recurso de um planejamento em rascunho desta obra (o plano aprovado é congelado: crie uma nova versão).'; end if;
    update plan_recursos set preco = n.preco_negociado where id = p_recurso;
  else
    select r.preco, 'projeção ' || p.numero || ' de ' || p.ano || ' · ' || s.servico || ' · ' || r.descricao into v_antes, v_onde
    from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id join projecoes p on p.id = s.projecao_id where r.id = p_recurso and p.obra_id = n.obra_id and p.status = 'rascunho';
    if not found then raise exception 'Escolha um recurso da cópia do plano de uma projeção em rascunho desta obra.'; end if;
    update projecao_recursos set preco = n.preco_negociado where id = p_recurso;
  end if;
  update negociacoes_preco set aplicada_em = now(), aplicada_onde = v_onde || ' (de ' || coalesce(v_antes::text, '—') || ' para ' || n.preco_negociado || ')', preco_anterior = coalesce(preco_anterior, v_antes) where id = p_id;
  perform set_config('app.rpc', '', true);
  return v_onde;
end $function$;

CREATE OR REPLACE FUNCTION public.fn_alim_trava()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n alim_nf; v_nf numeric; v_ap numeric; tol numeric; v_mm numeric;
begin
  if new.status = old.status or old.status not in ('aguardando_engenheiro','aguardando_diretor') or new.status not in ('aguardando_diretor','aprovada') then return new; end if;
  select * into n from alim_nf where compra_id = new.id;
  if not found then
    if auth.uid() is not null and exists (select 1 from compra_itens i where i.compra_id = new.id and i.cc in (select codigo from centros_custo where nome ilike 'Alimenta%')) then
      raise exception 'Nota de alimentação sem período: vincule a nota ao período de refeições na tela Alimentação antes de aprovar, para conferir com o ponto.'; end if;
    return new;
  end if;
  if coalesce(trim(n.justificativa), '') <> '' then return new; end if;
  select coalesce(sum(i.valor_total), 0) into v_nf from compra_itens i where (i.compra_id = new.id or i.compra_id in (select c2.id from compras c2 join alim_nf n2 on n2.compra_id = c2.id
      where c2.obra_id = new.obra_id and c2.fornecedor_id = new.fornecedor_id and c2.id <> new.id and c2.status not in ('cancelada','rascunho','devolvida') and n2.ini <= n.fim and n2.fim >= n.ini)) and i.cc in (select codigo from centros_custo where nome ilike 'Alimenta%');
  select coalesce(sum(round(x.qtd * coalesce(x.preco, 0), 2)), 0) into v_ap from (
    select count(*) qtd, k.preco from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
    cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, ok)
    cross join lateral alim_regra(new.obra_id, pd.data, r.refeicao, coalesce(pd.equipe_id, c.equipe_id)) k
    where pd.obra_id = new.obra_id and pd.data between n.ini and n.fim and r.ok and k.fornecedor_id = new.fornecedor_id group by k.preco) x;
  select sum(round(r.qtd * coalesce(k.preco, 0), 2)) into v_mm
  from alim_marmitas a cross join lateral (values ('cafe', a.cafe), ('almoco', a.almoco), ('lanche', a.lanche), ('jantar', a.jantar)) r(refeicao, qtd)
  cross join lateral alim_regra(new.obra_id, a.data, r.refeicao, a.equipe_id) k
  where a.obra_id = new.obra_id and a.data between n.ini and n.fim and r.qtd > 0 and k.fornecedor_id = new.fornecedor_id;
  if v_mm is not null and abs(v_mm - v_ap) > round(greatest(v_mm, v_ap) * coalesce((select alim_tolerancia_pct from ponto_config where obra_id = new.obra_id), 0) / 100, 2) then
    raise exception 'As marmitas lançadas para este fornecedor no período (%) diferem das refeições marcadas no ponto (%). Acerte o ponto ou as marmitas, ou registre a justificativa na tela Alimentação.',
      translate(to_char(v_mm, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(v_ap, 'FM999,999,990.00'), ',.', '.,');
  end if;
  v_ap := v_ap + coalesce((select sum(x.valor) from alim_taxas x where x.obra_id = new.obra_id and x.fornecedor_id = new.fornecedor_id and x.data between n.ini and n.fim and x.autorizado_em is not null), 0);
  select alim_tolerancia_pct into tol from ponto_config where obra_id = new.obra_id;
  -- 8.6 "Diferença acima de um limite bloqueia a aprovação até ser justificada": vale para a nota acima e para a nota abaixo do apurado
  if v_nf < round(v_ap * (1 - coalesce(tol, 0) / 100), 2) then
    raise exception 'Nota de alimentação abaixo do apurado no ponto: nota (somada às outras do fornecedor no mesmo período) % × refeições marcadas % (tolerância de % por cento). Confira se falta nota do período ou se há refeição marcada a mais, ou registre a justificativa na tela Alimentação.',
      translate(to_char(v_nf, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(v_ap, 'FM999,999,990.00'), ',.', '.,'), coalesce(tol, 0);
  end if;
  if v_nf > round(v_ap * (1 + coalesce(tol, 0) / 100), 2) then
    raise exception 'Nota de alimentação acima do apurado no ponto: nota (somada às outras do fornecedor no mesmo período) % × refeições marcadas % (tolerância de % por cento). Corrija a nota ou registre a justificativa na tela Alimentação.',
      translate(to_char(v_nf, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(v_ap, 'FM999,999,990.00'), ',.', '.,'), coalesce(tol, 0);
  end if;
  return new;
end $function$;

-- 8.1 O DP da sede fecha o pessoal de todas as obras: avisos quando a obra aprova o ponto e quando o engenheiro aprova um DGP
create function fn_ponto_periodo_notifica() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'aprovado' and old.status is distinct from 'aprovado' then
    perform notificar('dp', null, new.obra_id, 'Ponto do mês aprovado pela obra', 'Competência ' || to_char(new.competencia, 'MM/YYYY') || ': pronto para a folha.', 'folha');
  elsif new.status = 'enviado' and old.status is distinct from 'enviado' then
    perform notificar('engenheiro', null, new.obra_id, 'Ponto do mês enviado para aprovação', 'Competência ' || to_char(new.competencia, 'MM/YYYY') || '.', 'ponto');
  elsif new.status = 'aberto' and old.status in ('enviado','aprovado') then
    perform notificar('adm', null, new.obra_id, 'Ponto do mês devolvido', 'Competência ' || to_char(new.competencia, 'MM/YYYY') || coalesce(': ' || nullif(trim(new.motivo), ''), '') , 'ponto');
  end if;
  return new;
end $$;
create trigger trg_notifica after update of status on ponto_periodos for each row execute function fn_ponto_periodo_notifica();

create function fn_dgp_notifica() returns trigger language plpgsql security definer set search_path = public as $$
declare v_nome text;
begin
  if new.status is not distinct from old.status then return new; end if;
  select nome into v_nome from colaboradores where id = new.colaborador_id;
  if new.status = 'aguardando_dp' then perform notificar('dp', null, new.obra_id, 'DGP aprovado pelo engenheiro', coalesce(v_nome, '') || ' · ' || to_char(new.competencia_ref, 'MM/YYYY'), 'dgp');
  elsif new.status = 'devolvido' then perform notificar('adm', null, new.obra_id, 'DGP devolvido', coalesce(v_nome, '') || coalesce(' · ' || nullif(trim(new.motivo_devolucao), ''), ''), 'dgp');
  end if;
  return new;
end $$;
create trigger trg_notifica after update of status on dgp for each row execute function fn_dgp_notifica();
revoke all on function fn_ponto_periodo_notifica() from public, anon, authenticated;
revoke all on function fn_dgp_notifica() from public, anon, authenticated;

-- painel do DP: a situação do pessoal de todas as obras numa competência (só DP e diretor)
create function dp_painel(p_comp date) returns table (obra_id uuid, codigo text, nome text, ativos int, admissoes int, demissoes_pedidas int, transf_pedidas int,
  ponto_status text, dgp_aguardando int, dgp_programados int, folha_itens int, folha_liquido numeric)
language sql stable security definer set search_path = public as $$
  select o.id, o.codigo, o.nome,
    (select count(*)::int from colaboradores c where c.obra_id = o.id and c.situacao = 'ativo'),
    (select count(*)::int from colaboradores c where c.obra_id = o.id and c.situacao = 'enviada_dp'),
    (select count(*)::int from colaboradores c where c.obra_id = o.id and c.situacao = 'ativo' and c.demissao_pedida_em is not null),
    (select count(*)::int from colaboradores c where c.obra_id = o.id and c.situacao = 'ativo' and c.transf_pedida_em is not null),
    coalesce((select pp.status from ponto_periodos pp where pp.obra_id = o.id and pp.competencia = date_trunc('month', p_comp)::date), 'aberto'),
    (select count(*)::int from dgp d where d.obra_id = o.id and d.status = 'aguardando_dp'),
    (select count(*)::int from dgp d where d.obra_id = o.id and d.status = 'programado'),
    (select count(*)::int from folha_itens fi where fi.obra_id = o.id and fi.competencia = date_trunc('month', p_comp)::date),
    (select coalesce(sum(fi.liquido), 0) from folha_itens fi where fi.obra_id = o.id and fi.competencia = date_trunc('month', p_comp)::date)
  from obras o
  where meu_perfil() in ('dp','diretor')
  order by o.codigo
$$;
revoke all on function dp_painel(date) from public, anon;
grant execute on function dp_painel(date) to authenticated;

notify pgrst, 'reload schema';
