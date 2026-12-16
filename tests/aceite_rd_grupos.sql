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
select pg_temp.confere((select sum(realizado) = (select sum(valor) from v_custos where obra_id = (select id from o) and competencia = '2026-11-01') from rd_grupos((select id from o), '2026-11-01')), 'o realizado por grupo soma o custo lançado do mês');
select pg_temp.confere((select projetado1 = 28800 and projetado2 = 19200 and realizado = 19200 and diferenca = 0 from rd_grupos((select id from o), '2026-11-01') where servico = 'SER.PAV' and grupo = 'Equipamentos'),
  'pavimentação · equipamentos: Projetado I R$ 28.800, Projetado II R$ 19.200 (80 de 120 unidades), realizado R$ 19.200');
select pg_temp.confere((select count(distinct grupo) >= 3 and bool_and(diferenca = realizado - projetado2) from rd_grupos((select id from o), '2026-11-01') where servico = 'SER.PAV'), 'pavimentação aberta em pessoal, equipamentos e materiais; diferença = realizado − Projetado II');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from rd_grupos((select id from o), '2026-11-01')), 'financeiro não vê o RD por grupo');
\echo ACEITE RD POR GRUPO: TODOS OS TESTES PASSARAM
