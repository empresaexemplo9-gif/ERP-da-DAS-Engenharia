-- Teste de aceite: mão de obra prevista × paga (parte do cenário das guias, com a folha de dezembro fechada; DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_noturno_guias.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table t as select co.tipo, sum(fi.custo_total) v, count(*) n from folha_itens fi join colaboradores co on co.id = fi.colaborador_id group by 1; grant select on t to authenticated;
select pg_temp.como('1');
select pg_temp.confere((select sum(pago) = (select round(sum(v), 2) from t) and sum(pessoas) = (select sum(n) from t) from pessoal_previsto_pago((select id from obras where codigo = 'DEMO-001'), '2026-12-01')), 'pago bate com o custo total da folha fechada, por serviço e tipo');
select pg_temp.confere((select sum(previsto) > 0 and bool_and(diferenca = pago - previsto) from pessoal_previsto_pago((select id from obras where codigo = 'DEMO-001'), '2026-12-01')), 'previsto vem do planejamento aprovado; diferença = pago − previsto');
select pg_temp.como('2'); select pg_temp.confere((select count(*) = 0 from pessoal_previsto_pago((select id from obras where codigo = 'DEMO-001'), '2026-12-01')), 'ADM da obra não vê o quadro de custo de pessoal');
\echo ACEITE PESSOAL PREVISTO X PAGO: PASSOU
