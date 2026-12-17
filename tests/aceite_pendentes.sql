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
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000002','adm@teste'),('00000000-0000-0000-0000-000000000001','dp@teste') on conflict do nothing;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- 1. DP confere a documentação da admissão
reset role; set session_replication_role = replica;
insert into colaboradores (id, obra_id, nome, tipo, servico, situacao) select 'c0c0c0c0-0000-0000-0000-000000000009', id, 'Colaborador em admissão', 'direto', 'SER.PAV', 'enviada_dp' from o;
set session_replication_role = origin;
select pg_temp.como('2'); select pg_temp.deve_falhar('select colaborador_transicao(''c0c0c0c0-0000-0000-0000-000000000009'', ''conferir'', ''{}'')', 'ADM da obra marcar a própria admissão como conferida');
select pg_temp.como('1'); select colaborador_transicao('c0c0c0c0-0000-0000-0000-000000000009', 'conferir', '{}');
reset role;
select pg_temp.confere((select situacao = 'enviada_dp' and dp_conferida_por = 'DP Teste' and dp_conferida_em is not null from colaboradores where id = 'c0c0c0c0-0000-0000-0000-000000000009')
  and (select count(*) = 1 from notificacoes where titulo = 'Documentação da admissão conferida pelo DP'), 'DP confere a documentação: admissão fica em registro e a obra é avisada');
select pg_temp.como('1'); select colaborador_transicao('c0c0c0c0-0000-0000-0000-000000000009', 'devolver', '{"motivo":"Falta o comprovante de residência"}');
reset role; select pg_temp.confere((select situacao = 'devolvida' and dp_conferida_em is null from colaboradores where id = 'c0c0c0c0-0000-0000-0000-000000000009'), 'devolver à obra desfaz a conferência');

-- 2. ADM lança alojamento; equipe tem setor
select pg_temp.como('2');
insert into alojamentos (obra_id, descricao, fornecedor_id, valor_mensal, dia_vencimento, inicio, servico, cc) select id, 'Casa da equipe', (select id from fornecedores limit 1), 1200, 10, '2026-12-01', 'C.INDIRETO', 'CC0016' from o;
select pg_temp.confere((select count(*) = 1 from alojamentos where descricao = 'Casa da equipe'), 'ADM da obra cadastra o alojamento');
select pg_temp.como('d'); update equipes set setor = 'TERRAP';
select pg_temp.confere((select bool_and(setor = 'TERRAP') from equipes), 'equipe com setor');

-- 3. financeiro não lança despesa própria
select pg_temp.como('3');
insert into fin_avulsos (obra_id, tipo, categoria, descricao, vencimento, valor) select id, 'pagar', 'guia', 'DARF de exemplo', '2027-01-20', 100 from o;
select pg_temp.deve_falhar('insert into fin_avulsos (obra_id, tipo, categoria, descricao, vencimento, valor) select id, ''pagar'', ''outro'', ''Despesa avulsa'', ''2027-01-20'', 100 from o', 'financeiro lançar título avulso que não é guia');
select pg_temp.como('d'); insert into fin_avulsos (obra_id, tipo, categoria, descricao, vencimento, valor) select id, 'pagar', 'outro', 'Acerto autorizado pelo diretor', '2027-01-20', 100 from o;
select pg_temp.confere((select count(*) = 2 from fin_avulsos), 'guia pelo financeiro e título de outra natureza só pelo diretor');
-- 4. carga inicial de colaboradores por planilha
select pg_temp.como('2'); select pg_temp.deve_falhar('select colaboradores_importar((select id from o), ''[{"chapa":"IMP-1","nome":"Colaborador X","servico":"SER.PAV","admissao":"2026-10-01","salario":2500,"cpf":"11122233344"}]'')', 'ADM importar colaboradores');
select pg_temp.como('1');
select pg_temp.deve_falhar('select colaboradores_importar((select id from o), ''[{"chapa":"IMP-1","nome":"Colaborador X","servico":"SER.PAV","admissao":"2026-10-01","salario":2500,"cpf":"123"}]'')', 'CPF incompleto');
select pg_temp.deve_falhar('select colaboradores_importar((select id from o), ''[{"chapa":"IMP-1","nome":"Colaborador X","servico":"SER.PAV","admissao":"2026-10-01","salario":2500,"cpf":"11122233344"},{"chapa":"IMP-2","nome":"Colaborador Y","servico":"NAO.EXISTE","admissao":"2026-10-01","salario":2500,"cpf":"11122233355"}]'')', 'serviço inexistente na segunda linha');
select pg_temp.confere((select count(*) = 0 from colaboradores where chapa like 'IMP-%'), 'erro em uma linha não grava nenhuma');
select pg_temp.confere(colaboradores_importar((select id from o), '[{"chapa":"IMP-1","nome":"Colaborador X","servico":"SER.PAV","admissao":"2026-10-01","salario":2500,"cpf":"111.222.333-44","tipo":"indireto"},{"chapa":"IMP-2","nome":"Colaborador Y","servico":"SER.PAV","admissao":"2026-10-05","salario":3100.50,"cpf":"11122233355"}]') = 2, 'duas linhas importadas');
select pg_temp.confere((select count(*) = 2 and bool_and(c.situacao = 'ativo' and c.admissao is not null) and max(p.salario) = 3100.50 and bool_and(length(p.cpf) = 11) and count(*) filter (where c.tipo = 'indireto') = 1
  from colaboradores c join colaborador_privado p on p.colaborador_id = c.id where c.chapa like 'IMP-%'), 'entram ativos, com admissão, salário e CPF só com dígitos');
select pg_temp.deve_falhar('select colaboradores_importar((select id from o), ''[{"chapa":"IMP-1","nome":"Outro","servico":"SER.PAV","admissao":"2026-10-01","salario":2500,"cpf":"11122233366"}]'')', 'chapa repetida na obra');
reset role;
select 'ACEITE PENDENTES DE CADASTROS: TODOS OS TESTES PASSARAM' as resultado;
