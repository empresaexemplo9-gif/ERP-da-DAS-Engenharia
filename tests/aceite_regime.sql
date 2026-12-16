\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('3');
insert into imp_municipios (obra_id, municipio, iss_aliquota) select id, 'Município A', 5 from o;
create temp table base as select imposto_pct((select id from o), '2026-12-01') p;
select pg_temp.confere((select p = 5 + 6.73 from base), 'sem linha por regime, vale a alíquota federal geral (6,73%) mais o ISS');
insert into imp_federais (tipo_obra, regime, descricao, aliquota, vigencia_ini) values ('obra', 'Lucro real', 'PIS e COFINS não cumulativos (exemplo)', 9.25, '2026-01-01');
select pg_temp.confere(imposto_pct((select id from o), '2026-12-01') = 5 + 6.73, 'linha de outro regime não afeta a obra');
reset role; update obras set regime = 'Lucro real' where codigo = 'DEMO-001';
select pg_temp.como('3');
select pg_temp.confere(imposto_pct((select id from o), '2026-12-01') = 5 + 9.25, 'obra no lucro real usa só as linhas do seu regime (9,25%)');
select pg_temp.confere((select count(*) = 1 and bool_and(aliquota = 9.25) from imp_apuracao((select id from o), '2026-11-01') where tributo not like 'ISSQN%'), 'a apuração do mês segue o mesmo regime');
\echo ACEITE IMPOSTO POR REGIME: TODOS OS TESTES PASSARAM
