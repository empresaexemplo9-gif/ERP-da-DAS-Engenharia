-- EAR · Chamado de mecânico com aviso, comprovante de pagamento anexado ao título e taxa de entrega da alimentação com autorização

-- 1. chamado de mecânico: toda ocorrência aberta à mão avisa o ADM de equipamentos (e o engenheiro, quando urgente)
alter table ocorrencias add column urgente boolean not null default false;
create function fn_ocorrencia_notifica() returns trigger language plpgsql security definer set search_path = public as $$
declare e equipamentos;
begin
  if new.chk_id is not null or new.status <> 'aberta' then return new; end if;   -- as geradas pelo checklist já aparecem na tela de quem o fez
  select * into e from equipamentos where id = new.equipamento_id;
  perform notificar('adm_equip', null, new.obra_id, case when new.urgente then 'URGENTE · chamado de mecânico' else 'Chamado de mecânico' end, coalesce(e.codigo || ' · ', '') || new.descricao, 'equipamentos');
  if new.urgente then perform notificar('engenheiro', null, new.obra_id, 'URGENTE · chamado de mecânico', coalesce(e.codigo || ' · ', '') || new.descricao, 'equipamentos'); end if;
  return new;
end $$;
create trigger trg_notifica after insert on ocorrencias for each row execute function fn_ocorrencia_notifica();

-- 2. comprovante de pagamento ou de recebimento guardado junto da baixa (tabela própria: a de baixas é lida inteira pela contabilidade)
create table fin_comprovantes (
  origem text not null, origem_id text not null, path text not null,
  por text default meu_nome(), em timestamptz not null default now(),
  primary key (origem, origem_id)
);
alter table fin_comprovantes enable row level security;
revoke all on fin_comprovantes from anon; grant select on fin_comprovantes to authenticated;
create policy sel on fin_comprovantes for select to authenticated using (eh('financeiro','diretor','controller'));
create trigger trg_audit after insert or update or delete on fin_comprovantes for each row execute function fn_audit();
create function fin_comprovante(p_origem text, p_id text, p_path text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor anexam o comprovante.'; end if;
  if coalesce(trim(p_path), '') = '' then raise exception 'Informe o arquivo do comprovante.'; end if;
  if not exists (select 1 from fin_estado where origem = p_origem and origem_id = p_id and pago_em is not null) then raise exception 'O comprovante só pode ser anexado a um título já baixado.'; end if;
  insert into fin_comprovantes (origem, origem_id, path) values (p_origem, p_id, p_path)
  on conflict (origem, origem_id) do update set path = excluded.path, por = meu_nome(), em = now();
end $$;
create policy anexos_ins_fin on storage.objects for insert to authenticated
  with check (bucket_id = 'anexos' and public.eh('financeiro') and public.acesso_obra(((storage.foldername(name))[1])::uuid));

-- 3. taxa de entrega de refeições: a obra registra, o engenheiro ou o diretor autoriza; só a autorizada entra no valor esperado da nota
create table alim_taxas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null, fornecedor_id uuid not null references fornecedores(id),
  valor numeric not null check (valor > 0), motivo text not null check (length(trim(motivo)) > 0),
  criado_por text default meu_nome(), autorizado_por text, autorizado_em timestamptz
);
create index on alim_taxas (obra_id, data);
alter table alim_taxas enable row level security;
revoke all on alim_taxas from anon; grant select, insert, delete on alim_taxas to authenticated;
create policy sel on alim_taxas for select to authenticated using (eh('diretor','dp','adm','engenheiro','controller') and (acesso_obra(obra_id) or acesso_pessoal(obra_id)));
create policy ins on alim_taxas for insert to authenticated with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id) and autorizado_por is null and autorizado_em is null);
create policy del on alim_taxas for delete to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id) and autorizado_em is null);
create trigger trg_audit after insert or update or delete on alim_taxas for each row execute function fn_audit();
create function alim_taxa_autorizar(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t alim_taxas;
begin
  select * into t from alim_taxas where id = p_id for update;
  if not found or meu_perfil() not in ('engenheiro','diretor') or not acesso_obra(t.obra_id) then raise exception 'Só o engenheiro da obra ou o diretor autorizam a taxa de entrega.'; end if;
  if t.autorizado_em is not null then raise exception 'Taxa já autorizada.'; end if;
  update alim_taxas set autorizado_por = meu_nome(), autorizado_em = now() where id = p_id;
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('fn_alim_trava()', '  select alim_tolerancia_pct into tol from ponto_config where obra_id = new.obra_id;',
  '  v_ap := v_ap + coalesce((select sum(x.valor) from alim_taxas x where x.obra_id = new.obra_id and x.fornecedor_id = new.fornecedor_id and x.data between n.ini and n.fim and x.autorizado_em is not null), 0);
  select alim_tolerancia_pct into tol from ponto_config where obra_id = new.obra_id;');
revoke execute on function fn_ocorrencia_notifica(), fin_comprovante(text, text, text), alim_taxa_autorizar(uuid) from public, anon;
grant execute on function fin_comprovante(text, text, text), alim_taxa_autorizar(uuid) to authenticated;
