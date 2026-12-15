-- EAR · Pessoal, complementos: DGP com documento e encargos, limite de hora extra do sábado, CPF e CNH na admissão,
-- pedido de demissão pela obra, transferência entre obras com data e histórico, painel de horas acima do limite

alter table dgp add column encargos_calculado numeric;
alter table ponto_config add column limite_he_sabado numeric check (limite_he_sabado >= 0);   -- vazio = o mesmo do dia útil
alter table funcoes add column exige_cnh boolean not null default false;
alter table colaborador_privado add column ctps_numero text, add column ctps_serie text;
alter table colaboradores add column demissao_pedida_em timestamptz, add column demissao_pedida_por text, add column demissao_pedida_motivo text;

create table colab_transferencias (
  id uuid primary key default gen_random_uuid(),
  colaborador_id uuid not null references colaboradores(id) on delete cascade,
  de_obra uuid not null references obras(id), para_obra uuid not null references obras(id),
  data date not null, por text default meu_nome(), em timestamptz not null default now()
);
alter table colab_transferencias enable row level security;
revoke all on colab_transferencias from anon; grant select on colab_transferencias to authenticated;
create policy sel on colab_transferencias for select to authenticated using (acesso_pessoal(de_obra) or acesso_pessoal(para_obra));
create trigger trg_audit after insert or update or delete on colab_transferencias for each row execute function fn_audit();

-- DGP: o documento que comprova o erro é obrigatório já na abertura
create or replace function fn_dgp_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if tg_op = 'INSERT' then
    if new.status <> 'aguardando_engenheiro' or new.valor_calculado is not null then raise exception 'DGP nasce aguardando o engenheiro.'; end if;
    if coalesce(trim(new.anexo_path), '') = '' then raise exception 'Anexe o documento que comprova o ajuste (folha de ponto, recibo ou autorização).'; end if;
    return new;
  end if;
  if old.status <> 'devolvido' then raise exception 'DGP só pode ser alterado quando devolvido.'; end if;
  if tg_op = 'UPDATE' and new.status is distinct from old.status then raise exception 'A situação do DGP só muda pelo fluxo.'; end if;
  if tg_op = 'UPDATE' and coalesce(trim(new.anexo_path), '') = '' then raise exception 'O DGP não pode ficar sem o documento anexado.'; end if;
  return coalesce(new, old);
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- DGP: horas e valores pagos carregam os encargos e provisões do ano de referência (mesmos percentuais da folha)
select pg_temp._troca('dgp_transicao(uuid, text, text)', 'col colaboradores; fim date;', 'col colaboradores; fim date; enc numeric := 0;');
select pg_temp._troca('dgp_transicao(uuid, text, text)', '            d.quantidade, v, ''DGP '' || left(d.id::text, 8));',
$t$            d.quantidade, v, 'DGP ' || left(d.id::text, 8));
    if d.tipo <> 'desconto' then
      select round(v * (inss_patronal_pct + rat_pct + terceiros_pct + fgts_pct + prov_ferias_pct + prov_13_pct) / 100, 2) into enc
      from folha_parametros where ano <= extract(year from d.competencia_ref) order by ano desc limit 1;
      enc := coalesce(enc, 0);
      if enc > 0 then
        insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
        values (d.obra_id, fim, col.servico, case col.tipo when 'direto' then 'CC0032' else 'CC0002' end, 'folha',
                'DGP · encargos e provisões do ajuste de ' || to_char(d.competencia_ref, 'MM/YYYY'), enc, 'DGP ' || left(d.id::text, 8));
      end if;
    end if;$t$);
select pg_temp._troca('dgp_transicao(uuid, text, text)', 'valor_calculado = v, programado_por', 'valor_calculado = v, encargos_calculado = enc, programado_por');

-- ponto: limite de hora extra próprio para o sábado
select pg_temp._troca('fn_ponto_calc()', 'greatest(he - cfg.limite_he, 0)', 'greatest(he - case when dow = 6 then coalesce(cfg.limite_he_sabado, cfg.limite_he) else cfg.limite_he end, 0)');

-- admissão: CPF obrigatório e CNH para as funções que a exigem; demissão pedida pela obra; transferência com data e histórico
create or replace function colaborador_transicao(p_id uuid, p_acao text, p_dados jsonb default '{}') returns text
language plpgsql security definer set search_path = public as $$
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
  elsif p_acao = 'devolver' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    if coalesce(trim(p_dados->>'motivo'), '') = '' then raise exception 'Informe o motivo da devolução.'; end if;
    novo := 'devolvida';
    update colaboradores set situacao = novo, motivo = p_dados->>'motivo' where id = p_id;
  elsif p_acao = 'finalizar' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    if coalesce(trim(p_dados->>'chapa'), '') = '' or (p_dados->>'admissao') is null then
      raise exception 'Informe a matrícula (chapa) e a data de admissão.'; end if;
    novo := 'ativo';
    update colaboradores set situacao = novo, chapa = trim(p_dados->>'chapa'), admissao = (p_dados->>'admissao')::date,
           esocial_recibo = nullif(trim(p_dados->>'recibo'), ''), motivo = null where id = p_id;
  elsif p_acao = 'pedir_demissao' and c.situacao = 'ativo' and p in ('adm','engenheiro','diretor') then
    if coalesce(trim(p_dados->>'motivo'), '') = '' then raise exception 'Informe o motivo do pedido de demissão.'; end if;
    novo := 'ativo';
    update colaboradores set demissao_pedida_em = now(), demissao_pedida_por = meu_nome(), demissao_pedida_motivo = trim(p_dados->>'motivo') where id = p_id;
    perform notificar('dp', null, c.obra_id, 'Demissão pedida pela obra', c.nome || ' · ' || trim(p_dados->>'motivo'), 'colaboradores');
  elsif p_acao = 'desligar' and c.situacao = 'ativo' and p in ('dp','diretor') then
    if (p_dados->>'demissao') is null then raise exception 'Informe a data de demissão.'; end if;
    novo := 'desligado';
    update colaboradores set situacao = novo, demissao = (p_dados->>'demissao')::date, motivo = p_dados->>'motivo' where id = p_id;
    perform notificar('adm', null, c.obra_id, 'Desligamento registrado pelo DP', c.nome || ' · último dia ' || to_char((p_dados->>'demissao')::date, 'DD/MM/YYYY'), 'colaboradores');
  elsif p_acao = 'transferir' and c.situacao = 'ativo' and p in ('dp','diretor') then
    v_obra := (p_dados->>'obra_id')::uuid; v_data := coalesce((p_dados->>'data')::date, current_date);
    if v_obra is null or v_obra = c.obra_id or not exists (select 1 from obras where id = v_obra) then raise exception 'Escolha a obra de destino (diferente da atual).'; end if;
    if v_data < c.admissao then raise exception 'A data da transferência não pode ser anterior à admissão.'; end if;
    if exists (select 1 from ponto_dias where colaborador_id = p_id and obra_id = c.obra_id and data >= v_data) then
      raise exception 'Há ponto lançado na obra atual a partir de %; a transferência vale a partir do dia seguinte ao último ponto.', to_char(v_data, 'DD/MM/YYYY'); end if;
    novo := 'ativo';
    insert into colab_transferencias (colaborador_id, de_obra, para_obra, data) values (p_id, c.obra_id, v_obra, v_data);
    update colaboradores set obra_id = v_obra, equipe_id = null where id = p_id;
    perform notificar('adm', null, v_obra, 'Colaborador transferido para esta obra', c.nome || ' · a partir de ' || to_char(v_data, 'DD/MM/YYYY'), 'colaboradores');
    perform notificar('adm', null, c.obra_id, 'Colaborador transferido para outra obra', c.nome || ' · a partir de ' || to_char(v_data, 'DD/MM/YYYY'), 'colaboradores');
  else
    raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, c.situacao;
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

-- painel de horas acima do limite: por colaborador no período, com semanas em que houve excesso e reincidência
create function he_acima_painel(p_obra uuid, p_ini date, p_fim date)
returns table (colaborador_id uuid, chapa text, nome text, equipe text, dias int, horas numeric, maior_dia numeric, semanas int, reincidente boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.chapa, c.nome, e.nome, count(*)::int, sum(d.he50_acima + d.he100_acima), max(d.he50_acima + d.he100_acima),
         count(distinct date_trunc('week', d.data))::int, count(distinct date_trunc('week', d.data)) >= 2
  from ponto_dias d join colaboradores c on c.id = d.colaborador_id left join equipes e on e.id = c.equipe_id
  where d.obra_id = p_obra and d.data between p_ini and p_fim and d.he50_acima + d.he100_acima > 0
    and (acesso_pessoal(p_obra) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(p_obra)))
  group by c.id, e.nome order by 6 desc
$$;
revoke execute on function he_acima_painel(uuid, date, date) from public, anon;
grant execute on function he_acima_painel(uuid, date, date) to authenticated;
