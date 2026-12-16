-- Teste de aceite: folha lida por rubrica (parte do cenário das guias, com a folha de dezembro fechada; DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_noturno_guias.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table t as select sum(bruto) b, sum(liquido) l from folha_itens; grant select on t to authenticated;
select pg_temp.como('1');
select pg_temp.confere((select sum(valor) filter (where tipo = 'provento') = (select b from t) and sum(valor) filter (where tipo = 'provento') - sum(valor) filter (where tipo = 'desconto') = (select l from t)
  from folha_por_rubrica((select id from obras where codigo = 'DEMO-001'), '2026-12-01')), 'proventos por rubrica somam o bruto; proventos − descontos = líquido da folha');
select pg_temp.confere((select count(*) = 12 and bool_and(exemplo) from folha_rubricas), 'doze rubricas de referência, marcadas como exemplo até o DP conferir');
update folha_rubricas set codigo = '1001', exemplo = false where chave = 'salario';
select pg_temp.confere((select bool_and(codigo = '1001') from folha_por_rubrica((select id from obras where codigo = 'DEMO-001'), '2026-12-01') where chave = 'salario'), 'DP troca o código da rubrica e a folha passa a sair com ele');
select pg_temp.como('2'); select pg_temp.confere((select count(*) = 0 from folha_por_rubrica((select id from obras where codigo = 'DEMO-001'), '2026-12-01')) and (select count(*) = 0 from folha_rubricas), 'ADM da obra não vê a folha por rubrica');
\echo ACEITE RUBRICAS: PASSOU
