-- EAR · Taxa de administração central com vigência: pode mudar no meio do ano sem refazer o planejamento. O realizado do mês
-- usa a taxa vigente na data (por obra ou geral); sem taxa cadastrada, continua valendo a do planejamento aprovado do ano

create table adm_central_taxas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid references obras(id) on delete cascade,          -- vazio = todas as obras
  pct numeric not null check (pct >= 0 and pct <= 100),
  vigencia_ini date not null, vigencia_fim date, check (vigencia_fim is null or vigencia_fim >= vigencia_ini),
  obs text, criado_por text default meu_nome(), criado_em timestamptz not null default now()
);
alter table adm_central_taxas enable row level security;
revoke all on adm_central_taxas from anon; grant select, insert, update, delete on adm_central_taxas to authenticated;
create policy sel on adm_central_taxas for select to authenticated using (eh('diretor','engenheiro','controller','financeiro'));
create policy esc on adm_central_taxas for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create trigger trg_audit after insert or update or delete on adm_central_taxas for each row execute function fn_audit();

-- taxa não pode mudar o resultado de mês já fechado
create function fn_adm_taxa_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare r adm_central_taxas; f record;
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  foreach r in array (case tg_op when 'INSERT' then array[new] when 'DELETE' then array[old] else array[old, new] end) loop
    select fe.competencia into f from fechamentos fe where fe.status = 'fechado' and (r.obra_id is null or fe.obra_id = r.obra_id)
      and fe.competencia >= date_trunc('month', r.vigencia_ini)::date and (r.vigencia_fim is null or fe.competencia <= r.vigencia_fim) order by fe.competencia limit 1;
    if found then raise exception 'A vigência alcança % que já está fechado. Use uma vigência a partir do primeiro mês em aberto.', to_char(f.competencia, 'MM/YYYY'); end if;
  end loop;
  return coalesce(new, old);
end $$;
create trigger trg_guard before insert or update or delete on adm_central_taxas for each row execute function fn_adm_taxa_guard();

create function adm_central_pct(p_obra uuid, p_data date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select t.pct from adm_central_taxas t where (t.obra_id = p_obra or t.obra_id is null) and t.vigencia_ini <= p_data and (t.vigencia_fim is null or t.vigencia_fim >= p_data)
     order by (t.obra_id is null), t.vigencia_ini desc limit 1),
    (select max(adm_central_pct) from planejamentos where obra_id = p_obra and ano = extract(year from p_data) and status = 'aprovado'), 0)
$$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('resultado_mes(uuid, date)', 'coalesce((select adm_central_pct from planejamentos where obra_id = p_obra and ano = extract(year from p_comp) and status = ''aprovado''), 0) a', 'adm_central_pct(p_obra, p_comp) a');
select pg_temp._troca('ctb_conciliacao(uuid, date)', 'select coalesce(max(adm_central_pct), 0) a, imposto_pct(p_obra, p_comp) i from planejamentos where obra_id = p_obra and ano = extract(year from p_comp) and status = ''aprovado''', 'select adm_central_pct(p_obra, p_comp) a, imposto_pct(p_obra, p_comp) i');
select pg_temp._troca('rd_pendencias(uuid, date)', '''CC0028'', fat.real * coalesce((select adm_central_pct from pl), 0) / 100,', '''CC0028'', fat.real * adm_central_pct(p_obra, (select comp from c)) / 100,');
revoke execute on function fn_adm_taxa_guard(), adm_central_pct(uuid, date) from public, anon;
grant execute on function adm_central_pct(uuid, date) to authenticated;
