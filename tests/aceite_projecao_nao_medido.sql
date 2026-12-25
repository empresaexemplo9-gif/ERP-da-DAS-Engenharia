-- Teste de aceite: na projeção nova, a parte executada e não medida de um item é sugerida no mês previsto de medição.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('e');
create temp table t as select projecao_nova((select id from o), 2026) id; grant select on t to authenticated;
-- a obra de demonstração tem 20 já executados e não medidos, com medição prevista para dezembro (metade do saldo de 40)
select projecao_itens_gerar((select id from t));
select pg_temp.confere((select saldo_qtd = 40 and qtd_exec = 20 and pct[11] = 30 and pct[12] = 70 from projecao_itens where projecao_id = (select id from t)),
  'os 20 já executados (50% do saldo) vão para o mês previsto de medição e o resto segue o plano: 30% em novembro e 70% em dezembro');
select pg_temp.confere((select (select sum(x) from unnest(pct) x) = 100 from projecao_itens where projecao_id = (select id from t)), 'a distribuição continua somando 100%');
-- sem mês previsto informado, vale só a distribuição do planejamento
update producao set mes_previsto_medicao = null where obra_id = (select id from o) and mes_previsto_medicao is not null;
select projecao_itens_gerar((select id from t));
select pg_temp.confere((select pct[11] = 60 and pct[12] = 40 from projecao_itens where projecao_id = (select id from t)),
  'sem mês previsto de medição, o saldo segue a distribuição do planejamento (60% em novembro e 40% em dezembro)');
reset role;
\echo ACEITE PROJEÇÃO EXECUTADO E NÃO MEDIDO: TODOS OS TESTES PASSARAM
