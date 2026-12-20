-- Teste de aceite: correções da 4ª revisão (financeiro, contábil e impostos), sobre a obra fictícia DEMO-001. Nada fica gravado (rollback no fim).
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste') on conflict do nothing;
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.root() returns void language sql as $$ select set_config('role','postgres',false), set_config('request.jwt.claim.sub','',false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select pg_temp.root();
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fin_contas (id, nome, banco, saldo_inicial, data_saldo, banco_codigo, agencia, conta, conta_dv, titular_nome, titular_cnpj)
  values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 'Banco de exemplo', 100000, '2026-12-01', '001', '1234', '98765', 'X', 'Empresa de exemplo Ltda', '00.000.000/0001-91');
insert into fornecedores (id, razao, cnpj, banco_codigo, agencia, conta, conta_dv) values ('55555555-5555-5555-5555-555555555555', 'Fornecedor com banco', '00.000.000/0002-72', '001', '4321', '11122', '3');
-- compras já aprovadas: A e B (baixas), C e D (arquivo ao banco), E (emitida em novembro com custo em dezembro); P ainda aguardando aprovação
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs, competencia)
  select ('77777777-7777-7777-7777-77777777777' || n)::uuid, (select id from o), '55555555-5555-5555-5555-555555555555', 'R4-' || k, e::date, st, 'x', c::date
  from (values (1, 'A', '2026-12-01', 'aprovada', null), (2, 'B', '2026-12-01', 'aprovada', null), (3, 'C', '2026-12-01', 'aprovada', null), (4, 'D', '2026-12-01', 'aprovada', null),
               (5, 'E', '2026-11-20', 'aprovada', '2026-12-01'), (6, 'P', '2026-12-01', 'aguardando_engenheiro', null)) v(n, k, e, st, c);
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc)
  select id, 'Item', 1, case numero when 'R4-E' then 500 when 'R4-P' then 800 else 1000 end, 'SER.PAV', 'CC0045' from compras where numero like 'R4-%';
insert into compra_parcelas (compra_id, numero, vencimento, valor) select id, 1, '2026-12-21', case numero when 'R4-E' then 500 when 'R4-P' then 800 else 1000 end from compras where numero like 'R4-%';
create temp table p as select c.numero, pa.id::text id, c.id compra from compra_parcelas pa join compras c on c.id = pa.compra_id where c.numero like 'R4-%'; grant select on p to authenticated;

-- ------------------------------------------------------------ 4. o valor da baixa fecha com o título
select pg_temp.como('3');
select pg_temp.deve_falhar('select fin_baixar(''compra'', (select id from p where numero = ''R4-A''), ''2026-12-14'', ''44444444-4444-4444-4444-444444444444'', 900)', 'baixar título de 1.000 por 900 sem desconto');
select pg_temp.deve_falhar('select fin_baixar(''compra'', (select id from p where numero = ''R4-A''), ''2026-12-14'', ''44444444-4444-4444-4444-444444444444'', 1000, 10, 0, 0)', 'informar juros sem somar ao valor pago');
select pg_temp.deve_falhar('select fin_baixar(''compra'', (select id from p where numero = ''R4-A''), ''2026-12-14'', ''44444444-4444-4444-4444-444444444444'', 1000, -5, 0, -5)', 'juros negativos');
select fin_baixar('compra', (select id from p where numero = 'R4-A'), '2026-12-14', '44444444-4444-4444-4444-444444444444', 1005.01, 10, 0, 5, 'PIX');
select pg_temp.confere((select situacao = 'pago' and valor_pago = 1005.01 from fin_titulos() where origem = 'compra' and origem_id = (select id from p where numero = 'R4-A')), 'baixa aceita com 1 centavo de diferença: 1.000 + 10 de juros − 5 de desconto');
-- ------------------------------------------------------------ 12. estorno de compra paga sem programação
select pg_temp.confere((select status = 'paga' from compras where numero = 'R4-A'), 'compra paga direto, sem programar');
select fin_estornar('compra', (select id from p where numero = 'R4-A'), 'Pagamento devolvido');
select pg_temp.confere((select status = 'aprovada' from compras where numero = 'R4-A') and (select situacao = 'aberto' from fin_titulos() where origem = 'compra' and origem_id = (select id from p where numero = 'R4-A')),
  'estorno de compra que nunca foi programada: volta para “aprovada”, e o título para em aberto');
-- ------------------------------------------------------------ 1. parcial só é estornada depois da quitação
select fin_parcial('compra', (select id from p where numero = 'R4-B'), '2026-12-10', '44444444-4444-4444-4444-444444444444', 300, 'PIX');
select fin_baixar('compra', (select id from p where numero = 'R4-B'), '2026-12-14', '44444444-4444-4444-4444-444444444444', 700, 0, 0, 0, 'PIX');
select pg_temp.deve_falhar('select fin_estornar(''compra'', (select id from p where numero = ''R4-B'') || ''#1'', ''Engano'')', 'estornar a parcial com o título já quitado');
select fin_estornar('compra', (select id from p where numero = 'R4-B'), 'Engano');
select fin_estornar('compra', (select id from p where numero = 'R4-B') || '#1', 'Engano');
select pg_temp.confere((select situacao = 'aberto' and valor = 1000 from fin_titulos() where origem = 'compra' and origem_id = (select id from p where numero = 'R4-B')), 'estornada a quitação, a parcial pode ser estornada e o título volta inteiro');

-- ------------------------------------------------------------ 2 e 3. arquivo ao banco
select fin_programar(jsonb_build_array(jsonb_build_object('origem', 'compra', 'origem_id', (select id from p where numero = 'R4-C'))), '2026-12-21', '44444444-4444-4444-4444-444444444444', 'PIX');
select fin_programar(jsonb_build_array(jsonb_build_object('origem', 'compra', 'origem_id', (select id from p where numero = 'R4-D'))), '2026-12-21', '44444444-4444-4444-4444-444444444444', 'Boleto');
create temp table r1 as select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21') j; grant select on r1 to authenticated;
select pg_temp.confere((select (j->>'sequencial')::int = 1 and jsonb_array_length(j->'linhas') = 1 and j#>>'{linhas,0,origem_id}' = (select id from p where numero = 'R4-C') from r1)
  and (select count(*) = 1 from r1, jsonb_array_elements(j->'fora') x where x->>'motivo' like 'Programado como “Boleto”%' and (x->>'valor')::numeric = 1000), 'título programado como boleto não entra no arquivo e aparece com o motivo');
create temp table r2 as select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21') j; grant select on r2 to authenticated;
select pg_temp.confere((select j->>'sequencial' is null and jsonb_array_length(j->'linhas') = 0 from r2) and (select count(*) = 1 from fin_remessas)
  and (select count(*) = 1 from r2, jsonb_array_elements(j->'fora') x where x->>'motivo' = 'Já enviado no arquivo nº 1' and (x->>'reenviar')::boolean), 'gerar de novo: o que já foi no arquivo nº 1 fica fora, e nenhum arquivo é numerado');
select pg_temp.confere((select (fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21', true)->>'sequencial')::int = 2), 'com “reenviar”, o título entra de novo (arquivo nº 2)');
select fin_retorno_aplicar('44444444-4444-4444-4444-444444444444', 'r.ret', jsonb_build_array(jsonb_build_object('chave', fin_remessa_chave('compra', (select id from p where numero = 'R4-C')), 'nome', 'Fornecedor com banco',
  'situacao', 'rejeitado', 'data', current_date, 'valor', 1000, 'motivo', 'Conta ou dígito do favorecido inválido')));
select pg_temp.confere((select (j->>'sequencial')::int = 3 and jsonb_array_length(j->'linhas') = 1 from (select fin_remessa_gerar('44444444-4444-4444-4444-444444444444', '2026-12-21') j) x), 'rejeitado pelo banco: volta a entrar no arquivo seguinte sem precisar de “reenviar”');
select pg_temp.confere(not has_function_privilege('anon', 'fin_remessa_gerar(uuid, date, boolean)', 'execute') and (select count(*) = 1 from pg_proc where proname = 'fin_remessa_gerar'), 'uma só função de remessa, fechada para anônimo');

-- ------------------------------------------------------------ 5. movimento bancário pode ser corrigido
insert into fin_movimentos (id, conta_id, data, valor, tipo, descricao) values ('99999999-9999-9999-9999-999999999991', '44444444-4444-4444-4444-444444444444', '2026-12-10', -30, 'tarifa', 'Tarifa');
update fin_movimentos set valor = -35, descricao = 'Tarifa de TED' where id = '99999999-9999-9999-9999-999999999991';
select pg_temp.confere((select valor = -35 and descricao = 'Tarifa de TED' from fin_movimentos where id = '99999999-9999-9999-9999-999999999991'), 'financeiro corrige um movimento que não é de obra');

-- ------------------------------------------------------------ 9. avulso pago não é alterado nem cancelado
insert into fin_avulsos (id, descricao, favorecido, vencimento, valor) values ('99999999-9999-9999-9999-999999999992', 'Guia sem obra', 'Receita Federal', '2026-12-21', 200);
select fin_baixar('avulso', '99999999-9999-9999-9999-999999999992', '2026-12-14', '44444444-4444-4444-4444-444444444444', 200, 0, 0, 0, 'PIX');
select pg_temp.deve_falhar('update fin_avulsos set valor = 20 where id = ''99999999-9999-9999-9999-999999999992''', 'alterar o valor de guia já paga');
select pg_temp.deve_falhar('update fin_avulsos set cancelado = true, cancelado_motivo = ''x'' where id = ''99999999-9999-9999-9999-999999999992''', 'cancelar guia já paga');
select fin_estornar('avulso', '99999999-9999-9999-9999-999999999992', 'Teste');
update fin_avulsos set valor = 210 where id = '99999999-9999-9999-9999-999999999992';
select pg_temp.confere((select valor = 210 from fin_avulsos where id = '99999999-9999-9999-9999-999999999992'), 'estornada a baixa, a guia pode ser corrigida');

-- ------------------------------------------------------------ 6. contábil por empresa: o que não tem obra segue a empresa da conta
select pg_temp.root();
insert into empresas_cnpj (id, razao, cnpj) values ('eeeeeeee-0000-0000-0000-000000000001', 'Filial de exemplo', '00.000.000/0009-49');
insert into fin_contas (id, nome, banco, saldo_inicial, data_saldo, empresa_cnpj_id) values ('44444444-4444-4444-4444-444444444445', 'Conta da filial', 'Banco de exemplo', 0, '2026-12-01', 'eeeeeeee-0000-0000-0000-000000000001');
select pg_temp.como('3');
insert into fin_movimentos (conta_id, data, valor, tipo, descricao) values ('44444444-4444-4444-4444-444444444445', '2026-12-11', -12, 'tarifa', 'Tarifa da filial');
select fin_baixar('avulso', '99999999-9999-9999-9999-999999999992', '2026-12-15', '44444444-4444-4444-4444-444444444445', 210, 0, 0, 0, 'PIX');
select pg_temp.confere((select count(*) = 2 and count(*) filter (where historico = 'Tarifa da filial') = 1 and count(*) filter (where historico = 'Guia sem obra') = 1
    from ctb_lancamentos_cnpj('2026-12-01', '2026-12-31', 'eeeeeeee-0000-0000-0000-000000000001'))
  and (select count(*) filter (where historico in ('Tarifa da filial', 'Guia sem obra')) = 0 and count(*) filter (where historico = 'Tarifa de TED') = 1 from ctb_lancamentos_cnpj('2026-12-01', '2026-12-31', null)),
  'tarifa e guia sem obra pagas pela conta da filial ficam na filial; as da conta sem empresa, na principal');
select pg_temp.confere((select sum(valor) from ctb_lancamentos('2026-12-01', '2026-12-31')) =
  (select sum(valor) from ctb_lancamentos_cnpj('2026-12-01', '2026-12-31', null)) + (select sum(valor) from ctb_lancamentos_cnpj('2026-12-01', '2026-12-31', 'eeeeeeee-0000-0000-0000-000000000001')),
  'principal + filial = consolidado: nenhum lançamento some nem duplica');

-- ------------------------------------------------------------ 8. apoio ao fechamento só com título de verdade
select pg_temp.confere((select count(*) = 1 from fin_titulos() where documento like 'NF-e R4-P%' and situacao = 'pendente_aprovacao')
  and (select count(*) = 0 from ctb_apoio('2026-12-31') where documento like 'NF-e R4-P%') and (select count(*) >= 3 from ctb_apoio('2026-12-31') where documento like 'NF-e R4-%'),
  'compra aguardando aprovação não entra na posição de contas a pagar do apoio ao fechamento');

-- ------------------------------------------------------------ 7. gerencial × contábil: depreciação e competência
select pg_temp.root();
update equipamentos set propriedade = 'proprio', valor_aquisicao = 121000, valor_residual = 1000, data_aquisicao = '2026-10-15', vida_util_meses = 60 where codigo = 'EQ-DEMO';
select pg_temp.como('3');
create temp table cz as select ctb_conciliacao((select id from o), '2026-12-01') j, ctb_conciliacao((select id from o), '2026-11-01') n; grant select on cz to authenticated;
select pg_temp.confere((select (j->>'competencia')::numeric = 500 and (n->>'competencia')::numeric = -500 from cz), 'nota de novembro com custo em dezembro: +500 no gerencial de dezembro e −500 no de novembro, explicados');
select pg_temp.confere((select (j->>'depreciacao')::numeric = (select coalesce(sum(quota), 0) from equip_depreciacao('2026-12-01', '2026-12-31') where obra_id = (select id from o)) from cz)
  and (select (j->>'depreciacao')::numeric = 2000 from cz), 'a depreciação do mês (só contábil) vem destacada');
select pg_temp.confere((select abs((j->>'gerencial')::numeric - (j->>'adm_central')::numeric - (j->>'aluguel_interno')::numeric - (j->>'pendentes')::numeric
    - ((j->>'impostos_gerencial')::numeric - (j->>'impostos_contabil')::numeric) - (j->>'competencia')::numeric + (j->>'depreciacao')::numeric - (j->>'contabil')::numeric) < 0.005 from cz),
  'com as duas linhas novas, a diferença de dezembro fica toda explicada');

-- ------------------------------------------------------------ 10. retenções não passam do valor da NF
select pg_temp.deve_falhar('insert into medicao_nf (medicao_id, iss_ret, glosa) select id, 50000, 10000.01 from medicoes', 'retenções e glosas acima do valor da NF');
select pg_temp.deve_falhar('insert into medicao_nf (medicao_id, iss_ret) select id, -1 from medicoes', 'retenção negativa');
select pg_temp.deve_falhar('insert into medicao_nf (medicao_id, material_aplicado) select id, 60000.01 from medicoes', 'material aplicado acima do valor da NF');
insert into medicao_nf (medicao_id, iss_ret, material_aplicado) select id, 1000, 0 from medicoes;
select pg_temp.deve_falhar('update medicao_nf set glosa = 59000.01', 'alterar a glosa para além do valor da NF');

-- ------------------------------------------------------------ 15. ISS com material aplicado destacado na NF
insert into imp_municipios (obra_id, municipio, iss_aliquota, deducao_materiais_pct, participacao_pct) select id, 'Município A', 5, 40, 100 from o;
select pg_temp.confere((select base = 36000 and devido = 1800 and retido = 1000 from imp_apuracao((select id from o), '2026-11-01') where tributo = 'ISSQN · Município A'), 'sem material destacado: base = 60.000 − 40% de dedução do município');
update medicao_nf set material_aplicado = 20000;
select pg_temp.confere((select base = 40000 and devido = 2000 and a_recolher = 1000 from imp_apuracao((select id from o), '2026-11-01') where tributo = 'ISSQN · Município A'), 'com R$ 20.000 de material destacado na NF: base do ISS = 60.000 − 20.000');
select pg_temp.confere((select base = 60000 from imp_apuracao((select id from o), '2026-11-01') where tributo like 'Tributos federais%'), 'a base dos federais continua sendo o faturamento inteiro');

-- ------------------------------------------------------------ 14. percentual de imposto do planejamento pela regra da obra
select pg_temp.root();
delete from imp_municipios;
insert into regras (chave, obra_id, valor) values ('plano_imposto_modo', null, '"modulo"'), ('imposto_pct_obra', (select id from o), '8.5');
insert into planejamentos (id, obra_id, ano, versao, nome) values ('aaaaaaaa-0000-0000-0000-0000000000f4', (select id from o), 2032, 1, 'Rascunho R4');
select pg_temp.confere((select imposto_pct = 8.5 and status = 'rascunho' from planejamentos where id = 'aaaaaaaa-0000-0000-0000-0000000000f4'), 'obra com percentual fixo de imposto na regra (sem município): o planejamento em rascunho já nasce com ele');
rollback;
\echo ACEITE REVISAO 4 FINANCEIRO: TODOS OS TESTES PASSARAM
