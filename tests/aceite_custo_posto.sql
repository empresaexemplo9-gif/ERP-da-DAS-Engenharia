\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table i as select id, coalesce(fator_conversao, 1) fc from insumos order by codigo limit 1; grant select on i to authenticated;
select pg_temp.como('c');
create temp table cp as select compra_gravar(null, (select id from o), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'POSTO-1', 'serie', '1', 'data_emissao', '2027-01-05', 'obs', 'Material com frete'),
  jsonb_build_array(jsonb_build_object('insumo_id', (select id from i), 'descricao', 'Material de exemplo', 'quantidade', 100, 'unidade', 'un', 'valor_unit', 50, 'servico', 'SER.PAV', 'cc', 'CC0045'),
                    jsonb_build_object('descricao', 'Frete do material', 'quantidade', 1, 'unidade', 'un', 'valor_unit', 800, 'servico', 'SER.PAV', 'cc', 'CC0045', 'frete_insumo_id', (select id from i))),
  jsonb_build_array(jsonb_build_object('numero', 1, 'vencimento', '2027-02-10', 'valor', 5800))) id; grant select on cp to authenticated;
select pg_temp.confere((select count(*) = 0 from insumo_custo_posto((select id from o), '2027-01-01', '2027-01-31')), 'compra em rascunho ainda não conta');
reset role; select set_config('request.jwt.claim.sub','',false); update compras set status = 'aprovada' where id = (select id from cp); select pg_temp.como('c');
select pg_temp.confere((select valor_material = 5000 and valor_frete = 800 and quantidade = 100 * (select fc from i) and custo_posto = round(5800 / (100 * (select fc from i)), 4) and frete_pct = 16
  from insumo_custo_posto((select id from o), '2027-01-01', '2027-01-31')), 'custo posto na obra = (R$ 5.000 de material + R$ 800 de frete) ÷ quantidade; frete = 16% do material');
\echo ACEITE CUSTO POSTO NA OBRA: TODOS OS TESTES PASSARAM
