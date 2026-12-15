-- EAR · Medição de locação de equipamento como documento: período, dias na obra, descontos, valor final, checklists de entrada e saída,
-- documento do locador anexado e aprovação engenheiro → diretor antes de virar conta a pagar

create table equip_medicoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  equipamento_id uuid not null references equipamentos(id),
  competencia date not null check (extract(day from competencia) = 1),
  ini date not null, fim date not null, dias_obra int not null, horas numeric not null default 0, horas_paradas numeric not null default 0,
  bruto numeric not null default 0, desc_proporcional numeric not null default 0,
  desc_paradas numeric not null default 0 check (desc_paradas >= 0), desc_outros numeric not null default 0 check (desc_outros >= 0),
  valor_final numeric generated always as (bruto - desc_proporcional - desc_paradas - desc_outros) stored,
  obs text, documento text, anexo_path text,
  chk_entrada uuid references chk(id), chk_saida uuid references chk(id),
  status text not null default 'rascunho' check (status in ('rascunho','aguardando_engenheiro','aguardando_diretor','aprovada','devolvida','cancelada')),
  motivo text, criado_por text default meu_nome(), criado_em timestamptz not null default now(), aprovado_por text, aprovado_em timestamptz,
  check (fim >= ini)
);
create unique index equip_medicoes_uma on equip_medicoes (obra_id, equipamento_id, competencia) where status <> 'cancelada';
alter table equip_medicoes enable row level security;
revoke all on equip_medicoes from anon; grant select, update on equip_medicoes to authenticated;
create policy sel on equip_medicoes for select to authenticated using (eh('diretor','engenheiro','controller','adm_equip','financeiro') and acesso_obra(obra_id));
create policy esc on equip_medicoes for update to authenticated using (eh('diretor','engenheiro','adm_equip') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','adm_equip') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on equip_medicoes for each row execute function fn_audit();

create function fn_equip_med_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if old.status not in ('rascunho','devolvida') then raise exception 'Medição de locação enviada não pode ser alterada.'; end if;
  if new.status is distinct from old.status or new.bruto <> old.bruto or new.desc_proporcional <> old.desc_proporcional or new.dias_obra <> old.dias_obra
     or new.equipamento_id <> old.equipamento_id or new.competencia <> old.competencia or new.obra_id <> old.obra_id then
    raise exception 'Só os descontos, a observação e o documento do locador podem ser alterados; o restante vem dos apontamentos.'; end if;
  if new.desc_paradas + new.desc_outros > 0 and coalesce(trim(new.obs), '') = '' then raise exception 'Explique o desconto na observação.'; end if;
  if new.bruto - new.desc_proporcional - new.desc_paradas - new.desc_outros < 0 then raise exception 'Os descontos passam do valor da medição.'; end if;
  return new;
end $$;
create trigger trg_guard before update on equip_medicoes for each row execute function fn_equip_med_guard();

-- gera (ou atualiza o rascunho de) uma medição por equipamento alugado com custo fechado no mês
create function equip_medicao_gerar(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare v_ini date := date_trunc('month', p_comp)::date; v_fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date; r record; n int := 0;
        d1 date; d2 date; dias int; v_prop numeric; ce uuid; cs uuid;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('adm_equip','engenheiro','diretor') then raise exception 'Sem permissão para gerar a medição de locação.'; end if;
  perform set_config('app.rpc', '1', true);
  for r in
    select e.id, e.codigo, e.valor_unidade, e.locacao_ini, e.locacao_fim, sum(l.valor) bruto,
           (select coalesce(sum(a.horas_trab), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim) h,
           (select coalesce(sum(a.horas_paradas), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim) hp
    from lancamentos_custo l join equipamentos e on e.codigo = split_part(l.descricao, ' · ', 1) and e.propriedade = 'alugado'
    where l.obra_id = p_obra and l.origem = 'equipamento' and not l.cancelado and l.data = v_fim and l.ref = 'MED-EQ ' || to_char(v_ini, 'MM/YYYY')
    group by e.id
  loop
    if exists (select 1 from equip_medicoes m where m.obra_id = p_obra and m.equipamento_id = r.id and m.competencia = v_ini and m.status not in ('rascunho','devolvida','cancelada')) then continue; end if;
    select c.id, c.data_hora::date into ce, d1 from chk c where c.equipamento_id = r.id and c.obra_id = p_obra and c.tipo = 'entrada' and c.status = 'finalizado' and c.data_hora::date <= v_fim order by c.data_hora desc limit 1;
    select c.id, c.data_hora::date into cs, d2 from chk c where c.equipamento_id = r.id and c.obra_id = p_obra and c.tipo = 'saida' and c.status = 'finalizado' and c.data_hora::date >= coalesce(d1, v_ini) and c.data_hora::date <= v_fim order by c.data_hora desc limit 1;
    d1 := greatest(v_ini, coalesce(r.locacao_ini, v_ini), coalesce(d1, v_ini)); d2 := least(v_fim, coalesce(r.locacao_fim, v_fim), coalesce(d2, v_fim));
    dias := greatest(d2 - d1 + 1, 0);
    -- locação mensal: paga só os dias em que o equipamento esteve na obra (pelos checklists de entrada e saída e pelo período de locação)
    v_prop := case when r.valor_unidade not in ('hora','dia') and dias < v_fim - v_ini + 1 then round(r.bruto * (1 - dias::numeric / (v_fim - v_ini + 1)), 2) else 0 end;
    insert into equip_medicoes (obra_id, equipamento_id, competencia, ini, fim, dias_obra, horas, horas_paradas, bruto, desc_proporcional, chk_entrada, chk_saida)
    values (p_obra, r.id, v_ini, d1, d2, dias, r.h, r.hp, r.bruto, v_prop, ce, cs)
    on conflict (obra_id, equipamento_id, competencia) where status <> 'cancelada'
    do update set ini = excluded.ini, fim = excluded.fim, dias_obra = excluded.dias_obra, horas = excluded.horas, horas_paradas = excluded.horas_paradas,
                  bruto = excluded.bruto, desc_proporcional = excluded.desc_proporcional, chk_entrada = excluded.chk_entrada, chk_saida = excluded.chk_saida;
    n := n + 1;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

create function equip_medicao_transicao(p_id uuid, p_acao text, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare m equip_medicoes; e equipamentos; p perfil_t := meu_perfil(); novo text; fim date; v_serv text; v_cc text;
begin
  select * into m from equip_medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) then raise exception 'Medição não encontrada.'; end if;
  select * into e from equipamentos where id = m.equipamento_id;
  fim := (m.competencia + interval '1 month - 1 day')::date;
  if p_acao in ('devolver','cancelar') and coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  if p_acao = 'enviar' and m.status in ('rascunho','devolvida') and p in ('adm_equip','engenheiro','diretor') then
    if m.anexo_path is null or coalesce(trim(m.documento), '') = '' then raise exception 'Informe o número e anexe a fatura ou medição do locador antes de enviar.'; end if;
    novo := 'aguardando_engenheiro';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := 'aguardando_diretor';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_diretor' and p = 'diretor' then
    if mes_fechado(m.obra_id, fim) then raise exception 'O mês desta medição já está fechado; reabra o mês para aprovar.'; end if;
    novo := 'aprovada';
  elsif p_acao = 'devolver' and ((m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor')) or (m.status = 'aguardando_diretor' and p = 'diretor')) then novo := 'devolvida';
  elsif p_acao = 'cancelar' and m.status in ('rascunho','devolvida') and p in ('adm_equip','engenheiro','diretor') then novo := 'cancelada';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, m.status; end if;
  perform set_config('app.rpc', '1', true);
  update equip_medicoes set status = novo, motivo = case when p_acao in ('devolver','cancelar') then p_motivo else motivo end,
    aprovado_por = case when novo = 'aprovada' then meu_nome() else aprovado_por end, aprovado_em = case when novo = 'aprovada' then now() else aprovado_em end where id = p_id;
  if novo = 'aprovada' and m.valor_final <> m.bruto then   -- os descontos reduzem o custo e a conta a pagar do mês
    select l.servico, l.cc into v_serv, v_cc from lancamentos_custo l
      where l.obra_id = m.obra_id and l.origem = 'equipamento' and not l.cancelado and l.data = fim and l.ref = 'MED-EQ ' || to_char(m.competencia, 'MM/YYYY') and split_part(l.descricao, ' · ', 1) = e.codigo
      order by l.valor desc limit 1;
    insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
    values (m.obra_id, fim, v_serv, v_cc, 'equipamento', e.codigo || ' · ' || e.descricao || ' (descontos da medição de locação)', m.valor_final - m.bruto, 'MED-EQ ' || to_char(m.competencia, 'MM/YYYY'));
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- a conta a pagar ao locador espera a aprovação quando há medição de locação aberta para o equipamento no mês
select pg_temp._troca('fin_titulos(uuid)', 'where l.origem = ''equipamento'' and not l.cancelado and l.ref like ''MED-EQ %''',
  'where l.origem = ''equipamento'' and not l.cancelado and l.ref like ''MED-EQ %''
      and not exists (select 1 from equip_medicoes em where em.obra_id = l.obra_id and em.equipamento_id = e.id and em.competencia = date_trunc(''month'', l.data)::date and em.status not in (''aprovada'',''cancelada''))');
-- custo do mês não é refeito por cima de medição de locação já enviada ou aprovada
select pg_temp._troca('equip_fechar_medicao(uuid, date)', '  perform set_config(''app.rpc'', ''1'', true);
  delete from lancamentos_custo',
  '  if exists (select 1 from equip_medicoes em where em.obra_id = p_obra and em.competencia = ini and em.status in (''aguardando_engenheiro'',''aguardando_diretor'',''aprovada'')) then
    raise exception ''Há medição de locação deste mês enviada ou aprovada; o custo de equipamentos não pode ser refeito.''; end if;
  perform set_config(''app.rpc'', ''1'', true);
  delete from lancamentos_custo');

revoke execute on function fn_equip_med_guard(), equip_medicao_gerar(uuid, date), equip_medicao_transicao(uuid, text, text) from public, anon;
grant execute on function equip_medicao_gerar(uuid, date), equip_medicao_transicao(uuid, text, text) to authenticated;
