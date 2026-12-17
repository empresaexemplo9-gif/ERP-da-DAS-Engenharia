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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('c');
select pg_temp.confere((select planejado = 28800 and ajustado = 19200 and realizado = 19200 and efeito_producao = -9600 and desvio = 0 from equip_plan_real((select id from o), '2026-11-01') where servico = 'SER.PAV'),
  'novembro: plano de R$ 28.800 em 30 dias; com 80 de 120 unidades produzidas, o ajustado é R$ 19.200; realizado R$ 19.200 → efeito da produção −R$ 9.600 e desvio de custo zero');
select pg_temp.confere((select horas_plan = 128 and horas_real = 128 and custo_hora_plan = 150 and custo_hora_real = 150 from equip_plan_real((select id from o), '2026-11-01') where servico = 'SER.PAV'),
  'horas: 128 h planejadas para a produção feita × 128 h apontadas, a R$ 150 por hora nos dois');
select pg_temp.confere((select bool_and(coalesce(efeito_preco, 0) + coalesce(efeito_horas, 0) = desvio) and bool_and(medido = 0) from equip_plan_real((select id from o), '2026-11-01') where horas_real > 0 and horas_plan > 0),
  'o desvio se divide em efeito do preço e efeito das horas; sem medição de locação aprovada o medido é zero');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from equip_plan_real((select id from o), '2026-11-01')), 'financeiro não vê o comparativo de equipamentos');
\echo ACEITE EQUIPAMENTOS PLANEJADO X REALIZADO: TODOS OS TESTES PASSARAM
