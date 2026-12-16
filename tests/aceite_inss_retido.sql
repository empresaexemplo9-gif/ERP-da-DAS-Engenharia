-- Teste de aceite: INSS retido na nota de medição compensado na guia da folha (parte do cenário das guias, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_noturno_guias.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table g0 as select sum(inss + inss_patronal) v from folha_itens; grant select on g0 to authenticated;
insert into medicao_nf (medicao_id, inss_ret) select id, 500 from medicoes where nf_data = '2026-12-10';
select pg_temp.como('1');
select pg_temp.confere((select valor = (select v from g0) - 500 and descricao like '%compensado 500,00 de INSS retido em nota%' from folha_guias() where tributo = 'INSS' and competencia = '2026-12-01'),
  'guia do INSS de dezembro sai menor em R$ 500, com a compensação escrita na descrição');
select pg_temp.confere((select retido = 500 and compensado = 500 and sobra = 0 from inss_retido_saldo((select id from obras where codigo = 'DEMO-001')) where competencia = '2026-12-01'), 'saldo da retenção: tudo compensado no mês');
reset role; update medicao_nf set inss_ret = 999999;
select pg_temp.como('1');
select pg_temp.confere((select count(*) = 0 from folha_guias() where tributo = 'INSS' and competencia = '2026-12-01')
  and (select sobra = 999999 - (select v from g0) from inss_retido_saldo((select id from obras where codigo = 'DEMO-001')) where competencia = '2026-12-01'), 'retenção maior que o devido: guia zerada e a sobra fica como crédito a compensar');
\echo ACEITE INSS RETIDO: PASSOU
