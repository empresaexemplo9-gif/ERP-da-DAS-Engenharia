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
select usuario_definir('00000000-0000-0000-0000-00000000000e','adm','ADM Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('e');
select pg_temp.deve_falhar('insert into caixa_reposicoes (obra_id, valor, responsavel) values ((select id from o), 1000, ''ADM Teste'')', 'ADM da obra registrar a própria reposição');
select pg_temp.como('c'); insert into caixa_reposicoes (obra_id, data, valor, responsavel, documento) values ((select id from o), '2026-12-01', 1000, 'ADM Teste', 'PIX 001');
select pg_temp.como('e');
select pg_temp.deve_falhar('insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor) values ((select id from o), ''2026-12-03'', ''C.INDIRETO'', ''CC0019'', ''caixa'', ''Sem comprovante'', 50)', 'despesa do caixa sem comprovante');
insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, anexo_path, responsavel) values ((select id from o), '2026-12-03', 'C.INDIRETO', 'CC0019', 'caixa', 'Material de limpeza', 120, 'x/caixa/cupom1.jpg', 'ADM Teste'),
  ((select id from o), '2026-12-04', 'C.INDIRETO', 'CC0019', 'caixa', 'Lançado em duplicidade', 80, 'x/caixa/cupom2.jpg', 'ADM Teste');
select pg_temp.confere((select entregue = 1000 and gasto = 200 and saldo = 800 from caixa_saldo((select id from o))), 'prestação de contas: R$ 1.000 entregues, R$ 200 gastos, R$ 800 em mãos');
select pg_temp.como('c');
select pg_temp.deve_falhar('update lancamentos_custo set cancelado = true where descricao = ''Lançado em duplicidade''', 'cancelar lançamento sem motivo');
update lancamentos_custo set cancelado = true, cancelado_motivo = 'Cupom lançado duas vezes' where descricao = 'Lançado em duplicidade';
select pg_temp.confere((select cancelado_por = 'Controller Teste' and cancelado_em is not null from lancamentos_custo where descricao = 'Lançado em duplicidade') and (select saldo = 880 from caixa_saldo((select id from o))), 'cancelamento com motivo, autor e data; saldo do caixa volta para R$ 880');
select pg_temp.deve_falhar('update lancamentos_custo set cancelado = false where descricao = ''Lançado em duplicidade''', 'reativar lançamento cancelado');
\echo ACEITE CAIXA E CANCELAMENTO: TODOS OS TESTES PASSARAM
