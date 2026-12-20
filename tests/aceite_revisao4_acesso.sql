-- Teste de aceite da revisão 4: acesso, segurança e regras gerais (obra fictícia DEMO-001).
-- Roda inteiro numa transação e desfaz tudo no fim.
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),
  ('00000000-0000-0000-0000-00000000000f','fin@teste'),('00000000-0000-0000-0000-00000000000a','adm@teste'),('00000000-0000-0000-0000-00000000000b','admeq@teste'),('00000000-0000-0000-0000-000000000009','dp@teste') on conflict do nothing;
insert into perfis (user_id, nome, perfil) values ('00000000-0000-0000-0000-00000000000d','Dir Teste','diretor'),('00000000-0000-0000-0000-00000000000e','Eng Teste','engenheiro'),
  ('00000000-0000-0000-0000-00000000000c','Controller Teste','controller'),('00000000-0000-0000-0000-00000000000f','Fin Teste','financeiro'),('00000000-0000-0000-0000-00000000000a','Adm Teste','adm'),
  ('00000000-0000-0000-0000-00000000000b','AdmEq Teste','adm_equip'),('00000000-0000-0000-0000-000000000009','DP Teste','dp')
  on conflict (user_id) do update set perfil = excluded.perfil, nome = excluded.nome;
insert into usuario_obras select u, (select id from obras where codigo = 'DEMO-001') from unnest(array['00000000-0000-0000-0000-00000000000e','00000000-0000-0000-0000-00000000000c','00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000b']::uuid[]) u on conflict do nothing;
grant usage on schema public, auth, storage to authenticated; grant select, insert on storage.objects to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,true), set_config('request.jwt.claims','{"aal":"aal2"}',true) $$;
create function pg_temp.raiz() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true), set_config('request.jwt.claims','',true) $$;
create function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
create temp table o on commit drop as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
delete from regras where chave = 'controller_ve_pessoal';

-- 1. custo de terceiro: a origem não muda depois de gravado, e só o aprovado vira título em aberto
select pg_temp.como('c');
insert into lancamentos_custo (id, obra_id, data, servico, cc, origem, descricao, valor, fornecedor_id) select 'cccccccc-0000-0000-0000-000000000001', id, '2026-12-10', 'SER.PAV', 'CC0034', 'ajuste', 'Ajuste de exemplo', 500, (select id from fornecedores limit 1) from o;
insert into lancamentos_custo (id, obra_id, data, servico, cc, origem, descricao, valor, fornecedor_id) select 'cccccccc-0000-0000-0000-000000000002', id, '2026-12-10', 'SER.PAV', 'CC0034', 'terceiro', 'Serviço de exemplo', 100, (select id from fornecedores limit 1) from o;
select pg_temp.deve_falhar($$update lancamentos_custo set origem = 'terceiro' where id = 'cccccccc-0000-0000-0000-000000000001'$$, 'controller trocar a origem de ajuste para terceiro');
select pg_temp.deve_falhar($$update lancamentos_custo set terc_medicao_id = gen_random_uuid() where id = 'cccccccc-0000-0000-0000-000000000002'$$, 'ligar o lançamento a uma medição à mão');
update lancamentos_custo set descricao = 'Ajuste de exemplo, corrigido', valor = 510 where id = 'cccccccc-0000-0000-0000-000000000001';
select pg_temp.confere((select valor = 510 from lancamentos_custo where id = 'cccccccc-0000-0000-0000-000000000001'), 'os demais campos do lançamento manual continuam editáveis');
select pg_temp.deve_falhar($$insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref) select id, '2026-12-10', 'SER.PAV', 'CC0031', 'folha', 'Folha digitada', 10, 'FOLHA 12/2026' from o$$, 'lançamento manual com a referência reservada da folha');
insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref) select id, '2026-12-10', 'SER.PAV', 'CC0031', 'folha', 'Resumo de folha digitado', 10, 'Resumo dez/2026' from o;
select pg_temp.raiz();
insert into lancamentos_custo (id, obra_id, data, servico, cc, origem, descricao, valor, ref) select 'cccccccc-0000-0000-0000-000000000003', id, '2026-12-31', 'SER.PAV', 'CC0031', 'folha', 'Equipe direta · folha 12/2026', 1000, 'FOLHA 12/2026' from o;
insert into lancamentos_custo (id, obra_id, data, servico, cc, origem, descricao, valor, fornecedor_id) select 'cccccccc-0000-0000-0000-000000000004', id, '2026-12-10', 'SER.PAV', 'CC0034', 'terceiro', 'Carga do administrador', 70, (select id from fornecedores limit 1) from o;
select pg_temp.confere((select aprovacao = 'aprovada' from lancamentos_custo where id = 'cccccccc-0000-0000-0000-000000000004'), 'custo de terceiro vindo de carga do administrador nasce aprovado');
select pg_temp.confere((select count(*) = 0 from lancamentos_custo where origem = 'terceiro' and terc_medicao_id is null and aprovacao is null), 'não sobra custo de terceiro manual sem situação de aprovação');
select pg_temp.como('c');
select pg_temp.deve_falhar($$update lancamentos_custo set valor = 1 where id = 'cccccccc-0000-0000-0000-000000000003'$$, 'controller alterar o custo gerado pela folha');
select pg_temp.como('d');
select pg_temp.deve_falhar($$update lancamentos_custo set valor = 1 where id = 'cccccccc-0000-0000-0000-000000000003'$$, 'diretor alterar à mão o custo gerado pela folha');
select pg_temp.como('f');
select pg_temp.confere((select situacao = 'pendente_aprovacao' from fin_titulos(null) where origem = 'terceiro' and origem_id = 'cccccccc-0000-0000-0000-000000000002'), 'custo de terceiro aguardando aprovação não é título em aberto');
select pg_temp.confere((select situacao = 'aberto' from fin_titulos(null) where origem = 'terceiro' and origem_id = 'cccccccc-0000-0000-0000-000000000004'), 'o aprovado é título em aberto');
select pg_temp.confere((select count(*) = 0 from fin_titulos(null) where origem_id = 'cccccccc-0000-0000-0000-000000000001'), 'o ajuste não aparece em contas a pagar');
select pg_temp.como('e'); select custo_terceiro_aprovar('cccccccc-0000-0000-0000-000000000002');
select pg_temp.como('d'); select custo_terceiro_aprovar('cccccccc-0000-0000-0000-000000000002');
select pg_temp.como('f');
select pg_temp.confere((select situacao = 'aberto' from fin_titulos(null) where origem_id = 'cccccccc-0000-0000-0000-000000000002'), 'depois do engenheiro e do diretor, o título fica em aberto');

-- 2. auditoria: o engenheiro vê a trilha operacional da obra, sem folha, eventos nem ponto
select pg_temp.raiz();
insert into folha_itens (obra_id, competencia, colaborador_id, salario_base, dias_pagos, bruto, liquido) select o.id, '2026-09-01', (select id from colaboradores where obra_id = o.id limit 1), 4321, 30, 4321, 3900 from o;
insert into folha_eventos (obra_id, colaborador_id, tipo, competencia, data_ref, bruto, liquido, status) select o.id, (select id from colaboradores where obra_id = o.id limit 1), 'ferias', '2026-10-01', '2026-10-01', 5555, 5000, 'calculado' from o;
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 0 from auditoria where tabela in ('folha_itens','folha_eventos','dgp','ponto_dias','colaboradores','colaborador_privado','usuario_obras')), 'engenheiro não lê folha, eventos, ponto nem pessoal pela auditoria');
select pg_temp.confere((select count(*) > 0 from auditoria where tabela = 'lancamentos_custo') and (select count(*) > 0 from auditoria where tabela = 'producao'), 'engenheiro continua vendo a trilha de custos e de produção da obra');
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 2 from auditoria where tabela in ('folha_itens','folha_eventos') and (depois->>'bruto')::numeric in (4321, 5555)), 'diretor vê a trilha da folha');

-- 3. acesso ao pessoal depende do perfil
select pg_temp.como('b');
select pg_temp.confere(not acesso_pessoal((select id from o)) and (select count(*) = 0 from pessoal_colaborador_mes((select id from o), '2026-12-01'))
  and (select count(*) = 0 from ponto_pendencias((select id from o), '2026-12-01')) and (select count(*) = 0 from he_acima_painel((select id from o), '2026-01-01', '2026-12-31'))
  and (select count(*) = 0 from banco_horas((select id from o))), 'ADM de equipamentos não lê ponto nem horas extras por pessoa');
select pg_temp.confere((select count(*) > 0 from operadores_lista((select id from o))), 'mas continua escolhendo o operador do equipamento');
select pg_temp.como('c');
select pg_temp.confere(not acesso_pessoal((select id from o)) and (select count(*) = 0 from pessoal_colaborador_mes((select id from o), '2026-12-01')), 'controller sem a regra não lê o ponto por pessoa');
select pg_temp.confere((select count(*) > 0 from alim_lista((select id from o), '2026-12-01')), 'controller continua com a lista da alimentação');
select pg_temp.como('d'); insert into regras (chave, valor) values ('controller_ve_pessoal', 'true');
select pg_temp.como('c');
select pg_temp.confere(acesso_pessoal((select id from o)) and (select count(*) > 0 from pessoal_colaborador_mes((select id from o), '2026-12-01')) and (select count(*) > 0 from colaboradores)
  and (select count(*) = 0 from colaborador_privado), 'com a regra ligada o controller consulta pessoal e ponto, sem salário');
update colaboradores set nome = nome || ' x'; select pg_temp.confere((select count(*) = 0 from colaboradores where nome like '% x'), 'e não altera o cadastro de pessoal');
select pg_temp.como('a'); select pg_temp.confere(acesso_pessoal((select id from o)) and (select count(*) > 0 from ponto_dias) and (select count(*) > 0 from pessoal_colaborador_mes((select id from o), '2026-12-01')), 'ADM da obra mantém o acesso ao pessoal');
select pg_temp.como('e'); select pg_temp.confere(acesso_pessoal((select id from o)) and (select count(*) > 0 from colaboradores), 'engenheiro da obra mantém o acesso ao pessoal');
select pg_temp.como('9'); select pg_temp.confere(acesso_pessoal((select id from o)) and (select count(*) > 0 from colaborador_privado), 'DP mantém o acesso ao pessoal de todas as obras');
select pg_temp.como('f'); select pg_temp.confere(not acesso_pessoal((select id from o)), 'financeiro não entra pelo acesso de pessoal');

-- 6. comprovante de título sem obra: pasta de identificador zerado, aceita para financeiro e diretor
select pg_temp.como('f');
insert into storage.objects (bucket_id, name) values ('anexos', '00000000-0000-0000-0000-000000000000/financeiro/1-comprovante.pdf');
select pg_temp.confere((select count(*) = 1 from storage.objects where name like '00000000-0000-0000-0000-000000000000/financeiro/%'), 'financeiro anexa e lê o comprovante de título sem obra');
select pg_temp.como('c');
select pg_temp.deve_falhar($$insert into storage.objects (bucket_id, name) values ('anexos', '00000000-0000-0000-0000-000000000000/financeiro/2.pdf')$$, 'controller gravar na pasta sem obra');
select pg_temp.confere((select count(*) = 0 from storage.objects where name like '00000000-0000-0000-0000-000000000000/%'), 'e também não lê o que está nela');

-- 8. fechamentos: o retrato financeiro não vai para os perfis de campo
select pg_temp.raiz();
insert into fechamentos (obra_id, competencia, status, fechado_por, fechado_em, snapshot) select id, '2025-03-01', 'fechado', 'Eng Teste', now(), '{"custo": 123}' from o;
select pg_temp.como('b');
select pg_temp.confere((select count(*) = 0 from fechamentos) and (select count(*) = 1 and bool_and(status = 'fechado' and fechado_por = 'Eng Teste') from fechamentos_lista((select id from o)) where competencia = '2025-03-01'),
  'ADM de equipamentos vê a situação do mês, não o retrato financeiro');
select pg_temp.como('a'); select pg_temp.confere((select count(*) = 0 from fechamentos) and (select count(*) >= 1 from fechamentos_lista((select id from o))), 'ADM da obra idem');
select pg_temp.como('9'); select pg_temp.confere((select count(*) = 0 from fechamentos) and (select count(*) = 0 from fechamentos_lista((select id from o))), 'DP não consulta fechamento de obra');
select pg_temp.como('c'); select pg_temp.confere((select snapshot->>'custo' = '123' from fechamentos where competencia = '2025-03-01'), 'controller continua lendo o fechamento completo');
select pg_temp.como('f'); select pg_temp.confere((select count(*) = 1 from fechamentos where competencia = '2025-03-01'), 'financeiro também');
select pg_temp.como('a'); select pg_temp.confere(mes_fechado((select id from o), '2025-03-15'), 'a trava de mês fechado não depende da leitura da tabela');

-- 9. chave de cadastro em uso
select pg_temp.como('d');
select pg_temp.confere(cadastro_em_uso('servicos', 'SER.PAV') and cadastro_em_uso('centros_custo', 'CC0045'), 'serviço e centro de custo com lançamentos estão em uso');
insert into servicos (codigo, nome, ordem) values ('SER.NOVO', 'Serviço novo de exemplo', 98);
select pg_temp.confere(not cadastro_em_uso('servicos', 'SER.NOVO'), 'serviço recém-criado pode ter o código corrigido');
update servicos set codigo = 'SER.NOVO2' where codigo = 'SER.NOVO';
select pg_temp.confere(not cadastro_em_uso('gcc', (select nome from gcc limit 1)), 'grupo de centro de custo pode ser renomeado (os centros acompanham)');

select pg_temp.raiz();
rollback;
\echo ACEITE REVISAO 4 ACESSO: TODOS OS TESTES PASSARAM
