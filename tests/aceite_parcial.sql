-- Teste de aceite: baixa parcial de títulos a pagar e a receber (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 100000, '2026-11-01');
insert into fornecedores (id, razao) values ('55555555-5555-5555-5555-555555555555', 'Fornecedor de exemplo');
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777771', (select id from o), '55555555-5555-5555-5555-555555555555', 'P-1', '2026-12-01', 'aprovada', 'x');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777771', 'Item', 1, 1000, 'SER.PAV', 'CC0045');
insert into compra_parcelas (id, compra_id, numero, vencimento, valor) values ('88888888-8888-8888-8888-888888888888', '77777777-7777-7777-7777-777777777771', 1, '2026-12-21', 1000);
create temp table k (id text); insert into k values ('88888888-8888-8888-8888-888888888888'); grant select on k to authenticated;

select pg_temp.como('c'); select pg_temp.deve_falhar('select fin_parcial(''compra'', (select id from k), ''2026-12-10'', ''44444444-4444-4444-4444-444444444444'', 300)', 'controller registrar baixa parcial');
select pg_temp.como('3');
select pg_temp.deve_falhar('select fin_parcial(''compra'', (select id from k), ''2026-12-10'', ''44444444-4444-4444-4444-444444444444'', 1000)', 'parcial igual ao saldo (use a baixa normal)');
select pg_temp.deve_falhar('select fin_parcial(''compra'', (select id from k), current_date + 1, ''44444444-4444-4444-4444-444444444444'', 300)', 'parcial com data futura');
select pg_temp.confere(fin_parcial('compra', (select id from k), '2026-12-10', '44444444-4444-4444-4444-444444444444', 300, 'PIX') = 700, '1ª parcial de R$ 300: saldo de R$ 700');
select pg_temp.confere((select valor = 700 and situacao = 'aberto' and pago_em is null from fin_titulos() where origem = 'compra' and origem_id = (select id from k)), 'título continua aberto, pelo saldo');
select pg_temp.confere((select valor = 300 and valor_pago = 300 and situacao = 'pago' and pago_em = '2026-12-10' and conta_id = '44444444-4444-4444-4444-444444444444' and descricao like '% · parcial 1'
  from fin_titulos() where origem = 'compra' and origem_id = (select id from k) || '#1'), 'a parcial aparece como linha paga, com data, conta e valor');
select pg_temp.confere((select status = 'aprovada' from compras where numero = 'P-1'), 'a compra não vira "paga" com pagamento parcial');
select pg_temp.confere(fin_parcial('compra', (select id from k), '2026-12-12', '44444444-4444-4444-4444-444444444444', 200) = 500, '2ª parcial de R$ 200: saldo de R$ 500');
select pg_temp.deve_falhar('select fin_parcial(''compra'', (select id from k), ''2026-12-12'', ''44444444-4444-4444-4444-444444444444'', 600)', 'parcial maior que o saldo');
select fin_programar(jsonb_build_array(jsonb_build_object('origem', 'compra', 'origem_id', (select id from k))), '2026-12-21', '44444444-4444-4444-4444-444444444444', 'PIX');
select pg_temp.confere((select valor = 500 and situacao = 'programado' from fin_titulos() where origem = 'compra' and origem_id = (select id from k)), 'programação e fluxo de caixa passam a usar o saldo de R$ 500');
select pg_temp.confere((select sum(valor) = 500 from ctb_lancamentos('2026-12-01', '2026-12-31') where origem = 'pagamento' and origem_id = 'compra:' || (select id from k))
  and (select count(*) = 2 and min(data) = '2026-12-10' from ctb_lancamentos('2026-12-01', '2026-12-31') where origem = 'pagamento' and origem_id = 'compra:' || (select id from k)), 'contabilidade: dois pagamentos, cada um na sua data');
select fin_estornar('compra', (select id from k) || '#2', 'Lançado em duplicidade');
select pg_temp.confere((select valor = 700 from fin_titulos() where origem = 'compra' and origem_id = (select id from k)) and (select count(*) = 1 from fin_parciais), 'estorno de uma parcial devolve o valor ao saldo');
select pg_temp.deve_falhar('select fin_estornar(''compra'', (select id from k) || ''#9'', ''x'')', 'estornar parcial que não existe');
select fin_baixar('compra', (select id from k), current_date, '44444444-4444-4444-4444-444444444444', 700, 0, 0, 0, 'PIX');
select pg_temp.confere((select valor = 700 and valor_pago = 700 and situacao = 'pago' from fin_titulos() where origem = 'compra' and origem_id = (select id from k))
  and (select sum(valor_pago) = 1000 from fin_titulos() where origem = 'compra' and origem_id like (select id from k) || '%'), 'baixa normal quita o saldo: R$ 300 + R$ 700 = R$ 1.000');
select pg_temp.confere((select status = 'paga' from compras where numero = 'P-1'), 'compra passa a paga só na quitação');
select pg_temp.deve_falhar('select fin_parcial(''compra'', (select id from k), current_date, ''44444444-4444-4444-4444-444444444444'', 10)', 'parcial em título já quitado');
-- a receber: medição aprovada da obra de demonstração
create temp table m as select origem_id, valor from fin_titulos() where origem = 'medicao' and situacao = 'aberto' limit 1; grant select on m to authenticated;
select pg_temp.confere((select count(*) = 1 from m), 'há uma medição com NF em aberto para receber');
select fin_parcial('medicao', (select origem_id from m), '2026-12-05', '44444444-4444-4444-4444-444444444444', 10000, 'TED');
select pg_temp.confere((select valor = (select valor - 10000 from m) and situacao = 'aberto' from fin_titulos() where origem = 'medicao' and origem_id = (select origem_id from m))
  and (select tipo = 'receber' and valor_pago = 10000 from fin_titulos() where origem = 'medicao' and origem_id = (select origem_id from m) || '#1'), 'recebimento parcial do cliente: saldo a receber reduzido');
select pg_temp.confere((select count(*) = 1 and sum(valor) = 10000 from ctb_lancamentos('2026-12-05', '2026-12-05') where evento = 'Recebimento'), 'recebimento parcial contabilizado contra clientes');
reset role; select set_config('request.jwt.claim.sub','',false);
select pg_temp.confere((select count(*) >= 3 from auditoria where tabela = 'fin_parciais') and (select count(*) = 1 from auditoria where tabela = 'fin_parciais' and motivo like 'Estorno: Lançado em duplicidade'), 'parciais e estorno ficam na auditoria');
\echo ACEITE BAIXA PARCIAL: TODOS OS TESTES PASSARAM
