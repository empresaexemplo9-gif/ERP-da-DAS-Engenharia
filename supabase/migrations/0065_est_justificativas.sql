-- EAR · Justificativa do comprado × aplicado por material e mês (por exemplo, estoque de segurança, compra antecipada, perda)

create table est_justificativas (
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  insumo_id uuid not null references insumos(id),
  texto text not null check (length(trim(texto)) > 0),
  por text default meu_nome(), em timestamptz not null default now(),
  primary key (obra_id, competencia, insumo_id)
);
alter table est_justificativas enable row level security;
revoke all on est_justificativas from anon; grant select, insert, update on est_justificativas to authenticated;
create policy sel on est_justificativas for select to authenticated using (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id));
create policy ins on est_justificativas for insert to authenticated with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy upd on est_justificativas for update to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on est_justificativas for each row execute function fn_audit();
create function fn_est_just() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if mes_fechado(new.obra_id, new.competencia) and meu_perfil() <> 'diretor' then raise exception 'Mês fechado: só o diretor altera a justificativa.'; end if;
  new.por := meu_nome(); new.em := now();
  return new;
end $$;
create trigger trg_regra before insert or update on est_justificativas for each row execute function fn_est_just();
revoke execute on function fn_est_just() from public, anon;
