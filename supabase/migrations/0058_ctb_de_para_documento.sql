-- EAR · Contábil: de-para por tipo de documento da compra. Quando o tipo do documento (e, se informado, o centro de custo) tem
-- conta própria, ela prevalece sobre o de-para do centro de custo (ex.: fatura de energia, recibo de aluguel, CT-e de frete)

create table ctb_de_para_doc (
  id uuid primary key default gen_random_uuid(),
  tipo_doc text not null check (length(trim(tipo_doc)) > 0),
  cc text references centros_custo(codigo),          -- vazio = qualquer centro de custo
  conta text not null references ctb_contas(codigo),
  unique nulls not distinct (tipo_doc, cc)
);
alter table ctb_de_para_doc enable row level security;
revoke all on ctb_de_para_doc from anon; grant select, insert, update, delete on ctb_de_para_doc to authenticated;
create policy sel on ctb_de_para_doc for select to authenticated using (eh('financeiro','diretor'));
create policy esc on ctb_de_para_doc for all to authenticated using (eh('financeiro','diretor')) with check (eh('financeiro','diretor'));
create trigger trg_audit after insert or update or delete on ctb_de_para_doc for each row execute function fn_audit();

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('ctb_lancamentos(date, date, uuid)', 'coalesce(dp.conta, ctb_p(''transitoria'')) debito, ctb_p(''fornecedores'') credito, i.valor_total valor',
  'coalesce((select dd.conta from ctb_de_para_doc dd where dd.tipo_doc = c.tipo_doc and (dd.cc = i.cc or dd.cc is null) order by (dd.cc is null) limit 1), dp.conta, ctb_p(''transitoria'')) debito, ctb_p(''fornecedores'') credito, i.valor_total valor');
