-- Teste de aceite: resultado da obra por mês e prazo médio de recebimento (parte do cenário do financeiro, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_financeiro.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 12 from obra_resultado((select id from obras where codigo = 'DEMO-001'), 2026)), 'resultado da obra traz os 12 meses do ano');
select pg_temp.confere((select faturado = 50000 and recebido = 50000 from obra_resultado((select id from obras where codigo = 'DEMO-001'), 2026) where mes = 12), 'dezembro: NF de R$ 50.000 faturada e recebida');
select pg_temp.confere((select fat > 0 and resultado = fat - custo - impostos - adm_central from obra_resultado((select id from obras where codigo = 'DEMO-001'), 2026) where mes = 11), 'novembro (competência da medição): resultado = faturamento − custo − impostos − adm. central');
select pg_temp.confere((select recebidos = 1 and valor_recebido = 50000 and prazo_medio = 4 and em_aberto = 0 from prazo_recebimento() where obra = 'DEMO-001'), 'prazo médio de recebimento: NF de 10/12 recebida em 14/12 = 4 dias');
\echo ACEITE RESULTADO DA OBRA: PASSOU
