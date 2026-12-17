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
insert into obras (id, codigo, nome) values ('0b0a0000-0000-0000-0000-000000000002', 'DEMO-002', 'Segunda obra fictícia');
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras where codigo = 'DEMO-001'));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table m as select id from medicoes where status = 'aprovada' limit 1; grant select on m to authenticated;
create temp table p as select id from planejamentos where status = 'aprovado' limit 1; grant select on p to authenticated;
select pg_temp.como('c');
insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) values ((select id from o), 'medicao', (select id from m), 'NF de serviço', 'x/med/nf.pdf');
insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) values ((select id from o), 'planejamento', (select id from p), 'Memória de cubação', 'x/plan/cubacao.pdf');
select pg_temp.confere((select count(*) = 2 and bool_and(por = 'Controller Teste') from anexos_doc), 'anexos entram em medição aprovada e em planejamento aprovado, sem reabrir o documento');
select pg_temp.deve_falhar('insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) values (''0b0a0000-0000-0000-0000-000000000002'', ''medicao'', (select id from m), ''x'', ''x/y.pdf'')', 'anexar em obra a que o usuário não tem acesso');
select pg_temp.deve_falhar('insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) values ((select id from o), ''medicao'', (select id from p), ''x'', ''x/y.pdf'')', 'anexo apontando para um documento que não é do tipo informado');
delete from anexos_doc; select pg_temp.confere((select count(*) = 2 from anexos_doc), 'controller não apaga anexo');
select pg_temp.como('3');
insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) values ((select id from o), 'medicao', (select id from m), 'Comprovante de entrega da NF', 'x/med/protocolo.pdf');
select pg_temp.deve_falhar('insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) values ((select id from o), ''planejamento'', (select id from p), ''x'', ''x/y.pdf'')', 'financeiro anexar no planejamento');
select pg_temp.como('d'); select excluir_com_motivo('anexos_doc', (select id from anexos_doc where descricao = 'NF de serviço'), 'Anexo trocado'); select pg_temp.confere((select count(*) = 2 from anexos_doc), 'só o diretor remove anexo');
\echo ACEITE ANEXOS DE DOCUMENTOS: TODOS OS TESTES PASSARAM
