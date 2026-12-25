-- Teste de aceite: a reposição do caixa da obra paga pelo financeiro entra no dinheiro entregue e no saldo em mãos (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','adm@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000b','apontador@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000e','adm','ADM Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000b','apontador','Apontador Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
update obras set caixa_fundo = 1000 where codigo = 'DEMO-001';
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 100000, current_date - 60);

-- fundo entregue pelo controller e despesa lançada pelo ADM, com comprovante
select pg_temp.como('c'); insert into caixa_reposicoes (obra_id, data, valor, responsavel, documento) values ((select id from o), current_date - 5, 1000, 'ADM Teste', 'PIX do fundo');
select pg_temp.como('e');
insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, anexo_path, responsavel) values ((select id from o), current_date - 3, 'C.INDIRETO', 'CC0019', 'caixa', 'Material de limpeza', 275.50, 'x/caixa/cupom.jpg', 'ADM Teste');
select pg_temp.confere((select entregue = 1000 and gasto = 275.50 and saldo = 724.50 and manual = 1000 and reposto = 0 and a_repor = 275.50 and aguardando = 0 from caixa_saldo((select id from o))),
  'antes da reposição: R$ 1.000 entregues, R$ 275,50 gastos, R$ 724,50 em mãos e R$ 275,50 a repor');

-- o financeiro gera o título de reposição: sai de "a repor" e fica aguardando pagamento; o saldo em mãos ainda não muda
select pg_temp.como('3');
insert into fin_avulsos (id, obra_id, categoria, descricao, favorecido, vencimento, valor) values ('abababab-0000-0000-0000-000000000001', (select id from o), 'reposicao_caixa', 'Reposição do caixa da obra DEMO-001', 'Caixa da obra', current_date, 275.50);
select pg_temp.confere((select saldo = 724.50 and a_repor = 0 and aguardando = 275.50 and reposto = 0 from caixa_saldo((select id from o))) and caixa_a_repor((select id from o)) = 0,
  'título gerado: nada a repor, R$ 275,50 aguardando pagamento e o saldo em mãos continua R$ 724,50 até o pagamento');

-- pagamento parcial e final: cada pagamento entra sozinho no dinheiro entregue
select fin_parcial('avulso', 'abababab-0000-0000-0000-000000000001', current_date, '44444444-4444-4444-4444-444444444444', 100, 'PIX');
select pg_temp.confere((select entregue = 1100 and reposto = 100 and saldo = 824.50 and aguardando = 175.50 from caixa_saldo((select id from o))), 'baixa parcial de R$ 100: saldo em mãos R$ 824,50 e R$ 175,50 ainda aguardando');
select fin_baixar('avulso', 'abababab-0000-0000-0000-000000000001', current_date, '44444444-4444-4444-4444-444444444444', 175.50, 0, 0, 0, 'PIX');
select pg_temp.confere((select entregue = 1275.50 and reposto = 275.50 and saldo = 1000 and aguardando = 0 and a_repor = 0 and ultima_reposicao = current_date from caixa_saldo((select id from o))),
  'reposição paga: R$ 1.275,50 entregues, saldo em mãos de volta ao fundo fixo de R$ 1.000, sem registrar a entrega de novo');
select pg_temp.confere((select count(*) = 2 and sum(valor) = 275.50 and bool_and(conta = 'Conta movimento' and forma = 'PIX' and por = 'Fin Teste') from caixa_reposicoes_pagas((select id from o))),
  'a obra vê os dois pagamentos da reposição (parcial e final), com forma, conta e quem pagou');

-- a obra enxerga; quem não tem a ver com o caixa não
select pg_temp.como('e');
select pg_temp.confere((select saldo = 1000 from caixa_saldo((select id from o))) and (select count(*) = 2 from caixa_reposicoes_pagas((select id from o))), 'ADM da obra vê o saldo e as reposições pagas');
select pg_temp.como('b');
select pg_temp.confere((select count(*) = 0 from caixa_saldo((select id from o))) and (select count(*) = 0 from caixa_reposicoes_pagas((select id from o))), 'apontador não vê o caixa da obra');

-- estorno do pagamento final desfaz a entrada; título cancelado deixa de contar
select pg_temp.como('3');
select fin_estornar('avulso', 'abababab-0000-0000-0000-000000000001', 'Pagamento lançado na conta errada');
select pg_temp.confere((select entregue = 1100 and reposto = 100 and saldo = 824.50 and aguardando = 175.50 from caixa_saldo((select id from o))), 'estorno do pagamento final: saldo em mãos volta a R$ 824,50');
select pg_temp.confere((select count(*) = 1 and sum(valor) = 100 from caixa_reposicoes_pagas((select id from o))), 'e a lista fica só com a baixa parcial');
\echo ACEITE CAIXA REPOSIÇÃO PAGA: TODOS OS TESTES PASSARAM
