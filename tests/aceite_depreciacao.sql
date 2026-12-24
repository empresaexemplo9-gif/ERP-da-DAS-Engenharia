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
update equipamentos set propriedade = 'proprio', valor_aquisicao = 121000, valor_residual = 1000, data_aquisicao = '2026-10-15', vida_util_meses = 60 where codigo = 'EQ-DEMO';
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 3 and bool_and(quota = 2000) and max(acumulada) = 6000 and min(saldo) = 115000 and min(data) = '2026-10-31' from equip_depreciacao('2026-01-01', '2026-12-31')),
  'R$ 120.000 depreciáveis em 60 meses: R$ 2.000 por mês desde outubro, R$ 6.000 acumulados em dezembro');
select pg_temp.confere((select count(*) = 1 and bool_and(debito = '4.1.07' and credito = '1.2.09' and valor = 2000 and obra_id = (select id from obras where codigo = 'DEMO-001')) from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Depreciação'),
  'quota de dezembro lançada: custo de depreciação a depreciação acumulada, na obra em que o equipamento está');
select pg_temp.confere((select debitos = creditos from (select sum(debitos) debitos, sum(creditos) creditos from ctb_balancete('2026-12-01', '2026-12-31')) b), 'balancete continua fechando');
select pg_temp.como('d'); update equipamentos set propriedade = 'alugado', locador = 'Locadora de exemplo' where codigo = 'EQ-DEMO'; reset role;
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from equip_depreciacao('2026-01-01', '2026-12-31')), 'equipamento alugado não deprecia');
\echo ACEITE DEPRECIAÇÃO: TODOS OS TESTES PASSARAM
