-- Funcionalidades necessárias, seção 5: cálculos automáticos.
-- 5.2 valor da viagem pelo preço contratado; 5.3 pagamento por produção em m³ (largura × espessura × extensão), filtrado pelo equipamento do contrato;
-- 5.6 eficiência = executado ÷ planejado, com a programação do dia; 5.7 medição do terceiro = apurado + créditos − adiantamentos e descontos.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- ───────────── 5.7 créditos, adiantamentos e descontos da medição do terceiro ─────────────
alter table terc_medicoes add column creditos numeric not null default 0, add column adiantamentos numeric not null default 0, add column descontos numeric not null default 0;

create table terc_medicao_ajustes (
  id uuid primary key default gen_random_uuid(),
  medicao_id uuid not null references terc_medicoes(id) on delete cascade,
  tipo text not null check (tipo in ('credito','adiantamento','desconto')),
  descricao text not null check (length(trim(descricao)) > 0),
  valor numeric not null check (valor > 0),
  data date,
  origem text not null default 'manual',      -- as próximas etapas (requisições, abastecimentos, manutenções) preenchem sozinhas
  ref_id uuid,
  por text default meu_nome(), em timestamptz not null default now()
);
create index on terc_medicao_ajustes (medicao_id);
revoke all on terc_medicao_ajustes from anon, authenticated; grant select, insert, update, delete on terc_medicao_ajustes to authenticated;
alter table terc_medicao_ajustes enable row level security;
create policy sel on terc_medicao_ajustes for select to authenticated using (exists (select 1 from terc_medicoes m where m.id = terc_medicao_ajustes.medicao_id));
create policy esc on terc_medicao_ajustes for all to authenticated
  using (eh('diretor','engenheiro','controller') and exists (select 1 from terc_medicoes m where m.id = terc_medicao_ajustes.medicao_id))
  with check (eh('diretor','engenheiro','controller') and exists (select 1 from terc_medicoes m where m.id = terc_medicao_ajustes.medicao_id));
create trigger trg_guard before insert or update or delete on terc_medicao_ajustes for each row execute function fn_terc_guard();
create trigger trg_audit after insert or update or delete on terc_medicao_ajustes for each row execute function fn_audit();

create or replace function terc_medicao_transicao(p_id uuid, p_acao text, p_motivo text default null)
returns text language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; c terc_contratos; p perfil_t := meu_perfil(); v_bruto numeric; v_ret numeric; fim date; x record; novo text;
        v_cred numeric; v_adi numeric; v_desc numeric; v_liq numeric; v_serv text; v_cc text; v_forn text; v_ref text;
begin
  select * into m from terc_medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) then raise exception 'Medição não encontrada.'; end if;
  select * into c from terc_contratos where id = m.contrato_id;
  if p_acao in ('devolver','cancelar') and coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  fim := (m.competencia + interval '1 month - 1 day')::date;
  select coalesce(sum(round(mi.quantidade * i.preco, 2)), 0) into v_bruto from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = p_id;
  v_ret := round(v_bruto * (c.ret_iss_pct + c.ret_inss_pct + c.caucao_pct) / 100, 2);
  -- valor a pagar = apurado − retenções + créditos − adiantamentos − descontos
  select coalesce(sum(a.valor) filter (where a.tipo = 'credito'), 0), coalesce(sum(a.valor) filter (where a.tipo = 'adiantamento'), 0), coalesce(sum(a.valor) filter (where a.tipo = 'desconto'), 0)
    into v_cred, v_adi, v_desc from terc_medicao_ajustes a where a.medicao_id = p_id;
  v_liq := v_bruto - v_ret + v_cred - v_adi - v_desc;

  if p_acao = 'enviar' and m.status in ('rascunho','devolvida') and p in ('controller','engenheiro','diretor') then
    if c.status <> 'aprovado' then raise exception 'O contrato precisa estar aprovado pelo diretor (e não encerrado).'; end if;
    if v_bruto <= 0 then raise exception 'Informe a quantidade medida de ao menos um item.'; end if;
    if v_liq < 0 then raise exception 'Os adiantamentos e descontos (R$ %) passam do valor a pagar desta medição (R$ %). Deixe a diferença para a próxima medição.',
      to_char(v_adi + v_desc, 'FM999G999G990D00'), to_char(v_bruto - v_ret + v_cred, 'FM999G999G990D00'); end if;
    if m.competencia < date_trunc('month', c.inicio) or (c.fim is not null and m.competencia > c.fim) then raise exception 'A competência está fora da vigência do contrato.'; end if;
    if m.anexo_path is null then raise exception 'Anexe o documento do terceiro (medição assinada, NF ou recibo) antes de enviar.'; end if;
    for x in select s.descricao, s.saldo, s.em_aprovacao, mi.quantidade from terc_saldos(m.contrato_id) s join terc_medicao_itens mi on mi.item_id = s.item_id and mi.medicao_id = p_id loop
      if x.quantidade > x.saldo - x.em_aprovacao then
        raise exception 'A quantidade de "%" (%) passa do saldo do contrato (% , já descontado o que está em aprovação).', x.descricao, x.quantidade, x.saldo - x.em_aprovacao; end if;
    end loop;
    novo := 'aguardando_engenheiro';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := 'aguardando_diretor';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_diretor' and p = 'diretor' then
    if mes_fechado(m.obra_id, fim) then raise exception 'O mês desta medição já está fechado; reabra o mês para lançar o custo.'; end if;
    novo := 'aprovada';
  elsif p_acao = 'devolver' and ((m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor')) or (m.status = 'aguardando_diretor' and p = 'diretor')) then novo := 'devolvida';
  elsif p_acao = 'cancelar' and m.status in ('rascunho','devolvida') and p in ('controller','engenheiro','diretor') then novo := 'cancelada';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, m.status; end if;

  perform set_config('app.rpc', '1', true);
  update terc_medicoes set status = novo, motivo = case when p_acao in ('devolver','cancelar') then p_motivo else motivo end, bruto = v_bruto, retencoes = v_ret,
    creditos = v_cred, adiantamentos = v_adi, descontos = v_desc, liquido = v_liq,
    aprovado_por = case when novo = 'aprovada' then meu_nome() else aprovado_por end, aprovado_em = case when novo = 'aprovada' then now() else aprovado_em end where id = p_id;
  if novo = 'aprovada' then   -- custo pelo bruto, por serviço e centro de custo, na competência da medição
    select razao into v_forn from fornecedores where id = c.fornecedor_id;
    v_ref := coalesce(m.documento, 'Medição de terceiro ' || to_char(m.competencia, 'MM/YYYY'));
    insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref, fornecedor_id, terc_medicao_id)
    select m.obra_id, fim, i.servico, i.cc, 'terceiro', v_forn || ' · ' || string_agg(i.descricao, ', '),
           sum(round(mi.quantidade * i.preco, 2)), v_ref, c.fornecedor_id, p_id
    from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = p_id group by i.servico, i.cc;
    -- créditos somam no custo; descontos só abatem o custo se a regra da obra mandar (padrão: abatem só o valor a pagar). Adiantamento nunca é custo.
    select i.servico, i.cc into v_serv, v_cc from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = p_id order by mi.quantidade * i.preco desc, i.descricao limit 1;
    if v_cred > 0 then
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref, fornecedor_id, terc_medicao_id)
      select m.obra_id, fim, v_serv, v_cc, 'terceiro', v_forn || ' · créditos da medição: ' || string_agg(a.descricao, ', ' order by a.em), v_cred, v_ref, c.fornecedor_id, p_id
      from terc_medicao_ajustes a where a.medicao_id = p_id and a.tipo = 'credito';
    end if;
    if v_desc > 0 and coalesce(regra('medicao_desconto_custo', m.obra_id) #>> '{}', 'nao') = 'abate' then
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref, fornecedor_id, terc_medicao_id)
      select m.obra_id, fim, v_serv, v_cc, 'terceiro', v_forn || ' · descontos da medição: ' || string_agg(a.descricao, ', ' order by a.em), -v_desc, v_ref, c.fornecedor_id, p_id
      from terc_medicao_ajustes a where a.medicao_id = p_id and a.tipo = 'desconto';
    end if;
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

-- ───────────── 5.2 valor da viagem pelo preço contratado ─────────────
-- preço do item do contrato aprovado do transportador para a forma de pagamento do veículo; sem contrato, vale o cadastro
create function terc_preco_base(p_obra uuid, p_forn uuid, p_modal text, p_ini date, p_fim date) returns numeric
language sql stable security definer set search_path = public as $$
  select i.preco from terc_contratos c join terc_itens i on i.contrato_id = c.id
  where c.obra_id = p_obra and c.fornecedor_id = p_forn and c.status = 'aprovado' and c.inicio <= p_fim and (c.fim is null or c.fim >= p_ini)
    and i.base = case coalesce(p_modal, 'momento') when 'viagem' then 'viagens' when 'diaria' then 'diarias' when 'hora' then 'horas' else 'momento' end and i.preco > 0
  order by c.inicio desc, i.preco desc limit 1
$$;
revoke all on function terc_preco_base(uuid, uuid, text, date, date) from public, anon, authenticated;

create function viagem_preco(p_obra uuid, p_veiculo uuid, p_data date)
returns table (modalidade text, preco numeric, unidade text, origem text)
language sql stable security definer set search_path = public as $$
  with v as (select vt.id, vt.fornecedor_id, vt.preco, coalesce(vt.modalidade, 'momento') modal, terc_preco_base(p_obra, vt.fornecedor_id, vt.modalidade, p_data, p_data) pc
             from veiculos_terceiros vt where vt.id = p_veiculo)
  select v.modal, coalesce(v.pc, case when v.modal = 'momento' then coalesce(nullif(v.preco, 0), f.preco_km) else v.preco end),
         case v.modal when 'viagem' then 'viagem' when 'diaria' then 'diária' when 'hora' then 'hora' else coalesce(f.preco_km_unidade, 'm³·km') end,
         case when v.pc is not null then 'contrato aprovado do transportador' when v.modal = 'momento' and coalesce(v.preco, 0) = 0 then 'cadastro do fornecedor' else 'cadastro do veículo' end
  from v left join fornecedores f on f.id = v.fornecedor_id
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
$$;
revoke all on function viagem_preco(uuid, uuid, date) from public, anon; grant execute on function viagem_preco(uuid, uuid, date) to authenticated;

-- o resumo de carreteiros passa a usar o mesmo preço contratado
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure,
  $a$case when v.modal = 'momento' then coalesce(nullif(max(v.vpreco), 0), (select f3.preco_km from fornecedores f3 where f3.id = v.forn)) else coalesce(max(v.vpreco), 0) end preco,$a$,
  $a$coalesce(terc_preco_base(p_obra, v.forn, v.modal, p_ini, p_fim), case when v.modal = 'momento' then coalesce(nullif(max(v.vpreco), 0), (select f3.preco_km from fornecedores f3 where f3.id = v.forn)) else coalesce(max(v.vpreco), 0) end) preco,$a$);

-- ───────────── 5.3 pagamento por produção e frete das entradas na medição ─────────────
alter table terc_itens drop constraint terc_itens_base_check;
alter table terc_itens add constraint terc_itens_base_check check (base in ('viagens','momento','volume','diarias','horas','producao','producao_volume','mensal','ticket_momento','ticket_viagens'));

-- a ficha conferida leva o equipamento para a produção (recicladora, fresadora), para o pagamento por produção do contrato dele
select pg_temp._troca('ficha_conferir_ext(uuid, numeric, text, text, jsonb)'::regprocedure,
  $a$usina_id = nullif(p_extra->>'usina_id', '')::uuid where id = pid;$a$,
  $a$usina_id = nullif(p_extra->>'usina_id', '')::uuid,
      equipamento_id = coalesce((select e.id from equipamentos e where e.id = nullif(p_extra->>'equipamento_id', '')::uuid and e.obra_id = f.obra_id), equipamento_id) where id = pid;$a$);

create or replace function terc_sugestao(p_medicao uuid)
returns table (item_id uuid, quantidade numeric, origem text)
language sql stable security definer set search_path = public as $$
  with m as (select tm.id, tm.obra_id, tm.contrato_id, tm.competencia, (tm.competencia + interval '1 month - 1 day')::date fim_mes, c.fornecedor_id, c.inicio c_ini, c.fim c_fim, c.equipamento_id eq,
                    (select e.codigo from equipamentos e where e.id = c.equipamento_id) eq_cod, coalesce(o.estaca_m, 20) est_m
             from terc_medicoes tm join terc_contratos c on c.id = tm.contrato_id join obras o on o.id = tm.obra_id where tm.id = p_medicao),
  car as (select coalesce(sum(r.viagens), 0) viagens, coalesce(sum(r.momento), 0) momento, coalesce(sum(r.volume), 0) volume, coalesce(sum(r.dias), 0) dias, coalesce(sum(r.horas), 0) horas
          from m, carreteiros_resumo(m.obra_id, m.competencia, m.fim_mes) r where r.fornecedor_id = m.fornecedor_id),
  -- entradas por ticket transportadas por este terceiro, contratadas pela obra
  tk as (select count(e.id) n, coalesce(sum(e.quantidade * e.distancia_km), 0) mom
         from m left join entradas_material e on e.obra_id = m.obra_id and e.transporte = 'obra' and e.transportador_id = m.fornecedor_id and e.data between m.competencia and m.fim_mes),
  -- produção do mês; com equipamento no contrato, só os lançamentos dele ou, sem equipamento no lançamento, os dos dias em que ele foi apontado no serviço
  pr as (select p.servico, p.unidade, p.quantidade,
                coalesce((select sum(abs(t.estaca_fim - t.estaca_ini) * m.est_m * t.largura * t.espessura) from producao_trechos t where t.producao_id = p.id),
                         abs(p.estaca_fim - p.estaca_ini) * m.est_m * p.largura * p.espessura, case when un_norm(p.unidade) = 'm3' then p.quantidade end, 0) vol
         from m join producao p on p.obra_id = m.obra_id and p.data between m.competencia and m.fim_mes
         where m.eq is null or p.equipamento_id = m.eq
            or (p.equipamento_id is null and exists (select 1 from equip_apontamentos a where a.equipamento_id = m.eq and a.data = p.data and a.servico = p.servico and a.horas_trab > 0)))
  select i.id,
         round(case i.base when 'viagens' then car.viagens when 'momento' then car.momento when 'volume' then car.volume when 'diarias' then car.dias when 'horas' then car.horas
               when 'ticket_momento' then tk.mom when 'ticket_viagens' then tk.n
               when 'mensal' then greatest(0, (least(coalesce(m.c_fim, 'infinity'::date), m.fim_mes) - greatest(m.c_ini, m.competencia) + 1))::numeric / extract(day from m.fim_mes)
               when 'producao_volume' then (select coalesce(sum(pr.vol), 0) from pr where pr.servico = i.servico)
               else (select coalesce(sum(pr.quantidade), 0) from pr where pr.servico = i.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(i.unidade, ''))) end, 4),
         case when i.base = 'producao' then 'produção do mês no serviço ' || i.servico || coalesce(' · equipamento ' || m.eq_cod, '')
              when i.base = 'producao_volume' then 'largura × espessura × extensão da produção do mês no serviço ' || i.servico || coalesce(' · equipamento ' || m.eq_cod, '')
              when i.base = 'mensal' then 'dias de vigência do contrato no mês'
              when i.base in ('ticket_momento','ticket_viagens') then 'entradas por ticket do mês transportadas por este terceiro'
              else 'fichas de viagens conferidas do mês' end
  from m join terc_itens i on i.contrato_id = m.contrato_id cross join car cross join tk
  where i.base is not null and acesso_obra(m.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

-- ───────────── 5.6 eficiência = executado ÷ planejado ─────────────
create table producao_plano_dia (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  servico text not null references servicos(codigo),
  unidade text not null check (length(trim(unidade)) > 0),
  quantidade numeric not null check (quantidade > 0),
  obs text,
  por text default meu_nome(), em timestamptz not null default now()
);
create unique index producao_plano_dia_uk on producao_plano_dia (obra_id, data, servico, un_norm(unidade));
revoke all on producao_plano_dia from anon, authenticated; grant select, insert, update, delete on producao_plano_dia to authenticated;
alter table producao_plano_dia enable row level security;
create policy sel on producao_plano_dia for select to authenticated using (acesso_obra(obra_id));
create policy esc on producao_plano_dia for all to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on producao_plano_dia for each row execute function fn_audit();

-- por dia e serviço: executado, planejado (a programação do dia vale sobre a produção por dia do plano anual aprovado) e eficiência em %
create function producao_eficiencia(p_obra uuid, p_ini date, p_fim date)
returns table (data date, servico text, unidade text, executado numeric, planejado numeric, origem text, eficiencia numeric, frentes text)
language sql stable security definer set search_path = public as $$
  with ex as (select p.data, p.servico, un_norm(p.unidade) un, min(p.unidade) unidade, sum(p.quantidade) q, string_agg(distinct nullif(trim(p.frente), ''), ', ') fr
              from producao p where p.obra_id = p_obra and p.data between p_ini and p_fim group by p.data, p.servico, un_norm(p.unidade)),
  pd as (select d.data, d.servico, un_norm(d.unidade) un, d.unidade, d.quantidade q from producao_plano_dia d where d.obra_id = p_obra and d.data between p_ini and p_fim),
  an as (select v.servico, un_norm(v.unidade) un, v.ano, max(v.producao_dia) q from v_plan_servicos v where v.obra_id = p_obra and v.status = 'aprovado' and v.producao_dia > 0 group by v.servico, un_norm(v.unidade), v.ano),
  j as (select coalesce(ex.data, pd.data) data, coalesce(ex.servico, pd.servico) servico, coalesce(ex.un, pd.un) un, coalesce(ex.unidade, pd.unidade) unidade, coalesce(ex.q, 0) feito, pd.q prog, ex.fr
        from ex full join pd on pd.data = ex.data and pd.servico = ex.servico and pd.un = ex.un)
  select j.data, j.servico, j.unidade, j.feito, coalesce(j.prog, an.q), case when j.prog is not null then 'programação do dia' when an.q is not null then 'plano anual' end,
         case when coalesce(j.prog, an.q) > 0 then round(j.feito / coalesce(j.prog, an.q) * 100, 1) end, j.fr
  from j left join an on an.servico = j.servico and an.un = j.un and an.ano = extract(year from j.data)::int
  where acesso_obra(p_obra)
  order by 1, 2
$$;
revoke all on function producao_eficiencia(uuid, date, date) from public, anon; grant execute on function producao_eficiencia(uuid, date, date) to authenticated;
