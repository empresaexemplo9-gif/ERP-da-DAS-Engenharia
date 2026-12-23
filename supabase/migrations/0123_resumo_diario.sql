-- Funcionalidades necessárias, seção 6: resumo diário de produção.
-- Diário de obra (dia programado, condição, clima, chuva, efetivo, motivo de parada), resumo do dia montado sozinho com os lançamentos,
-- observações e validação do controller, destinatários e registro do envio. Modelo: planilha "Apontamentos e indicadores de pavimentação".

-- ───────────── diário de obra: uma linha por dia ─────────────
create table obra_diario (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  programado boolean not null default true,
  condicao text not null default 'trabalhado' check (condicao in ('trabalhado','parcial','impraticavel','folga')),
  clima text check (clima in ('sol','nublado','chuva')),
  chuva_mm numeric check (chuva_mm >= 0),
  efetivo int check (efetivo >= 0),
  motivo_parada text,
  obs text,
  por text default meu_nome(), em timestamptz not null default now(),
  unique (obra_id, data)
);
revoke all on obra_diario from anon, authenticated; grant select, insert, update, delete on obra_diario to authenticated;
alter table obra_diario enable row level security;
create policy sel on obra_diario for select to authenticated using (acesso_obra(obra_id));
create policy esc on obra_diario for all to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));

create table resumo_diario (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  status text not null default 'rascunho' check (status in ('rascunho','validado','enviado')),
  obs text,                      -- observações do controller: justificativa dos desvios
  dados jsonb,                   -- retrato do resumo no momento da validação (é o que vai no e-mail)
  validado_por text, validado_em timestamptz,
  enviado_por text, enviado_em timestamptz, enviado_para text,
  unique (obra_id, data)
);
revoke all on resumo_diario from anon, authenticated; grant select on resumo_diario to authenticated;
alter table resumo_diario enable row level security;
create policy sel on resumo_diario for select to authenticated using (acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on resumo_diario for each row execute function fn_audit();

create function fn_obra_diario() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from resumo_diario r where r.obra_id = old.obra_id and r.data = old.data and r.status <> 'rascunho') then raise exception 'O resumo deste dia já foi validado. Reabra o resumo para mexer no diário.'; end if;
    return old;
  end if;
  if new.data > hoje_br() then raise exception 'O diário de obra é do dia que já aconteceu: a data não pode ser futura.'; end if;
  new.motivo_parada := nullif(trim(coalesce(new.motivo_parada, '')), '');
  if new.condicao in ('parcial','impraticavel') and new.motivo_parada is null then raise exception 'Informe o motivo de parada do dia parcial ou impraticável.'; end if;
  if new.condicao = 'folga' then new.programado := false; end if;
  if auth.uid() is not null and not em_rpc() and exists (select 1 from resumo_diario r where r.obra_id = new.obra_id and r.data = new.data and r.status <> 'rascunho') then
    raise exception 'O resumo deste dia já foi validado. Reabra o resumo para corrigir o diário.'; end if;
  return new;
end $$;
create trigger trg_0valida before insert or update or delete on obra_diario for each row execute function fn_obra_diario();
create trigger trg_audit after insert or update or delete on obra_diario for each row execute function fn_audit();

-- ───────────── destinatários do resumo ─────────────
create table resumo_destinatarios (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  nome text not null check (length(trim(nome)) > 0),
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  ativo boolean not null default true,
  por text default meu_nome(), em timestamptz not null default now()
);
create unique index resumo_destinatarios_uk on resumo_destinatarios (obra_id, lower(email));
revoke all on resumo_destinatarios from anon, authenticated; grant select, insert, update, delete on resumo_destinatarios to authenticated;
alter table resumo_destinatarios enable row level security;
create policy sel on resumo_destinatarios for select to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy esc on resumo_destinatarios for all to authenticated
  using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on resumo_destinatarios for each row execute function fn_audit();

-- ───────────── o resumo do dia, montado com os lançamentos ─────────────
create function resumo_diario_dados(p_obra uuid, p_data date) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'data', p_data,
    'obra', (select jsonb_build_object('codigo', o.codigo, 'nome', o.nome, 'trecho', o.trecho) from obras o where o.id = p_obra),
    'diario', (select jsonb_build_object('programado', d.programado, 'condicao', d.condicao, 'clima', d.clima, 'chuva_mm', d.chuva_mm, 'efetivo', d.efetivo, 'motivo_parada', d.motivo_parada, 'obs', d.obs, 'por', d.por)
               from obra_diario d where d.obra_id = p_obra and d.data = p_data),
    'folga', (select f.descricao from obra_folgas f where f.obra_id = p_obra and p_data between f.ini and f.fim order by f.ini desc limit 1),
    'efetivo_ponto', (select count(distinct pd.colaborador_id) from ponto_dias pd where pd.obra_id = p_obra and pd.data = p_data and coalesce(pd.horas_trab, 0) > 0),
    -- por serviço: planejado, realizado, eficiência, acumulado e trecho executado no dia
    'servicos', coalesce((
      select jsonb_agg(jsonb_build_object('servico', e.servico, 'nome', s.nome, 'unidade', e.unidade, 'planejado', e.planejado, 'origem', e.origem, 'executado', e.executado, 'eficiencia', e.eficiencia, 'frentes', e.frentes,
               'acumulado_mes', (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = p_obra and p.servico = e.servico and un_norm(p.unidade) = un_norm(e.unidade) and p.data between date_trunc('month', p_data)::date and p_data),
               'acumulado', (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = p_obra and p.servico = e.servico and un_norm(p.unidade) = un_norm(e.unidade) and p.data <= p_data),
               'trecho', (select string_agg(x.t, '; ' order by x.e1) from (
                            select coalesce(t.estaca_ini, p.estaca_ini) e1,
                                   'est. ' || trim(to_char(least(coalesce(t.estaca_ini, p.estaca_ini), coalesce(t.estaca_fim, p.estaca_fim)), 'FM999990D99'), ',.') || ' a ' ||
                                   trim(to_char(greatest(coalesce(t.estaca_ini, p.estaca_ini), coalesce(t.estaca_fim, p.estaca_fim)), 'FM999990D99'), ',.') || coalesce(' · ' || nullif(coalesce(t.lado, p.lado), ''), '') t
                            from producao p left join producao_trechos t on t.producao_id = p.id
                            where p.obra_id = p_obra and p.data = p_data and p.servico = e.servico and un_norm(p.unidade) = un_norm(e.unidade) and coalesce(t.estaca_ini, p.estaca_ini) is not null
                            group by 1, 2 limit 12) x)) order by s.ordem, e.servico)
      from producao_eficiencia(p_obra, p_data, p_data) e left join servicos s on s.codigo = e.servico), '[]'::jsonb),
    'equipamentos', (select jsonb_build_object('n', count(distinct a.equipamento_id), 'horas_trab', coalesce(sum(a.horas_trab), 0), 'parada_mecanica', coalesce(sum(a.horas_manutencao), 0),
                            'paradas', coalesce(sum(a.horas_paradas), 0), 'disposicao', coalesce(sum(a.horas_disposicao), 0), 'litros', coalesce(sum(a.litros), 0))
                     from equip_apontamentos a where a.obra_id = p_obra and a.data = p_data),
    -- ocorrências mecânicas e paradas com motivo
    'ocorrencias', coalesce((select jsonb_agg(jsonb_build_object('codigo', q.codigo, 'descricao', q.descricao, 'horas', coalesce(a.horas_manutencao, 0) + coalesce(a.horas_paradas, 0),
                                      'tipo', case when coalesce(a.horas_manutencao, 0) > 0 then 'manutenção' else 'parada' end, 'texto', coalesce(nullif(trim(a.manut_descricao), ''), nullif(trim(a.motivo_parada), ''), '(sem descrição)')) order by q.codigo)
                             from equip_apontamentos a join equipamentos q on q.id = a.equipamento_id
                             where a.obra_id = p_obra and a.data = p_data and (coalesce(a.horas_manutencao, 0) > 0 or coalesce(a.horas_paradas, 0) > 0)), '[]'::jsonb),
    'sem_producao', not exists (select 1 from producao p where p.obra_id = p_obra and p.data = p_data),
    'validacao', (select jsonb_build_object('status', r.status, 'obs', r.obs, 'validado_por', r.validado_por, 'validado_em', r.validado_em, 'enviado_por', r.enviado_por, 'enviado_em', r.enviado_em, 'enviado_para', r.enviado_para)
                  from resumo_diario r where r.obra_id = p_obra and r.data = p_data))
  where acesso_obra(p_obra)
$$;
revoke all on function resumo_diario_dados(uuid, date) from public, anon; grant execute on function resumo_diario_dados(uuid, date) to authenticated;

-- validação do controller: exige o diário do dia, o motivo do dia sem produção e a justificativa quando há serviço abaixo do limite da regra
create function resumo_diario_validar(p_obra uuid, p_data date, p_obs text) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; lim numeric; v_obs text := nullif(trim(coalesce(p_obs, '')), ''); baixo text;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('controller','engenheiro','diretor') then raise exception 'A validação do resumo diário é do controller, do engenheiro ou do diretor.'; end if;
  if p_data > hoje_br() then raise exception 'Data futura.'; end if;
  if exists (select 1 from resumo_diario r where r.obra_id = p_obra and r.data = p_data and r.status <> 'rascunho') then raise exception 'Este resumo já foi validado. Reabra para corrigir.'; end if;
  d := resumo_diario_dados(p_obra, p_data);
  if d->'diario' is null or d->>'diario' is null then raise exception 'Lance o diário de obra do dia (condição de trabalho e clima) antes de validar.'; end if;
  if (d->>'sem_producao')::boolean and (d->'diario'->>'programado')::boolean and d->'diario'->>'motivo_parada' is null and v_obs is null then
    raise exception 'Dia programado sem produção: informe o motivo de parada no diário de obra ou nas observações.'; end if;
  lim := nullif(regra('resumo_desvio_pct', p_obra) #>> '{}', '')::numeric;
  if lim is null and regra('resumo_desvio_pct', p_obra) is null then lim := 85; end if;
  if lim is not null and v_obs is null then
    select string_agg(x->>'servico', ', ') into baixo from jsonb_array_elements(d->'servicos') x where (x->>'eficiencia')::numeric < lim;
    if baixo is not null then raise exception 'Há serviço abaixo de % %% do planejado (%): justifique o desvio nas observações antes de validar.', lim, baixo; end if;
  end if;
  insert into resumo_diario (obra_id, data, status, obs, dados, validado_por, validado_em)
  values (p_obra, p_data, 'validado', v_obs, d - 'validacao', meu_nome(), now())
  on conflict (obra_id, data) do update set status = 'validado', obs = excluded.obs, dados = excluded.dados, validado_por = excluded.validado_por, validado_em = excluded.validado_em,
    enviado_por = null, enviado_em = null, enviado_para = null;
  return 'validado';
end $$;

create function resumo_diario_reabrir(p_obra uuid, p_data date) returns text
language plpgsql security definer set search_path = public as $$
declare r resumo_diario;
begin
  select * into r from resumo_diario where obra_id = p_obra and data = p_data for update;
  if not found or not acesso_obra(p_obra) then raise exception 'Resumo não encontrado.'; end if;
  if r.status = 'enviado' and meu_perfil() not in ('engenheiro','diretor') then raise exception 'Resumo já enviado: só o engenheiro ou o diretor reabre.'; end if;
  if meu_perfil() not in ('controller','engenheiro','diretor') then raise exception 'Sem permissão para reabrir o resumo.'; end if;
  update resumo_diario set status = 'rascunho' where id = r.id;
  return 'rascunho';
end $$;

-- registra o envio (pelo serviço de e-mail ou pelo programa de e-mail do usuário)
create function resumo_diario_marcar_envio(p_obra uuid, p_data date, p_para text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('controller','engenheiro','diretor') then raise exception 'Sem permissão para enviar o resumo.'; end if;
  if coalesce(trim(p_para), '') = '' then raise exception 'Cadastre ao menos um destinatário ativo do resumo diário.'; end if;
  update resumo_diario set status = 'enviado', enviado_por = meu_nome(), enviado_em = now(), enviado_para = p_para where obra_id = p_obra and data = p_data and status in ('validado','enviado');
  if not found then raise exception 'O resumo precisa estar validado antes do envio.'; end if;
  return 'enviado';
end $$;
revoke all on function resumo_diario_validar(uuid, date, text), resumo_diario_reabrir(uuid, date), resumo_diario_marcar_envio(uuid, date, text) from public, anon;
grant execute on function resumo_diario_validar(uuid, date, text), resumo_diario_reabrir(uuid, date), resumo_diario_marcar_envio(uuid, date, text) to authenticated;

-- quadro do período, um dia por linha (como a aba "Resumo diário" da planilha)
create function resumo_periodo(p_obra uuid, p_ini date, p_fim date)
returns table (data date, programado boolean, condicao text, clima text, chuva_mm numeric, efetivo int, motivo text, producao jsonb, horas_trab numeric, parada_mecanica numeric, litros numeric, status text)
language sql stable security definer set search_path = public as $$
  select g.d::date, d.programado, d.condicao, d.clima, d.chuva_mm, d.efetivo, d.motivo_parada,
         coalesce((select jsonb_object_agg(e.servico || ' (' || e.unidade || ')', jsonb_build_object('q', e.executado, 'ef', e.eficiencia)) from producao_eficiencia(p_obra, g.d::date, g.d::date) e where e.executado > 0), '{}'::jsonb),
         coalesce(a.h, 0), coalesce(a.m, 0), coalesce(a.l, 0), coalesce(r.status, 'rascunho')
  from generate_series(p_ini, least(p_fim, p_ini + 61), interval '1 day') g(d)
  left join obra_diario d on d.obra_id = p_obra and d.data = g.d::date
  left join resumo_diario r on r.obra_id = p_obra and r.data = g.d::date
  left join lateral (select sum(x.horas_trab) h, sum(x.horas_manutencao) m, sum(x.litros) l from equip_apontamentos x where x.obra_id = p_obra and x.data = g.d::date) a on true
  where acesso_obra(p_obra)
  order by 1
$$;
revoke all on function resumo_periodo(uuid, date, date) from public, anon; grant execute on function resumo_periodo(uuid, date, date) to authenticated;

-- todo dia às 7h de Brasília: avisa que o resumo de ontem está montado, para o controller validar e a diretoria consultar antes das 8h
create function resumo_diario_avisar() returns int language plpgsql security definer set search_path = public as $$
declare o record; n int := 0; d date := hoje_br() - 1;
begin
  for o in select id, codigo from obras where situacao = 'ativa' loop
    if exists (select 1 from resumo_diario r where r.obra_id = o.id and r.data = d and r.status <> 'rascunho') then continue; end if;
    if not exists (select 1 from producao p where p.obra_id = o.id and p.data = d) and not exists (select 1 from obra_diario x where x.obra_id = o.id and x.data = d)
       and not exists (select 1 from equip_apontamentos a where a.obra_id = o.id and a.data = d) then continue; end if;   -- dia sem nenhum lançamento: nada a resumir
    perform notificar('controller', null, o.id, 'Resumo diário de ' || to_char(d, 'DD/MM') || ' montado', 'Confira, justifique os desvios e valide para enviar à diretoria.', 'resumo');
    perform notificar('diretor', null, o.id, 'Resumo diário de ' || to_char(d, 'DD/MM') || ' disponível', 'Produção, eficiência, clima e ocorrências do dia anterior na obra ' || o.codigo || '.', 'resumo');
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function resumo_diario_avisar() from public, anon, authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'ear-resumo-diario';
    perform cron.schedule('ear-resumo-diario', '0 10 * * *', 'select public.resumo_diario_avisar()');
  end if;
end $$;
