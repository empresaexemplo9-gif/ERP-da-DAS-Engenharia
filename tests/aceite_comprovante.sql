-- Teste de aceite: comprovante anexado ao título baixado (parte do cenário do financeiro, DEMO-001).
create or replace function pg_temp.msg2(q text) returns text language plpgsql as $$ begin execute q; return $r$sem erro$r$; exception when others then return sqlerrm; end $$;
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_financeiro.sql
\o
select pg_temp.como('3');
select fin_comprovante('medicao', (select origem_id from fin_titulos() where origem = 'medicao' and situacao = 'pago' limit 1), 'x/fin/comprovante.pdf');
reset role;
select pg_temp.confere((select count(*) = 1 and bool_and(por = 'Fin Teste') from fin_comprovantes where path = 'x/fin/comprovante.pdf'), 'comprovante guardado junto da baixa, com quem anexou');
select pg_temp.como('3');
select pg_temp.confere((select pg_temp.msg2('select fin_comprovante(''compra'', ''nao-existe'', ''x/y.pdf'')') like 'O comprovante só pode%'), 'título que não foi baixado não recebe comprovante');
select pg_temp.como('c');
select pg_temp.confere((select pg_temp.msg2('select fin_comprovante(''medicao'', ''x'', ''x/y.pdf'')') like 'Só o financeiro%'), 'controller não anexa comprovante');
\echo ACEITE COMPROVANTE: PASSOU
