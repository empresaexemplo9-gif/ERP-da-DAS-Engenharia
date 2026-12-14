-- ERP DAS Engenharia · fichas do apontador (seção 5.7)
-- O apontador preenche em papel; o controller digita aqui, na mesma ordem do papel, e ao conferir a ficha
-- lança a quantidade na produção diária. Os campos de cada tipo de ficha ficam em JSON, definidos pela tela.

create table fichas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  tipo text not null,
  data date not null,
  servico text not null references servicos(codigo),
  item_id uuid references contrato_itens(id),
  frente text,
  cabecalho jsonb not null default '{}',
  conferida boolean not null default false,
  conferida_por text, conferida_em timestamptz,
  producao_id uuid references producao(id) on delete set null,
  criado_por text default meu_nome(), criado_em timestamptz not null default now()
);
create index on fichas (obra_id, data);
create table ficha_linhas (
  id uuid primary key default gen_random_uuid(),
  ficha_id uuid not null references fichas(id) on delete cascade,
  ordem int not null default 0,
  dados jsonb not null default '{}'
);
create index on ficha_linhas (ficha_id, ordem);

alter table fichas enable row level security; alter table ficha_linhas enable row level security;
revoke all on fichas, ficha_linhas from anon;
grant select, insert, update, delete on fichas, ficha_linhas to authenticated;
create policy sel on fichas for select to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy esc on fichas for all to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy sel on ficha_linhas for select to authenticated using (exists (select 1 from fichas f where f.id = ficha_id));
create policy esc on ficha_linhas for all to authenticated using (exists (select 1 from fichas f where f.id = ficha_id)) with check (exists (select 1 from fichas f where f.id = ficha_id));
create trigger trg_audit after insert or update or delete on fichas for each row execute function fn_audit();

-- ficha conferida não muda mais (para corrigir, reabre-se a conferência)
create function fn_ficha_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare conf boolean; r record;
begin
  r := coalesce(new, old);
  if auth.uid() is null or em_rpc() then return r; end if;
  if tg_table_name = 'fichas' then
    if tg_op = 'INSERT' then if new.conferida or new.producao_id is not null then raise exception 'A ficha nasce sem conferência.'; end if; return new; end if;
    conf := old.conferida;
    if tg_op = 'UPDATE' and (new.conferida is distinct from old.conferida or new.producao_id is distinct from old.producao_id) then raise exception 'Use “Conferir e lançar na produção”.'; end if;
  else select conferida into conf from fichas where id = r.ficha_id; end if;
  if conf then raise exception 'Ficha conferida não pode ser alterada. Reabra a conferência para corrigir.'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on fichas for each row execute function fn_ficha_guard();
create trigger trg_guard before insert or update or delete on ficha_linhas for each row execute function fn_ficha_guard();

-- conferir: marca a ficha e lança a quantidade do dia na produção (respeita mês fechado)
create function ficha_conferir(p_id uuid, p_qtd numeric, p_unidade text, p_obs text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare f fichas; pid uuid;
begin
  select * into f from fichas where id = p_id for update;
  if not found or not acesso_obra(f.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Ficha não encontrada.'; end if;
  if f.conferida then raise exception 'Ficha já conferida.'; end if;
  if not exists (select 1 from ficha_linhas where ficha_id = p_id) then raise exception 'A ficha não tem nenhuma linha digitada.'; end if;
  if mes_fechado(f.obra_id, f.data) then raise exception 'Mês fechado: a produção desta data não pode mais ser lançada.'; end if;
  if coalesce(p_qtd, 0) > 0 then
    insert into producao (obra_id, data, servico, item_id, frente, quantidade, unidade, conferido, obs)
    values (f.obra_id, f.data, f.servico, f.item_id, f.frente, p_qtd, coalesce(nullif(trim(p_unidade), ''), 'un'), true, coalesce(p_obs, 'Ficha do apontador: ' || f.tipo))
    returning id into pid;
  end if;
  perform set_config('app.rpc', '1', true);
  update fichas set conferida = true, conferida_por = meu_nome(), conferida_em = now(), producao_id = pid where id = p_id;
  perform set_config('app.rpc', '', true);
  return pid;
end $$;

create function ficha_reabrir(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare f fichas;
begin
  select * into f from fichas where id = p_id for update;
  if not found or not acesso_obra(f.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Ficha não encontrada.'; end if;
  if not f.conferida then raise exception 'A ficha não está conferida.'; end if;
  if mes_fechado(f.obra_id, f.data) then raise exception 'Mês fechado: a conferência não pode ser reaberta.'; end if;
  if f.producao_id is not null and exists (select 1 from medicao_itens mi join medicoes m on m.id = mi.medicao_id where mi.item_id = f.item_id and m.status = 'aprovada' and m.competencia >= date_trunc('month', f.data)) then
    raise exception 'Já existe medição aprovada deste item a partir deste mês; corrija pela produção diária.'; end if;
  perform set_config('app.rpc', '1', true);
  update fichas set conferida = false, conferida_por = null, conferida_em = null, producao_id = null where id = p_id;
  if f.producao_id is not null then delete from producao where id = f.producao_id; end if;
  perform set_config('app.rpc', '', true);
end $$;

revoke execute on function ficha_conferir(uuid, numeric, text, text), ficha_reabrir(uuid), fn_ficha_guard() from public, anon;
grant execute on function ficha_conferir(uuid, numeric, text, text), ficha_reabrir(uuid) to authenticated;
