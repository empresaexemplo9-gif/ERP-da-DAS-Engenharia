-- Obra FICTÍCIA para percorrer o fluxo (roteiro de demonstração). Nenhum dado real.
-- Cenário: contrato 100 un; 80 executadas; 60 medidas → 20 aguardando medição e 20 a executar.
do $$
declare o uuid; it uuid; rv uuid; pl uuid; ps uuid; pi uuid; f uuid; ins uuid; c uuid; m uuid; d date;
begin
  insert into obras (codigo, nome, rodovia, trecho, extensao_km, municipio, cliente, contrato, data_inicio, prazo_dias, regime)
  values ('DEMO-001', 'Obra fictícia de demonstração', 'Rodovia de exemplo', 'Trecho A – B', 10, 'Município de exemplo',
          'Cliente de exemplo', 'CT-000/2026', '2026-11-01', 60, 'A definir') returning id into o;

  insert into contrato_itens (obra_id, codigo, descricao, unidade, preco_unit, grupo_reajuste, servico)
  values (o, '1.1', 'Serviço demonstrativo de pavimentação', 'un', 1000, 'pav', 'SER.PAV') returning id into it;
  insert into contrato_revisoes (obra_id, numero, nome, data_aprovacao) values (o, 0, 'Projeto original', '2026-10-15') returning id into rv;
  insert into contrato_qtd values (rv, it, 100);

  insert into fornecedores (razao, cnpj, tipo, prazo_dias) values ('Fornecedor Fictício Ltda', '00.000.000/0000-00', 'Fornecedor de material', 30) returning id into f;
  insert into insumos (codigo, descricao, unidade, cc, estoque) values ('MAT-DEMO', 'Material demonstrativo', 'un', 'CC0045', true) returning id into ins;
  insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, consumo_padrao, obra_id, servico)
  values ('EQ-DEMO', 'Equipamento demonstrativo', 'Rolo compactador', 'proprio', 150, 'hora', 12, o, 'SER.PAV');

  -- planejamento aprovado e congelado (fator 1,25 → 24 dias trabalhados em 30)
  insert into planejamentos (obra_id, ano, versao, nome, status, fator_dias, adm_central_pct, imposto_pct, aprovado_por, aprovado_em)
  values (o, 2026, 1, 'Planejamento inicial', 'rascunho', 1.25, 3.5, 0, 'Carga de demonstração', now()) returning id into pl;
  insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia, faturamento)
  values (pl, 'SER.PAV', 'un', 100, 5, 100000) returning id into ps;
  insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco) values
    (ps, 'CC0033', 'equipamento', 'Equipamento demonstrativo (h/dia × R$/h)', 'dia', 1, 8, 150),
    (ps, 'CC0031', 'mao_de_obra', 'Equipe de 4 pessoas (R$/dia)', 'dia', 4, 1, 200),
    (ps, 'CC0045', 'material', 'Material demonstrativo (1 un por un de serviço)', 'unidade', 1, 1, 300);
  insert into plan_dist values (ps, 11, 80, 60), (ps, 12, 20, 40);
  insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia, faturamento)
  values (pl, 'C.INDIRETO', 'mês', 0, 0, 0) returning id into pi;
  insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
  values (pi, 'CC0001', 'indireto', 'Equipe administrativa da obra (R$/mês)', 'mes', 1, 1, 5000, 2);
  insert into plan_dist values (pi, 11, 50, 0), (pi, 12, 50, 0);
  update planejamentos set status = 'aprovado' where id = pl;

  -- produção de novembro: 16 dias × 5 un = 80 un
  for d in select g::date from generate_series('2026-11-03'::date, '2026-11-24'::date, '1 day') g
           where extract(dow from g) between 1 and 5 loop
    insert into producao (obra_id, data, servico, item_id, frente, quantidade, unidade, conferido, mes_previsto_medicao)
    values (o, d, 'SER.PAV', it, 'Frente demonstrativa', 5, 'un', true, case when d >= '2026-11-19' then '2026-12-01'::date end);
    insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, litros)
    select o, id, d, 'SER.PAV', 8, 100 from equipamentos where codigo = 'EQ-DEMO';
  end loop;

  -- medição de novembro aprovada: 60 un
  insert into medicoes (obra_id, competencia, status, nf_numero, nf_data, aprovado_por, aprovado_em)
  values (o, '2026-11-01', 'aprovada', 'NFS-DEMO-1', '2026-12-10', 'Carga de demonstração', now()) returning id into m;
  insert into medicao_itens values (m, it, 60);

  -- custos de novembro: material acima do plano (R$ 340 × plano de R$ 300)
  insert into compras (obra_id, fornecedor_id, tipo_doc, numero, data_emissao, status, obs, criado_por_nome)
  values (o, f, 'NF-e', 'DEMO-101', '2026-11-10', 'aprovada', 'Material para a frente demonstrativa', 'Carga de demonstração') returning id into c;
  insert into compra_itens (compra_id, insumo_id, descricao, quantidade, unidade, valor_unit, servico, cc)
  values (c, ins, 'Material demonstrativo', 80, 'un', 340, 'SER.PAV', 'CC0045');
  insert into compra_parcelas (compra_id, numero, vencimento, valor) values (c, 1, '2026-12-10', 27200);
  insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref, criado_por_nome) values
    (o, '2026-11-30', 'SER.PAV', 'CC0033', 'equipamento', 'EQ-DEMO · Equipamento demonstrativo (aluguel interno)', 128, 150, 19200, 'MED-EQ 11/2026', 'Carga de demonstração'),
    (o, '2026-11-30', 'SER.PAV', 'CC0031', 'folha', 'Folha da equipe direta – novembro', null, null, 13500, 'FOLHA 11/2026', 'Carga de demonstração'),
    (o, '2026-11-30', 'C.INDIRETO', 'CC0001', 'folha', 'Folha da equipe administrativa – novembro', null, null, 5000, 'FOLHA 11/2026', 'Carga de demonstração');
end $$;
