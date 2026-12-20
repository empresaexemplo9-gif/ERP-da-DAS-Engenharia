-- Teste de aceite: arquivo de pagamento ao banco (dados da remessa), sobre a obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),
 ('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste');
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
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
update folha_parametros set exemplo = false where ano = 2026;
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fin_contas (id, nome, banco, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 'Banco de exemplo', 100000, '2026-12-01');
insert into fornecedores (id, razao, cnpj, banco_codigo, agencia, conta, conta_dv) values ('55555555-5555-5555-5555-555555555555', 'Fornecedor com banco', '00.000.000/0002-72', '001', '4321', '11122', '3'),
  ('66666666-6666-6666-6666-666666666666', 'Fornecedor sem banco', '00.000.000/0003-53', null, null, null, null);
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777771', (select id from o), '55555555-5555-5555-5555-555555555555', 'R-1', '2026-12-01', 'aprovada', 'x'),
  ('77777777-7777-7777-7777-777777777772', (select id from o), '66666666-6666-6666-6666-666666666666', 'R-2', '2026-12-01', 'aprovada', 'x');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777771', 'Item', 1, 1500.50, 'SER.PAV', 'CC0045'), ('77777777-7777-7777-7777-777777777772', 'Item', 1, 300, 'SER.PAV', 'CC0045');
insert into compra_parcelas (compra_id, numero, vencimento, valor) values ('77777777-7777-7777-7777-777777777771', 1, '2026-12-21', 1500.50), ('77777777-7777-7777-7777-777777777772', 1, '2026-12-21', 300);
insert into fin_avulsos (obra_id, descricao, favorecido, vencimento, valor) values ((select id from o), 'Guia de exemplo', 'Prefeitura', '2026-12-21', 90);
update colaborador_privado set banco_codigo = '237', agencia = '0001', conta = '555', conta_dv = '0' where colaborador_id in (select id from ids where chapa in ('EX-01','EX-02'));
-- folha de dezembro fechada (3 colaboradores; EX-03 sem dados bancários)
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select c.obra_id, c.id, d::date, case when extract(dow from d) = 0 then 'D' else 'T' end, case when extract(dow from d) = 0 then null else '07:00'::time end, case when extract(dow from d) = 0 then null else '16:00'::time end
  from ids c, generate_series('2026-12-13'::date, current_date, '1 day') d where not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date);
insert into ponto_periodos (obra_id, competencia, status) select id, '2026-12-01', 'aprovado' from o;
select pg_temp.como('d'); select folha_calcular((select id from o), '2026-12-01'); select folha_fechar((select id from o), '2026-12-01');
begin; select pg_temp.como('1'); select fin_programar((select jsonb_agg(jsonb_build_object('origem', origem, 'origem_id', origem_id)) from fin_titulos() where origem = 'folha'), '2027-01-05', '44444444-4444-4444-4444-444444444444', 'ted');
select pg_temp.confere((select situacao = 'programado' and programado_para = '2027-01-05' from fin_titulos() where origem = 'folha'), 'DP programa o pagamento dos salários'); rollback; select pg_temp.como('d');
select decimo_gerar((select id from o), 2026, 1, '2026-11-30'); select evento_transicao(id, 'aprovar') from folha_eventos where colaborador_id = (select id from ids where chapa = 'EX-01');

select pg_temp.como('3');
select fin_programar((select jsonb_agg(jsonb_build_object('origem', origem, 'origem_id', origem_id)) from fin_titulos() where tipo = 'pagar' and situacao = 'aberto' and origem in ('compra','avulso','folha','evento')),
  '2026-12-21', '44444444-4444-4444-4444-444444444444', 'Transferência');
select pg_temp.deve_falhar('select fin_remessa_gerar(''44444444-4444-4444-4444-444444444444'', ''2026-12-21'')', 'gerar arquivo com a conta da empresa sem código do banco e CNPJ');
update fin_contas set banco_codigo = '001', agencia = '1234', agencia_dv = '5', conta = '98765', conta_dv = 'X', convenio = '123456', titular_nome = 'Empresa de exemplo Ltda', titular_cnpj = '00.000.000/0001-91';
select pg_temp.como('c'); select pg_temp.deve_falhar('select fin_remessa_gerar(''44444444-4444-4444-4444-444444444444'', ''2026-12-21'')', 'controller gerar arquivo de pagamento');
select pg_temp.como('3');
create temp table r1 as select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21') j; grant select on r1 to authenticated;
select pg_temp.confere((select (j->>'sequencial')::int = 1 and jsonb_array_length(j->'linhas') = 2 and j#>>'{conta,cnpj}' = '00000000000191' from r1), 'financeiro: 1º arquivo da conta, com 2 pagamentos (fornecedor e 13º do colaborador)');
select pg_temp.confere((select x->>'doc' = '00000000000272' and x->>'banco' = '001' and (x->>'valor')::numeric = 1500.50 and x->>'servico' = '20' from r1, jsonb_array_elements(j->'linhas') x where x->>'origem' = 'compra'), 'linha do fornecedor: CNPJ só com dígitos, banco, valor da parcela, serviço 20');
select pg_temp.confere((select x->>'servico' = '30' and x->>'banco' = '237' and length(x->>'doc') = 11 from r1, jsonb_array_elements(j->'linhas') x where x->>'origem' = 'evento'), 'linha do 13º: serviço 30 (salários), banco e CPF do colaborador');
select pg_temp.confere((select count(*) = 4 and count(*) filter (where x->>'motivo' like 'Favorecido sem conta%') = 2 and count(*) filter (where x->>'motivo' like 'Guia ou boleto%') = 1 and count(*) filter (where x->>'motivo' like 'Folha:%') = 1
  from r1, jsonb_array_elements(j->'fora') x), 'ficam fora, com o motivo: os 2 fornecedores sem dados bancários, guia e a folha (salário individual não vai para o financeiro)');
select pg_temp.confere((select sequencial = 1 and qtd = 2 and total = (select sum((x->>'valor')::numeric) from r1, jsonb_array_elements(j->'linhas') x) from fin_remessas), 'geração registrada com quantidade e total');
select pg_temp.confere((select (fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21')->>'sequencial') is null and count(*) = 2 from fin_remessas rm, jsonb_array_elements(fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21')->'fora') x where x->>'motivo' = 'Já enviado no arquivo nº 1'), 'gerar de novo sem “reenviar”: o que já foi no arquivo nº 1 fica fora e nada é numerado');
select pg_temp.confere((select (fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21', true)->>'sequencial')::int = 2), 'com “reenviar”, gera de novo e avança o número sequencial do arquivo');
select pg_temp.confere((select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-22')->>'sequencial' is null) and (select count(*) = 2 from fin_remessas), 'data sem pagamento programado: nada é gerado nem numerado');
select pg_temp.deve_falhar('insert into fin_remessas (conta_id, data_pagamento, sequencial, qtd, total, itens) values (''44444444-4444-4444-4444-444444444444'', current_date, 99, 1, 1, ''[]'')', 'gravar remessa fora da função');
select pg_temp.como('d');
create temp table r2 as select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21', true) j; grant select on r2 to authenticated;
select pg_temp.confere((select count(*) = 2 and sum((x->>'valor')::numeric) = (select sum(liquido) from folha_itens fi join ids on ids.id = fi.colaborador_id where chapa in ('EX-01','EX-02'))
  from r2, jsonb_array_elements(j->'linhas') x where x->>'origem' = 'folha'), 'diretor: a folha entra com uma linha por colaborador, pelo líquido');
select pg_temp.confere((select count(*) = 1 from r2, jsonb_array_elements(j->'fora') x where x->>'descricao' like 'Colaborador C%'), 'colaborador sem conta cadastrada fica fora, identificado');
select pg_temp.confere((select bool_and(situacao = 'programado') from fin_titulos() where programado_para = '2026-12-21'), 'gerar o arquivo não dá baixa: os títulos continuam programados');

-- ------------------------------------------------------------ PIX
reset role; select set_config('request.jwt.claim.sub','',false);
select pg_temp.deve_falhar('update fornecedores set pix_tipo = ''email'' where id = ''66666666-6666-6666-6666-666666666666''', 'chave PIX de e-mail sem a chave');
update fornecedores set pix_tipo = 'email', pix_chave = ' pagamentos@exemplo.com.br ' where id = '66666666-6666-6666-6666-666666666666';
update colaborador_privado set pix_tipo = 'cpf_cnpj' where colaborador_id = (select id from ids where chapa = 'EX-01');
select pg_temp.como('3');
create temp table rp as select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21', true) j; grant select on rp to authenticated;
select pg_temp.confere((select x->>'pix_tipo' = 'email' and x->>'pix_chave' = 'pagamentos@exemplo.com.br' and x->>'banco' is null from rp, jsonb_array_elements(j->'linhas') x where x->>'nome' = 'Fornecedor sem banco'),
  'fornecedor só com chave PIX (sem agência e conta) passa a entrar no arquivo');
select pg_temp.confere((select x->>'pix_tipo' = 'cpf_cnpj' and x->>'banco' = '237' from rp, jsonb_array_elements(j->'linhas') x where x->>'origem' = 'evento'), 'colaborador com chave CPF vai por PIX, mantendo os dados da conta');
select pg_temp.confere((select x->>'pix_tipo' is null from rp, jsonb_array_elements(j->'linhas') x where x->>'nome' = 'Fornecedor com banco')
  and (select count(*) = 1 from rp, jsonb_array_elements(j->'fora') x where x->>'motivo' like 'Favorecido sem conta bancária nem chave PIX%'), 'quem não tem PIX continua por conta; quem não tem nenhum dos dois fica fora');
reset role; select set_config('request.jwt.claim.sub','',false);
update fornecedores set pix_tipo = null, pix_chave = null; update colaborador_privado set pix_tipo = null, pix_chave = null;
delete from fin_remessas where sequencial = (select max(sequencial) from fin_remessas);
select pg_temp.como('d');

-- ------------------------------------------------------------ retorno do banco
-- linhas do último arquivo do diretor (r2): fornecedor, 13º do EX-01 e os salários de EX-01 e EX-02
create temp table ch as select x->>'origem' origem, x->>'origem_id' origem_id, x->>'nome' nome, (x->>'valor')::numeric valor, fin_remessa_chave(x->>'origem', x->>'origem_id') chave from r2, jsonb_array_elements(j->'linhas') x;
grant select on ch to authenticated;
create function pg_temp.ret(p_filtro text, p_sit text, p_motivo text default 'Pagamento efetuado') returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('chave', chave, 'nome', nome, 'situacao', p_sit, 'data', current_date, 'valor', valor, 'motivo', p_motivo)) from ch where origem || ' ' || nome like p_filtro $$;
select pg_temp.como('c'); select pg_temp.deve_falhar('select fin_retorno_aplicar(''44444444-4444-4444-4444-444444444444'', ''r.ret'', pg_temp.ret(''compra%'', ''pago''))', 'controller ler retorno do banco');
select pg_temp.como('3');
select pg_temp.confere((select x->>'resultado' = 'rejeitado' and x->>'detalhe' = 'Conta ou dígito do favorecido inválido' from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'r1.ret', pg_temp.ret('compra%', 'rejeitado', 'Conta ou dígito do favorecido inválido'))) x)
  and (select situacao = 'programado' from fin_titulos() where origem = 'compra' and origem_id = (select origem_id from ch where origem = 'compra')), 'pagamento rejeitado pelo banco: título continua programado, com o motivo');
select pg_temp.confere((select x->>'resultado' = 'agendado' from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'r2.ret', pg_temp.ret('compra%', 'agendado', 'Inclusão efetuada com sucesso (agendado)'))) x)
  and (select situacao = 'programado' from fin_titulos() where origem = 'compra' and origem_id = (select origem_id from ch where origem = 'compra')), 'pagamento só agendado não dá baixa');
select pg_temp.confere((select bool_and(x->>'resultado' = 'baixado') and count(*) = 2 from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'r3.ret', pg_temp.ret('compra%', 'pago') || pg_temp.ret('evento%', 'pago'))) x),
  'pagos pelo banco: fornecedor e 13º baixados');
select pg_temp.confere((select situacao = 'pago' and valor_pago = 1500.50 and pago_em = current_date and forma = 'Arquivo bancário' from fin_titulos() where origem = 'compra' and origem_id = (select origem_id from ch where origem = 'compra'))
  and (select status = 'paga' from compras where numero = 'R-1') and (select status = 'pago' from folha_eventos where id::text = (select origem_id from ch where origem = 'evento')), 'baixa com valor, data e conta; compra e recibo passam a pagos');
select pg_temp.confere((select bool_and(x->>'resultado' = 'ja_pago') from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'r3.ret', pg_temp.ret('compra%', 'pago'))) x), 'ler o mesmo retorno de novo não paga duas vezes');
select pg_temp.confere((select x->>'resultado' = 'nao_encontrado' from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'x.ret', '[{"chave":"OUTROSISTEMA123","nome":"X","situacao":"pago","data":"2026-12-14","valor":10,"motivo":"Pagamento efetuado"}]')) x),
  'pagamento que não saiu deste sistema é apontado, sem baixa');
-- folha: o título tem 3 salários, só 2 estavam no arquivo (EX-03 sem conta) → não baixa sozinho
select pg_temp.confere((select bool_and(x->>'resultado' = 'folha_parcial') and count(*) = 1 from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'f1.ret', pg_temp.ret('folha Colaborador A', 'pago'))) x), 'salário pago isolado é reconhecido como parte da folha');
select pg_temp.confere((select situacao = 'programado' from fin_titulos() where origem = 'folha'), 'folha com só parte dos salários paga pelo arquivo não é baixada');
reset role; select set_config('request.jwt.claim.sub','',false);
update colaborador_privado set banco_codigo = '237', agencia = '0001', conta = '556', conta_dv = '1' where colaborador_id = (select id from ids where chapa = 'EX-03');
select pg_temp.como('d');
create temp table r3 as select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21', true) j;
truncate ch; insert into ch select x->>'origem', x->>'origem_id', x->>'nome', (x->>'valor')::numeric, fin_remessa_chave(x->>'origem', x->>'origem_id') from r3, jsonb_array_elements(j->'linhas') x;
select pg_temp.confere((select count(*) = 3 from ch where origem = 'folha') and (select count(*) = 3 from ch), 'novo arquivo traz só o que ainda está programado: os 3 salários');
select pg_temp.confere((select bool_and(x->>'resultado' = 'baixado') and count(*) = 3 from jsonb_array_elements(fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'f2.ret', pg_temp.ret('folha%', 'pago'))) x), 'todos os salários pagos e somando o título: o retorno baixa a folha');
select pg_temp.confere((select situacao = 'pago' and valor_pago = valor from fin_titulos() where origem = 'folha'), 'título da folha pago pelo total dos salários');
select pg_temp.confere((select count(*) = 7 from fin_retornos), 'cada leitura de retorno fica registrada');
\echo ACEITE REMESSA BANCÁRIA: TODOS OS TESTES PASSARAM
