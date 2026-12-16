-- Teste de aceite: horas acima do limite pagas ou levadas ao banco de horas (parte do cenário de pessoal, DEMO-001).
create or replace function pg_temp.msg3(q text) returns text language plpgsql as $$ begin execute q; return $r$sem erro$r$; exception when others then return sqlerrm; end $$;
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_dsr.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table antes as select chapa, he50_h, he100_h, acima_h, liquido from f; grant select on antes to authenticated;
select pg_temp.confere((select sum(acima_h) > 0 from antes), 'o cenário tem horas acima do limite');
select pg_temp.como('1');
select pg_temp.confere((select pg_temp.msg3('select ponto_acima_definir((select id from o), ''2026-12-01'', ''banco'', '' '')') like 'Informe o motivo%'), 'tratamento sem motivo é recusado');
select ponto_acima_definir((select id from o), '2026-12-01', 'banco', 'Acordo de banco de horas da obra');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.he50_h + f.he100_h = a.he50_h + a.he100_h - a.acima_h and f.acima_banco_h = a.acima_h and (a.acima_h = 0 or f.liquido < a.liquido)) from f join antes a using (chapa)),
  'no banco de horas, as horas acima do limite saem das extras pagas, ficam registradas e o líquido diminui');
select ponto_acima_definir((select id from o), '2026-12-01', 'pagar', 'Volta ao padrão');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.he50_h = a.he50_h and f.he100_h = a.he100_h and f.acima_banco_h = 0 and f.liquido = a.liquido) from f join antes a using (chapa)), 'de volta a "pagar", a folha é a mesma de antes');
\echo ACEITE HORAS ACIMA NO BANCO: PASSOU
