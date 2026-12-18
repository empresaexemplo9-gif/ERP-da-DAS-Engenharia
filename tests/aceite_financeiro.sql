-- Teste de aceite do financeiro sobre a obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));

-- controller lança uma compra em 2 parcelas e envia: aparece no financeiro como pendente de aprovação
select pg_temp.como('c');
select compra_gravar(null, (select id from obras), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'F-1', 'serie', '', 'data_emissao', '2026-12-10', 'obs', 'teste'),
  '[{"descricao":"Brita","quantidade":10,"unidade":"t","valor_unit":100,"servico":"SER.PAV","cc":"CC0044"}]', '[{"vencimento":"2026-12-20","valor":400},{"vencimento":"2027-01-20","valor":600}]');
update compras set anexo_path = 'x/y/nf.pdf' where numero = 'F-1';
select compra_transicao((select id from compras where numero = 'F-1'), 'enviar');
select pg_temp.confere((select count(*) = 0 from fin_titulos()), 'controller não enxerga os títulos do financeiro');
select pg_temp.como('3');
create temp table p1 as select origem_id from fin_titulos() where documento like 'NF-e F-1 · parcela 1'; grant select on p1 to authenticated;
select pg_temp.confere((select count(*) = 2 and bool_and(situacao = 'pendente_aprovacao') from fin_titulos() where documento like 'NF-e F-1%'), 'compra enviada aparece como pendente de aprovação, parcela a parcela');
insert into fin_contas (id, nome, banco, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 'Banco de exemplo', 10000, '2026-12-01');
select pg_temp.deve_falhar('select fin_baixar(''compra'', (select origem_id from p1), ''2026-12-14'', ''44444444-4444-4444-4444-444444444444'', 400)', 'pagar compra ainda não aprovada');
select pg_temp.deve_falhar('select fin_programar(jsonb_build_array(jsonb_build_object(''origem'', ''compra'', ''origem_id'', (select origem_id from p1))), ''2026-12-18'', ''44444444-4444-4444-4444-444444444444'', ''PIX'')', 'programar compra ainda não aprovada');
select pg_temp.como('e'); select compra_transicao((select id from compras where numero = 'F-1'), 'aprovar');
select pg_temp.como('d'); select compra_transicao((select id from compras where numero = 'F-1'), 'aprovar');

-- programação e baixa
select pg_temp.como('c'); select pg_temp.deve_falhar('select fin_programar(''[]'', ''2026-12-18'', ''44444444-4444-4444-4444-444444444444'', ''PIX'')', 'controller programar pagamento');
select pg_temp.como('3');
select fin_programar(jsonb_build_array(jsonb_build_object('origem', 'compra', 'origem_id', (select origem_id from p1))), '2026-12-14', '44444444-4444-4444-4444-444444444444', 'PIX');
select pg_temp.confere((select situacao = 'programado' and programado_para = '2026-12-14' from fin_titulos() where origem_id = (select origem_id from p1))
  and (select status = 'programada' from compras where numero = 'F-1'), 'parcela programada; a compra passa a “programada”');
select pg_temp.deve_falhar('select fin_baixar(''compra'', (select origem_id from p1), current_date + 1, ''44444444-4444-4444-4444-444444444444'', 400)', 'baixa com data futura');
select fin_baixar('compra', (select origem_id from p1), '2026-12-14', '44444444-4444-4444-4444-444444444444', 405, 5, 0, 0, 'PIX');
select pg_temp.confere((select situacao = 'pago' and valor_pago = 405 and juros = 5 from fin_titulos() where origem_id = (select origem_id from p1))
  and (select status = 'programada' from compras where numero = 'F-1'), 'primeira parcela paga com juros; a compra só vira “paga” com todas as parcelas');
select pg_temp.deve_falhar('select fin_baixar(''compra'', (select origem_id from p1), ''2026-12-14'', ''44444444-4444-4444-4444-444444444444'', 400)', 'pagar duas vezes o mesmo título');
select fin_baixar('compra', (select origem_id from fin_titulos() where documento = 'NF-e F-1 · parcela 2'), '2026-12-14', '44444444-4444-4444-4444-444444444444', 600);
select pg_temp.confere((select status = 'paga' from compras where numero = 'F-1'), 'com a última parcela a compra vira “paga”');
select pg_temp.deve_falhar('select fin_estornar(''compra'', (select origem_id from p1), '''')', 'estornar sem motivo');
select fin_estornar('compra', (select origem_id from p1), 'Pagamento devolvido pelo banco');
select pg_temp.confere((select situacao = 'programado' from fin_titulos() where origem_id = (select origem_id from p1)) and (select status = 'programada' from compras where numero = 'F-1')
  and (select pago_em is null from compra_parcelas where id = (select origem_id from p1)::uuid), 'estorno devolve a parcela e a compra para “programada”');
select pg_temp.como('d');
select pg_temp.confere((select motivo like 'Estorno: Pagamento devolvido%' from auditoria where tabela = 'fin_estado' order by id desc limit 1), 'estorno fica na auditoria com o motivo');

-- a receber: medição aprovada da demonstração (R$ 60.000), com retenções
select pg_temp.como('3');
select pg_temp.confere((select situacao = 'aberto' and valor = 60000 and vencimento = '2027-01-09' from fin_titulos() where origem = 'medicao'), 'NF da medição vira título a receber, com vencimento pelo prazo da obra');
insert into medicao_nf (medicao_id, iss_ret, inss_ret, glosa) select id, 3000, 6600, 400 from medicoes;
select pg_temp.confere((select valor = 50000 from fin_titulos() where origem = 'medicao'), 'título a receber pelo líquido das retenções e glosas');
select fin_baixar('medicao', (select origem_id from fin_titulos() where origem = 'medicao'), '2026-12-14', '44444444-4444-4444-4444-444444444444', 50000);
select pg_temp.confere((select situacao = 'pago' from fin_titulos() where origem = 'medicao'), 'recebimento baixado');

-- avulso (guia) e caixa da obra
insert into fin_avulsos (obra_id, categoria, descricao, favorecido, vencimento, valor) select id, 'guia', 'GPS 11/2026', 'Receita Federal', '2026-12-20', 1234.56 from obras;
select pg_temp.confere((select count(*) = 1 from fin_titulos() where origem = 'avulso' and situacao = 'aberto'), 'guia lançada pelo financeiro entra em contas a pagar');
select pg_temp.como('c'); insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, anexo_path, valor) select id, '2026-12-05', 'C.INDIRETO', 'CC0022', 'caixa', 'Cópias e cartório', 'x/caixa/recibo.jpg', 180 from obras;
select pg_temp.como('3'); select pg_temp.confere(caixa_a_repor((select id from obras)) = 180, 'despesa do caixa da obra aparece como valor a repor');
insert into fin_avulsos (obra_id, categoria, descricao, vencimento, valor) select id, 'reposicao_caixa', 'Reposição do caixa da obra', '2026-12-15', 180 from obras;
select pg_temp.confere(caixa_a_repor((select id from obras)) = 0, 'reposição gerada zera o valor a repor');
-- por empresa do grupo (CNPJ)
select pg_temp.como('d');
select pg_temp.confere((select count(*) from fin_titulos_cnpj()) = (select count(*) from fin_titulos()) and (select count(*) > 0 from fin_titulos()), 'sem empresas cadastradas, a empresa principal reúne todos os títulos');
insert into empresas_cnpj (id, razao, cnpj, tipo) values ('e1e1e1e1-0000-0000-0000-000000000001', 'Consórcio de exemplo', '00.000.000/0001-00', 'consorcio');
update obras set empresa_cnpj_id = 'e1e1e1e1-0000-0000-0000-000000000001';
select pg_temp.confere((select count(*) from fin_titulos_cnpj('e1e1e1e1-0000-0000-0000-000000000001')) = (select count(*) from fin_titulos() where obra_id is not null)
  and (select count(*) from fin_titulos_cnpj()) = (select count(*) from fin_titulos() where obra_id is null)
  and (select coalesce(sum(valor), 0) from fin_titulos_cnpj('e1e1e1e1-0000-0000-0000-000000000001')) + (select coalesce(sum(valor), 0) from fin_titulos_cnpj()) = (select coalesce(sum(valor), 0) from fin_titulos()),
  'os títulos das obras passam para o CNPJ que as fatura; os sem obra ficam na empresa principal; a soma fecha com o consolidado');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from fin_titulos_cnpj('e1e1e1e1-0000-0000-0000-000000000001')), 'controller não enxerga os títulos por CNPJ');
reset role;
select pg_temp.confere(not has_function_privilege('anon', 'fin_titulos_cnpj(uuid)', 'execute'), 'função por CNPJ fechada a quem não entrou');
select 'ACEITE FINANCEIRO: TODOS OS TESTES PASSARAM' as resultado;
