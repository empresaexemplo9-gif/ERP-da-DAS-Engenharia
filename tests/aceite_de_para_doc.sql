-- Teste de aceite: de-para contábil por tipo de documento (parte do cenário contábil, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_contabil.sql
\o
select pg_temp.como('3');
create temp table antes as select distinct debito from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Compra aprovada';
select pg_temp.confere((select count(*) = 1 from antes), 'antes: a compra de novembro cai na conta do de-para do centro de custo');
insert into ctb_de_para_doc (tipo_doc, conta) values ('Recibo', '4.1.03');
select pg_temp.confere((select bool_and(debito = (select debito from antes)) from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Compra aprovada'), 'regra para outro tipo de documento não muda a NF-e');
insert into ctb_de_para_doc (tipo_doc, conta) values ('NF-e', '4.1.02');
select pg_temp.confere((select bool_and(debito = '4.1.02') from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Compra aprovada'), 'regra do tipo de documento prevalece sobre o centro de custo');
insert into ctb_de_para_doc (tipo_doc, cc, conta) select 'NF-e', i.cc, '4.1.06' from compra_itens i limit 1;
select pg_temp.confere((select bool_or(debito = '4.1.06') from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Compra aprovada'), 'regra com tipo de documento e centro de custo é a mais específica');
select pg_temp.confere((select sum(debitos) = sum(creditos) from ctb_balancete('2026-11-01', '2026-11-30')), 'balancete continua fechando');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from ctb_de_para_doc), 'controller não vê nem altera o de-para');
\echo ACEITE DE-PARA POR DOCUMENTO: PASSOU
