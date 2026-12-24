-- 0135 · Contábil: alíquota do imposto no histórico do lançamento com no máximo 4 casas, sem zeros à direita.
-- Motivo: a alíquota efetiva vem de uma divisão (ISS por participação + federais) e saía no histórico, no razão e no arquivo
-- exportado para o contador como "11.7300000000000000000000000000000000000000% sobre o faturamento". O valor lançado não muda.
-- A função é a mesma da versão vigente; só o texto do histórico da linha de impostos sobre o faturamento foi alterado.

CREATE OR REPLACE FUNCTION public.ctb_lancamentos(p_ini date, p_fim date, p_obra uuid DEFAULT NULL::uuid)
 RETURNS TABLE(data date, obra_id uuid, evento text, historico text, debito text, credito text, valor numeric, origem text, origem_id text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with pg as (   -- baixas do financeiro, com a conta do banco
    select e.*, coalesce(fc.conta_contabil, ctb_p('bancos')) banco from (select * from fin_estado
          union all
          select origem, origem_id, obra_id, null::date, conta_id, forma, data, valor, 0, 0, 0, por, em from fin_parciais) e
    left join fin_contas fc on fc.id = e.conta_id where e.pago_em is not null),
  passivo as (   -- conta que a baixa de um título a pagar quita, e o histórico
    select pg.*, case pg.origem when 'compra' then ctb_p('fornecedores') when 'terceiro' then ctb_p('fornecedores') when 'terc_med' then ctb_p('fornecedores') when 'locacao' then ctb_p('fornecedores') when 'avulso' then
             case (select categoria from fin_avulsos a where a.id::text = pg.origem_id) when 'reposicao_caixa' then ctb_p('caixa_obra') when 'guia' then ctb_p('impostos_recolher') else ctb_p('transitoria') end
           else ctb_p('salarios_pagar') end conta_baixa,
           case pg.origem when 'compra' then (select c.tipo_doc || ' ' || c.numero || ' · parcela ' || p.numero || ' · ' || f.razao from compra_parcelas p join compras c on c.id = p.compra_id join fornecedores f on f.id = c.fornecedor_id where p.id::text = pg.origem_id)
             when 'avulso' then (select descricao from fin_avulsos a where a.id::text = pg.origem_id)
             when 'folha' then 'Folha ' || to_char(split_part(pg.origem_id, ':', 2)::date, 'MM/YYYY')
             when 'evento' then (select case e.tipo when 'ferias' then 'Férias' when 'rescisao' then 'Rescisão' else '13º salário' end || ' · ' || co.chapa from folha_eventos e join colaboradores co on co.id = e.colaborador_id where e.id::text = pg.origem_id)
             when 'terceiro' then (select 'Terceiro · ' || l.descricao from lancamentos_custo l where l.id::text = pg.origem_id)
             when 'terc_med' then (select 'Medição de terceiro · ' || f.razao from terc_medicoes m join terc_contratos c on c.id = m.contrato_id join fornecedores f on f.id = c.fornecedor_id where m.id::text = pg.origem_id)
             when 'locacao' then 'Locação de equipamento · ' || split_part(pg.origem_id, ':', 3)
             when 'guia_folha' then 'Guia de ' || split_part(pg.origem_id, ':', 3) || ' · folha ' || to_char(split_part(pg.origem_id, ':', 2)::date, 'MM/YYYY')
             else 'DGP' end hist
    from pg where pg.origem <> 'medicao' and not (pg.origem = 'avulso' and (select tipo from fin_avulsos a where a.id::text = pg.origem_id) = 'receber')),
  partidas as (
    -- 1. compra aprovada: custo do CC a fornecedores, na data do documento (competência)
    select c.data_emissao data, c.obra_id, 'Compra aprovada' evento, c.tipo_doc || ' ' || c.numero || ' · ' || f.razao || ' · ' || i.descricao historico,
           coalesce((select dd.conta from ctb_de_para_doc dd where dd.tipo_doc = c.tipo_doc and (dd.cc = i.cc or dd.cc is null) order by (dd.cc is null) limit 1), dp.conta, ctb_p('transitoria')) debito, ctb_p('fornecedores') credito, i.valor_total valor, 'compra' origem, c.id::text origem_id
    from compra_itens i join compras c on c.id = i.compra_id join fornecedores f on f.id = c.fornecedor_id left join ctb_de_para dp on dp.cc = i.cc
    where c.status in ('aprovada','programada','paga')
    union all
    -- 2. folha, DGP, encargos de férias/13º/rescisão, caixa da obra, terceiros e ajustes (o aluguel interno de equipamento próprio é só gerencial)
    select l.data, l.obra_id, case l.origem when 'folha' then 'Folha e encargos' when 'caixa' then 'Caixa da obra' when 'terceiro' then 'Medição de terceiro' when 'equipamento' then 'Locação de equipamento' else 'Ajuste' end,
           l.descricao, coalesce(dp.conta, ctb_p('transitoria')),
           case l.origem when 'folha' then ctb_p('salarios_pagar') when 'caixa' then ctb_p('caixa_obra') when 'ajuste' then ctb_p('transitoria') else ctb_p('fornecedores') end,
           l.valor, 'custo', l.id::text
    from lancamentos_custo l left join ctb_de_para dp on dp.cc = l.cc
    where not l.cancelado and l.valor <> 0 and not (l.origem = 'equipamento' and l.descricao like '%(aluguel interno)')
    union all
    -- 3. pagamentos: quita o passivo pelo principal; juros e multa vão para despesa; desconto obtido é receita
    select pago_em, obra_id, 'Pagamento', hist, conta_baixa, banco, valor_pago - juros - multa, 'pagamento', origem || ':' || origem_id from passivo where valor_pago - juros - multa <> 0
    union all
    select pago_em, obra_id, 'Juros e multa', hist, ctb_p('juros_multas'), banco, juros + multa, 'pagamento', origem || ':' || origem_id from passivo where juros + multa <> 0
    union all
    select pago_em, obra_id, 'Desconto obtido', hist, conta_baixa, ctb_p('descontos_obtidos'), desconto, 'pagamento', origem || ':' || origem_id from passivo where desconto <> 0
    union all
    -- 4. NF de serviço da medição: clientes a receita; retenções; glosas; impostos sobre o faturamento
    select m.nf_data, m.obra_id, 'NF de serviço emitida', 'NF ' || m.nf_numero || ' · medição ' || to_char(m.competencia, 'MM/YYYY'), ctb_p('clientes'), ctb_p('receita'), vf.valor, 'medicao', m.id::text
    from medicoes m join v_faturamento vf on vf.medicao_id = m.id where m.status = 'aprovada' and m.nf_data is not null and vf.valor <> 0
    union all
    select m.nf_data, m.obra_id, 'Retenções na NF', 'NF ' || m.nf_numero || ' · ISS, INSS, IR e PIS/COFINS/CSLL retidos', ctb_p('impostos_recuperar'), ctb_p('clientes'), n.iss_ret + n.inss_ret + n.ir_ret + n.pcc_ret, 'medicao', m.id::text
    from medicoes m join medicao_nf n on n.medicao_id = m.id where m.status = 'aprovada' and m.nf_data is not null and n.iss_ret + n.inss_ret + n.ir_ret + n.pcc_ret <> 0
    union all
    select m.nf_data, m.obra_id, 'Glosa', 'NF ' || m.nf_numero || ' · glosa', ctb_p('glosas'), ctb_p('clientes'), n.glosa, 'medicao', m.id::text
    from medicoes m join medicao_nf n on n.medicao_id = m.id where m.status = 'aprovada' and m.nf_data is not null and n.glosa <> 0
    union all
    select m.nf_data, m.obra_id, 'Impostos sobre o faturamento', 'NF ' || m.nf_numero || ' · ' || rtrim(rtrim(replace(round(imposto_pct(m.obra_id, m.competencia), 4)::text, '.', ','), '0'), ',') || '% sobre o faturamento', ctb_p('deducoes_impostos'), ctb_p('impostos_recolher'), round(vf.valor * imposto_pct(m.obra_id, m.competencia) / 100, 2), 'medicao', m.id::text
    from medicoes m join v_faturamento vf on vf.medicao_id = m.id
    where m.status = 'aprovada' and m.nf_data is not null and round(vf.valor * imposto_pct(m.obra_id, m.competencia) / 100, 2) <> 0
    union all
    -- 5. recebimentos
    select pg.pago_em, pg.obra_id, 'Recebimento', 'NF ' || m.nf_numero, pg.banco, ctb_p('clientes'), pg.valor_pago, 'recebimento', pg.origem_id from pg join medicoes m on m.id::text = pg.origem_id where pg.origem = 'medicao'
    union all
    select pg.pago_em, pg.obra_id, 'Diferença no recebimento', 'NF ' || m.nf_numero, ctb_p('glosas'), ctb_p('clientes'), pg.desconto, 'recebimento', pg.origem_id from pg join medicoes m on m.id::text = pg.origem_id where pg.origem = 'medicao' and pg.desconto <> 0
    union all
    select pg.pago_em, pg.obra_id, 'Recebimento avulso', a.descricao, pg.banco, ctb_p('transitoria'), pg.valor_pago, 'recebimento', pg.origem_id from pg join fin_avulsos a on a.id::text = pg.origem_id where pg.origem = 'avulso' and a.tipo = 'receber'
    union all
    -- 6. movimentos bancários que não são de obra
    select mv.data, null, case mv.tipo when 'tarifa' then 'Tarifa bancária' when 'rendimento' then 'Rendimento' else 'Movimento bancário' end, mv.descricao,
           case when mv.valor > 0 then coalesce(fc.conta_contabil, ctb_p('bancos')) when mv.tipo = 'tarifa' then ctb_p('despesas_bancarias') else ctb_p('transitoria') end,
           case when mv.valor < 0 then coalesce(fc.conta_contabil, ctb_p('bancos')) when mv.tipo = 'rendimento' then ctb_p('rendimentos') else ctb_p('transitoria') end,
           abs(mv.valor), 'movimento', mv.id::text
    from fin_movimentos mv join fin_contas fc on fc.id = mv.conta_id
    union all
    -- 7. depreciação mensal de equipamento próprio
    select d.data, d.obra_id, 'Depreciação', d.codigo || ' · ' || d.descricao || ' · quota de ' || to_char(d.data, 'MM/YYYY'), ctb_p('depreciacao_custo'), ctb_p('depreciacao_acumulada'), d.quota, 'depreciacao', d.equipamento_id::text
    from equip_depreciacao(p_ini, p_fim) d
  )
  select * from partidas p
  where meu_perfil() in ('financeiro','diretor') and p.data between p_ini and p_fim and (p_obra is null or p.obra_id = p_obra)
$function$;
