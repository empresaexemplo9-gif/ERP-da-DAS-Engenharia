-- Teste de aceite do contábil sobre a obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from ctb_lancamentos('2026-01-01', '2026-12-31')) and (select count(*) = 0 from ctb_contas), 'controller não vê lançamentos nem plano de contas');

select pg_temp.como('3');
-- novembro da demonstração: compra de material R$ 27.200, folha R$ 18.500, aluguel interno R$ 19.200 (só gerencial)
select pg_temp.confere((select sum(valor) = 27200 and min(debito) = '4.1.05' and min(credito) = '2.1.01' from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Compra aprovada'), 'compra aprovada: débito no custo de materiais, crédito em fornecedores, na data do documento');
select pg_temp.confere((select sum(valor) = 18500 and min(credito) = '2.1.02' from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Folha e encargos'), 'folha: débito no custo de pessoal, crédito em salários e encargos a pagar');
select pg_temp.confere((select count(*) = 0 from ctb_lancamentos('2026-11-01', '2026-11-30') where historico like '%aluguel interno%'), 'aluguel interno de equipamento próprio não gera lançamento contábil');

-- NF da medição em 10/12 (R$ 60.000) com retenções; pagamento e recebimento em 14/12
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 0, '2026-12-01');
insert into medicao_nf (medicao_id, iss_ret, inss_ret, glosa) select id, 3000, 6600, 400 from medicoes;
select fin_baixar('medicao', (select origem_id from fin_titulos() where origem = 'medicao'), '2026-12-14', '44444444-4444-4444-4444-444444444444', 50000);
select fin_baixar('compra', (select origem_id from fin_titulos() where origem = 'compra'), '2026-12-14', '44444444-4444-4444-4444-444444444444', 27250, 50, 0, 0, 'PIX');
insert into fin_movimentos (conta_id, data, valor, tipo, descricao) values ('44444444-4444-4444-4444-444444444444', '2026-12-14', -15.90, 'tarifa', 'Tarifa');
select pg_temp.confere((select valor = 60000 and debito = '1.1.03' and credito = '3.1.01' and data = '2026-12-10' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'NF de serviço emitida'), 'NF emitida: clientes a receita, na data da NF');
select pg_temp.confere((select valor = 9600 and debito = '1.1.04' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Retenções na NF')
  and (select valor = 400 and debito = '3.2.02' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Glosa'), 'retenções vão para impostos a recuperar e a glosa para dedução da receita');
select pg_temp.confere((select valor = 27200 and debito = '2.1.01' and credito = '1.1.02' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Pagamento')
  and (select valor = 50 and debito = '5.1.01' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Juros e multa'), 'pagamento quita fornecedores pelo principal; juros vão para despesa');
select pg_temp.confere((select saldo_final = 0 from ctb_balancete('2026-12-01', '2026-12-31') where conta = '2.1.01') and (select saldo_final = 0 from ctb_balancete('2026-12-01', '2026-12-31') where conta = '1.1.03'),
  'fornecedores e clientes zeram depois do pagamento e do recebimento');
select pg_temp.confere((select saldo_final = 50000 - 27250 - 15.90 from ctb_balancete('2026-12-01', '2026-12-31') where conta = '1.1.02'), 'saldo contábil do banco = recebido − pago − tarifa');
select pg_temp.confere((select sum(debitos) = sum(creditos) and sum(saldo_final) = 0 from ctb_balancete('2026-11-01', '2026-12-31')), 'balancete fecha: total de débitos = total de créditos');
select pg_temp.confere((select saldo_anterior = -27200 from ctb_balancete('2026-12-01', '2026-12-31') where conta = '2.1.01'), 'saldo anterior de dezembro traz o que ficou em aberto em novembro');

-- conciliação gerencial × contábil de novembro: 67.000 gerencial; diferença = adm. central (2.100) + aluguel interno (19.200)
select pg_temp.confere((select (c->>'gerencial')::numeric = 67000 and (c->>'contabil')::numeric = 45700 and (c->>'adm_central')::numeric = 2100 and (c->>'aluguel_interno')::numeric = 19200
  and (c->>'gerencial')::numeric - (c->>'adm_central')::numeric - (c->>'aluguel_interno')::numeric - (c->>'pendentes')::numeric = (c->>'contabil')::numeric
  from (select ctb_conciliacao((select id from obras), '2026-11-01') c) x), 'conciliação explica toda a diferença entre o RD e o contábil (taxa de adm. central e aluguel interno)');

-- de-para e conta do banco configuráveis
insert into ctb_contas (codigo, nome, tipo) values ('1.1.02.01', 'Banco de exemplo c/c', 'ativo'), ('4.1.05.01', 'Brita e agregados', 'custo');
update fin_contas set conta_contabil = '1.1.02.01'; update ctb_de_para set conta = '4.1.05.01' where cc = 'CC0045';
select pg_temp.confere((select credito = '1.1.02.01' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Pagamento')
  and (select debito = '4.1.05.01' from ctb_lancamentos('2026-11-01', '2026-11-30') where evento = 'Compra aprovada'), 'mudar o de-para e a conta do banco muda os lançamentos gerados');
update ctb_config set validado = true;
select pg_temp.confere((select validado and validado_por = 'Fin Teste' from ctb_config), 'validação do plano registra quem validou');
reset role;
-- por empresa do grupo (CNPJ)
set role postgres; reset role;
select pg_temp.como('d');
select pg_temp.confere((select coalesce(sum(valor), 0) from ctb_lancamentos_cnpj('2026-11-01', '2026-11-30')) = (select coalesce(sum(valor), 0) from ctb_lancamentos('2026-11-01', '2026-11-30')), 'sem empresas cadastradas, a empresa principal reúne todos os lançamentos');
insert into empresas_cnpj (id, razao, cnpj, tipo) values ('e1e1e1e1-0000-0000-0000-000000000001', 'Consórcio de exemplo', '00.000.000/0001-00', 'consorcio');
update obras set empresa_cnpj_id = 'e1e1e1e1-0000-0000-0000-000000000001' where codigo = 'DEMO-001';
select pg_temp.confere((select coalesce(sum(valor), 0) from ctb_lancamentos_cnpj('2026-11-01', '2026-11-30', 'e1e1e1e1-0000-0000-0000-000000000001')) = (select coalesce(sum(valor), 0) from ctb_lancamentos('2026-11-01', '2026-11-30', (select id from obras where codigo = 'DEMO-001')))
  and (select count(*) = 0 from ctb_lancamentos_cnpj('2026-11-01', '2026-11-30') l where l.obra_id = (select id from obras where codigo = 'DEMO-001')), 'a obra passa para o CNPJ que a fatura e sai da empresa principal');
select pg_temp.confere((select coalesce(sum(debitos), 0) = coalesce(sum(creditos), 0) and count(*) > 0 from ctb_balancete_cnpj('2026-11-01', '2026-11-30', 'e1e1e1e1-0000-0000-0000-000000000001')), 'balancete por CNPJ fecha débitos e créditos');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from ctb_balancete_cnpj('2026-11-01', '2026-11-30', 'e1e1e1e1-0000-0000-0000-000000000001')) and (select count(*) = 0 from ctb_lancamentos_cnpj('2026-11-01', '2026-11-30', 'e1e1e1e1-0000-0000-0000-000000000001')), 'controller não vê a contabilidade por CNPJ');
-- histórico do imposto sobre o faturamento: alíquota com no máximo 4 casas e vírgula, mesmo quando vem de divisão (migração 0135)
select pg_temp.como('d');
insert into regras (chave, obra_id, valor) values ('imposto_pct_obra', (select id from obras where codigo = 'DEMO-001'), '11.7300000000000000000000');
select pg_temp.confere((select count(*) = 1 and bool_and(historico like '% · 11,73\% sobre o faturamento' and valor = 7038) from ctb_lancamentos('2026-01-01', '2026-12-31') where evento = 'Impostos sobre o faturamento'),
  'histórico do imposto sobre o faturamento mostra a alíquota sem zeros à direita (11,73%), e o valor continua 11,73% de R$ 60.000');
reset role;
select 'ACEITE CONTÁBIL: TODOS OS TESTES PASSARAM' as resultado;
