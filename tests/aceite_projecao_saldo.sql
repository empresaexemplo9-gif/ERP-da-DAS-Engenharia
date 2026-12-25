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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('e');
create temp table pj as select projecao_nova((select id from o), 2026) id; grant select on pj to authenticated;
select pg_temp.confere((select count(*) = 1 and bool_and(saldo_qtd = 40 and preco = 1000 and valor = 40000 and qtd_exec = 20 and pct[11] = 30 and pct[12] = 70) from projecao_itens where projecao_id = (select id from pj)),
  'projeção nasce com o saldo a medir do contrato (40 un × R$ 1.000): os 20 já executados no mês previsto de medição (dezembro) e o resto como no planejamento');
select pg_temp.deve_falhar('select projecao_item_dist((select id from pj), (select item_id from projecao_itens), ''{0,0,0,0,0,0,0,0,0,0,50,70}'')', 'distribuir mais de 100% do saldo');
select pg_temp.deve_falhar('update projecao_itens set valor = 1', 'alterar o saldo do item direto na tabela');
select projecao_item_dist((select id from pj), (select item_id from projecao_itens), '{0,0,0,0,0,0,0,0,0,0,25,50}');
select pg_temp.confere(projecao_aplicar_saldo((select id from pj)) = 30000, 'recalcular pelo saldo devolve o total dos meses em aberto (R$ 30.000)');
select pg_temp.confere((select faturamento = 10000 from projecao_meses where projecao_id = (select id from pj) and mes = 11)
  and (select faturamento = 20000 from projecao_meses where projecao_id = (select id from pj) and mes = 12), 'faturamento dos meses em aberto recalculado pelo saldo: 25% em novembro, 50% em dezembro, 25% fica para depois');
select pg_temp.como('c'); select pg_temp.deve_falhar('select projecao_aplicar_saldo((select id from pj))', 'controller recalcular a projeção');
select pg_temp.confere((select count(*) = 1 from projecao_itens), 'controller consulta os itens da projeção');
select pg_temp.como('e'); select projecao_salvar((select id from pj));
select pg_temp.deve_falhar('select projecao_item_dist((select id from pj), (select item_id from projecao_itens), ''{0,0,0,0,0,0,0,0,0,0,0,100}'')', 'alterar a distribuição de projeção salva');
create temp table pj2 as select projecao_nova((select id from o), 2026) id; grant select on pj2 to authenticated;
select pg_temp.confere((select pct[11] = 25 and pct[12] = 50 from projecao_itens where projecao_id = (select id from pj2)), 'a projeção seguinte herda a distribuição da anterior');
\echo ACEITE PROJEÇÃO PELO SALDO: TODOS OS TESTES PASSARAM
