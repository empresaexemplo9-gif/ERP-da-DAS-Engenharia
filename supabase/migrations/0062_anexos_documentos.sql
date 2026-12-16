-- EAR · Anexos de documentos que ficam congelados depois de aprovados: nota fiscal e boletim da medição do cliente,
-- memória de cubação e levantamentos do planejamento. O anexo entra a qualquer momento, sem reabrir o documento.

create table anexos_doc (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  tipo text not null check (tipo in ('medicao','planejamento')),
  ref_id uuid not null,
  descricao text not null check (length(trim(descricao)) > 0),
  path text not null, por text default meu_nome(), em timestamptz not null default now()
);
create index on anexos_doc (tipo, ref_id);
alter table anexos_doc enable row level security;
revoke all on anexos_doc from anon; grant select, insert, delete on anexos_doc to authenticated;
create policy sel on anexos_doc for select to authenticated using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create policy ins on anexos_doc for insert to authenticated with check (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao'))
  and case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
                else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);
create policy del on anexos_doc for delete to authenticated using (eh('diretor') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on anexos_doc for each row execute function fn_audit();
