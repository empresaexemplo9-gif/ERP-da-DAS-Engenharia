-- Teste de aceite: saldo do banco de horas (parte do cenário de pessoal, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_dsr.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table ac as select c.chapa, sum(pd.he50_acima + pd.he100_acima) h from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id where ponto_competencia(pd.obra_id, pd.data) = '2026-12-01' group by 1 having sum(pd.he50_acima + pd.he100_acima) > 0;
grant select on ac to authenticated;
select pg_temp.como('1');
select pg_temp.confere((select count(*) = 0 from banco_horas((select id from o))), 'sem período tratado como banco de horas, não há saldo');
select ponto_acima_definir((select id from o), '2026-12-01', 'banco', 'Acordo de banco de horas da obra');
select pg_temp.confere((select count(*) = (select count(*) from ac) and bool_and(b.credito = ac.h and b.debito = 0 and b.saldo = ac.h) from banco_horas((select id from o)) b join ac using (chapa)), 'crédito = horas acima do limite do período marcado como banco de horas');
reset role; select set_config('request.jwt.claim.sub','',false);
insert into ponto_dias (obra_id, colaborador_id, data, tipo) select c.obra_id, c.id, '2027-01-04', 'B' from colaboradores c where c.chapa = (select chapa from ac order by chapa limit 1);
select pg_temp.como('1');
select pg_temp.confere((select debito = 8 and saldo = credito - 8 and ultima_folga = '2027-01-04' from banco_horas((select id from o)) where chapa = (select chapa from ac order by chapa limit 1)), 'folga compensada (B) em dia útil debita as 8 h da carga do dia');
\echo ACEITE BANCO DE HORAS: PASSOU
