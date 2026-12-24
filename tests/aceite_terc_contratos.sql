-- Teste de aceite: contrato e medição de subempreiteiros com aprovação, custo, conta a pagar e saldo (DEMO-001).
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
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fornecedores (id, razao, prazo_dias, cnpj) values ('55555555-5555-5555-5555-555555555555', 'Subempreiteiro de exemplo', 20, '11.222.333/0001-81');
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 100000, '2026-11-01');

select pg_temp.como('c');
insert into terc_contratos (id, obra_id, fornecedor_id, objeto, inicio, ret_iss_pct, ret_inss_pct, caucao_pct) values ('cccccccc-0000-0000-0000-000000000001', (select id from o), '55555555-5555-5555-5555-555555555555', 'Sinalização horizontal', '2026-12-01', 3, 11, 5);
insert into terc_itens (id, contrato_id, descricao, unidade, quantidade, preco, servico, cc) values ('cccccccc-0000-0000-0000-0000000000a1', 'cccccccc-0000-0000-0000-000000000001', 'Pintura de faixa', 'm²', 1000, 20, 'SER.PAV', 'CC0047');
insert into terc_medicoes (id, contrato_id, obra_id, competencia, documento) values ('cccccccc-0000-0000-0000-0000000000b1', 'cccccccc-0000-0000-0000-000000000001', (select id from o), '2026-12-01', 'BM 01');
insert into terc_medicao_itens (medicao_id, item_id, quantidade) values ('cccccccc-0000-0000-0000-0000000000b1', 'cccccccc-0000-0000-0000-0000000000a1', 400);
select pg_temp.deve_falhar('select terc_medicao_transicao(''cccccccc-0000-0000-0000-0000000000b1'', ''enviar'')', 'enviar medição de contrato ainda não aprovado');
select pg_temp.deve_falhar('select terc_contrato_acao(''cccccccc-0000-0000-0000-000000000001'', ''aprovar'')', 'controller aprovar contrato');
select pg_temp.como('d'); select terc_contrato_acao('cccccccc-0000-0000-0000-000000000001', 'aprovar');
select pg_temp.como('c');
select pg_temp.deve_falhar('update terc_itens set preco = 25', 'alterar preço de contrato aprovado');
select pg_temp.deve_falhar('select terc_medicao_transicao(''cccccccc-0000-0000-0000-0000000000b1'', ''enviar'')', 'enviar medição sem o documento do terceiro anexado');
update terc_medicoes set anexo_path = 'x/bm01.pdf' where id = 'cccccccc-0000-0000-0000-0000000000b1';
select pg_temp.confere(terc_medicao_transicao('cccccccc-0000-0000-0000-0000000000b1', 'enviar') = 'aguardando_engenheiro', 'medição enviada para o engenheiro');
select pg_temp.deve_falhar('update terc_medicao_itens set quantidade = 999', 'alterar medição já enviada');
select pg_temp.deve_falhar('select terc_medicao_transicao(''cccccccc-0000-0000-0000-0000000000b1'', ''aprovar'')', 'controller aprovar a medição');
select pg_temp.como('e'); select pg_temp.confere(terc_medicao_transicao('cccccccc-0000-0000-0000-0000000000b1', 'aprovar') = 'aguardando_diretor', '1º nível: engenheiro');
select pg_temp.deve_falhar('select terc_medicao_transicao(''cccccccc-0000-0000-0000-0000000000b1'', ''aprovar'')', 'engenheiro aprovar o 2º nível');
select pg_temp.confere((select count(*) = 0 from lancamentos_custo where origem = 'terceiro'), 'antes da aprovação do diretor não há custo');
select pg_temp.como('d'); select pg_temp.confere(terc_medicao_transicao('cccccccc-0000-0000-0000-0000000000b1', 'aprovar') = 'aprovada', '2º nível: diretor');
select pg_temp.confere((select bruto = 8000 and retencoes = 1520 and liquido = 6480 from terc_medicoes where id = 'cccccccc-0000-0000-0000-0000000000b1'), '400 m² × R$ 20 = R$ 8.000; retenções de 19% (ISS 3 + INSS 11 + caução 5) = R$ 1.520; líquido R$ 6.480');
select pg_temp.confere((select count(*) = 1 and bool_and(valor = 8000 and data = '2026-12-31' and servico = 'SER.PAV' and cc = 'CC0047') from lancamentos_custo where terc_medicao_id = 'cccccccc-0000-0000-0000-0000000000b1'), 'custo pelo bruto, no serviço e centro de custo do item, na competência');
select pg_temp.confere((select medido = 400 and saldo = 600 and contratado = 1000 from terc_saldos('cccccccc-0000-0000-0000-000000000001')), 'saldo do contrato: 1.000 − 400 = 600 m²');
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 1 and bool_and(valor = 6480 and favorecido = 'Subempreiteiro de exemplo' and vencimento = date '2026-12-31' + 20 and documento = 'BM 01') from fin_titulos() where origem = 'terc_med')
  and (select count(*) = 0 from fin_titulos() where origem = 'terceiro'), 'uma conta a pagar pelo líquido; o lançamento de custo não vira segundo título');
select fin_baixar('terc_med', 'cccccccc-0000-0000-0000-0000000000b1', current_date, '44444444-4444-4444-4444-444444444444', 6480, 0, 0, 0, 'PIX');
select pg_temp.confere((select debito = '2.1.01' and historico = 'Medição de terceiro · Subempreiteiro de exemplo' from ctb_lancamentos(current_date, current_date) where origem = 'pagamento'), 'pagamento quita Fornecedores');
-- saldo do contrato trava a medição seguinte
select pg_temp.como('c');
insert into terc_medicoes (id, contrato_id, obra_id, competencia, anexo_path) values ('cccccccc-0000-0000-0000-0000000000b2', 'cccccccc-0000-0000-0000-000000000001', (select id from o), '2026-12-01', 'x/bm02.pdf');
insert into terc_medicao_itens (medicao_id, item_id, quantidade) values ('cccccccc-0000-0000-0000-0000000000b2', 'cccccccc-0000-0000-0000-0000000000a1', 700);
select pg_temp.deve_falhar('select terc_medicao_transicao(''cccccccc-0000-0000-0000-0000000000b2'', ''enviar'')', 'medir 700 m² com saldo de 600');
update terc_medicao_itens set quantidade = 600 where medicao_id = 'cccccccc-0000-0000-0000-0000000000b2';
select terc_medicao_transicao('cccccccc-0000-0000-0000-0000000000b2', 'enviar');
select pg_temp.como('e'); select terc_medicao_transicao('cccccccc-0000-0000-0000-0000000000b2', 'devolver', 'Falta a memória de cálculo');
select pg_temp.confere((select status = 'devolvida' and motivo = 'Falta a memória de cálculo' from terc_medicoes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 'engenheiro devolve com motivo');
-- 0133 · número de contrato repetido na mesma obra
select pg_temp.como('c');
insert into terc_contratos (obra_id, fornecedor_id, objeto, inicio, numero) values ((select id from o), '55555555-5555-5555-5555-555555555555', 'Terraplenagem do lote 2', current_date, 'TR-77/2026');
select pg_temp.deve_falhar('insert into terc_contratos (obra_id, fornecedor_id, objeto, inicio, numero) values ((select id from o), ''55555555-5555-5555-5555-555555555555'', ''Terraplenagem do lote 2'', current_date, '' tr-77/2026 '')', 'segundo contrato em aberto com o mesmo número na obra');
insert into terc_contratos (obra_id, fornecedor_id, objeto, inicio, numero) values ((select id from o), '55555555-5555-5555-5555-555555555555', 'Terraplenagem do lote 3', current_date, 'TR-78/2026');
select pg_temp.confere((select count(*) = 2 from terc_contratos where numero in ('TR-77/2026', 'TR-78/2026')), 'número diferente é aceito; contrato sem número continua aceito');
\echo ACEITE CONTRATOS E MEDIÇÕES DE TERCEIROS: TODOS OS TESTES PASSARAM
