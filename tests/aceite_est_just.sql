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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000e','adm','ADM Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table i as select id from insumos limit 1; grant select on i to authenticated;
select pg_temp.como('e'); select pg_temp.deve_falhar('insert into est_justificativas (obra_id, competencia, insumo_id, texto) values ((select id from o), ''2026-12-01'', (select id from i), ''x'')', 'ADM da obra justificar o comprado × aplicado');
select pg_temp.como('c');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) values ((select id from o), '2026-12-01', (select id from i), 'Estoque de segurança para o recesso');
update est_justificativas set texto = 'Estoque de segurança para o recesso de fim de ano';
select pg_temp.confere((select count(*) = 1 and bool_and(por = 'Controller Teste' and texto like '%fim de ano') from est_justificativas), 'justificativa por material e mês, com quem escreveu; pode ser corrigida');
select pg_temp.como('e'); select pg_temp.confere((select count(*) = 1 from est_justificativas), 'ADM da obra lê a justificativa');
select pg_temp.como('d');
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from o), '2026-12-01', servico, cc, 'Desvio conferido' from rd_pendencias((select id from o), '2026-12-01');
select pg_temp.deve_falhar('select fechar_mes((select id from o), ''2026-12-01'')', 'fechar o mês antes da folha sem ressalva');
select fechar_mes_ciente((select id from o), '2026-12-01', 'Folha em conferência no DP');
select pg_temp.confere((select ressalvas like '%folha%Justificativa%Folha em conferência no DP' from fechamentos where obra_id = (select id from o) and competencia = '2026-12-01'), 'o fechamento com ressalva guarda a pendência e a justificativa');
select pg_temp.como('c'); select pg_temp.deve_falhar('update est_justificativas set texto = ''outra''', 'controller alterar justificativa de mês fechado');
\echo ACEITE JUSTIFICATIVA DE ESTOQUE: TODOS OS TESTES PASSARAM
