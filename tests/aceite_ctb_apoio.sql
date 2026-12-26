-- Teste de aceite: apoio contábil, títulos em aberto numa data (parte do cenário do financeiro, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_financeiro.sql
\o
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 1 and bool_and(valor = 50000 and emissao = '2026-12-10') from ctb_apoio('2026-12-12') where tipo = 'receber'), 'em 12/12 a NF de 10/12 (R$ 50.000 líquidos) está em aberto a receber');
select pg_temp.confere((select count(*) = 0 from ctb_apoio('2026-12-31') where tipo = 'receber'), 'em 31/12 já foi recebida (baixa em 14/12) e sai da posição');
select pg_temp.confere((select count(*) = 0 from ctb_apoio('2026-12-09') where tipo = 'receber'), 'em 09/12 a nota ainda não existia');
-- os títulos avulsos do cenário nascem com a data de hoje: a posição é conferida no fim de dezembro ou hoje, o que vier depois (vale em qualquer data)
select greatest(date '2026-12-31', current_date) as pos \gset
select pg_temp.confere((select sum(valor) from ctb_apoio(:'pos') where tipo = 'pagar') = (select sum(valor) from fin_titulos() t where t.tipo = 'pagar' and t.situacao <> 'projetado' and t.origem not in ('projetado','custo_proj')
  and (t.pago_em is null or t.pago_em > :'pos')), 'a pagar em aberto na data = títulos com origem até a data e ainda não pagos nela');
\echo ACEITE APOIO CONTÁBIL: PASSOU
