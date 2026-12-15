-- EAR · Contas a pagar de terceiros e de locação de equipamento, correção do custo futuro na projeção,
-- auditoria nas tabelas que faltavam e foto do tanque obrigatória no checklist

-- ---------------------------------------------------------------- lançamento de terceiro e de caixa: de quem é e o comprovante
alter table lancamentos_custo add column fornecedor_id uuid references fornecedores(id), add column anexo_path text, add column vencimento date;
alter table colaboradores add column empresa text;                       -- empresa pela qual o colaborador está registrado na obra
alter table medicao_nf add column material_aplicado numeric not null default 0 check (material_aplicado >= 0);   -- quando o contrato separa material

alter table fin_estado drop constraint fin_estado_origem_check;
alter table fin_estado add constraint fin_estado_origem_check check (origem in ('compra','folha','evento','dgp','avulso','medicao','guia_folha','terceiro','locacao'));

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- títulos: medição de terceiro (um por lançamento) e locação de equipamento alugado (um por equipamento e mês)
select pg_temp._troca('fin_titulos(uuid)', '    select ''avulso'', a.id::text, a.tipo,',
$t$    select 'terceiro', l.id::text, 'pagar', l.obra_id, l.descricao, coalesce(f.razao, 'Terceiro'), coalesce(l.ref, 'Medição de terceiro'),
           coalesce(l.vencimento, l.data + coalesce(f.prazo_dias, 30)), l.valor, 'aberto', null
    from lancamentos_custo l left join fornecedores f on f.id = l.fornecedor_id where l.origem = 'terceiro' and not l.cancelado
    union all
    select 'locacao', l.obra_id || ':' || l.data || ':' || e.codigo, 'pagar', l.obra_id, 'Locação de ' || e.codigo || ' · ' || e.descricao, coalesce(f.razao, e.locador, 'Locador'),
           max(l.ref), l.data + coalesce(max(f.prazo_dias), 30), sum(l.valor), 'aberto', null
    from lancamentos_custo l join equipamentos e on e.codigo = split_part(l.descricao, ' · ', 1) and e.propriedade = 'alugado'
    left join fornecedores f on f.id = e.locador_id
    where l.origem = 'equipamento' and not l.cancelado and l.ref like 'MED-EQ %'
    group by l.obra_id, l.data, e.codigo, e.descricao, f.razao, e.locador
    union all
    select 'avulso', a.id::text, a.tipo,$t$);

-- contabilidade: a baixa desses títulos quita Fornecedores (o custo já foi creditado lá)
select pg_temp._troca('ctb_lancamentos(date, date, uuid)', 'case pg.origem when ''compra'' then ctb_p(''fornecedores'') when ''avulso'' then',
  'case pg.origem when ''compra'' then ctb_p(''fornecedores'') when ''terceiro'' then ctb_p(''fornecedores'') when ''locacao'' then ctb_p(''fornecedores'') when ''avulso'' then');
select pg_temp._troca('ctb_lancamentos(date, date, uuid)', '             when ''guia_folha'' then',
$t$             when 'terceiro' then (select 'Terceiro · ' || l.descricao from lancamentos_custo l where l.id::text = pg.origem_id)
             when 'locacao' then 'Locação de equipamento · ' || split_part(pg.origem_id, ':', 3)
             when 'guia_folha' then$t$);
-- arquivo ao banco: esses títulos ainda não têm dados bancários ligados; ficam fora, com o motivo
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'case when t.origem = ''folha'' then ''Folha: o arquivo dos salários é gerado pelo diretor'' else',
  'case when t.origem = ''folha'' then ''Folha: o arquivo dos salários é gerado pelo diretor'' when t.origem in (''terceiro'',''locacao'') then ''Medição de terceiro ou locação: pagar pelo banco e dar a baixa'' else');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 't.origem in (''avulso'',''guia_folha'')', 't.origem in (''avulso'',''guia_folha'',''terceiro'',''locacao'')');

-- ---------------------------------------------------------------- projeção: o custo dos meses futuros leva administração central e impostos,
-- como já acontece nos meses realizados (antes ficava subestimado)
select pg_temp._troca('projecao_nova(uuid, int)', 'insert into projecao_meses values (nid, m, round(vc, 2), round(vf, 2), false);',
  'insert into projecao_meses values (nid, m, round(vc + vf * (coalesce((select adm_central_pct from planejamentos where id = pl), 0) + coalesce(imposto_pct(p_obra, c), 0)) / 100, 2), round(vf, 2), false);');

-- ---------------------------------------------------------------- checklist: foto do marcador do tanque obrigatória na entrada e na saída
select pg_temp._troca('chk_finalizar(uuid)', 'array[''frente'',''traseira'',''lateral_esq'',''lateral_dir'',''painel'',''pneus'']', 'array[''frente'',''traseira'',''lateral_esq'',''lateral_dir'',''painel'',''pneus'',''tanque'']');

-- ---------------------------------------------------------------- auditoria nas tabelas que ainda não tinham (15.1: toda alteração fica registrada)
do $$ declare t text; begin
  foreach t in array array['servicos','centros_custo','gcc','insumos','fornecedores','funcoes','equipes','feriados','plan_servicos','plan_recursos','plan_dist','plan_recurso_vinculo',
    'compra_parcelas','justificativas','projecao_meses','folha_itens','ficha_linhas','chk_respostas','chk_itens','chk_modelos','admissao_docs','fin_remessas','fin_retornos'] loop
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;
create trigger trg_audit_ins after insert on comb_cartao for each row execute function fn_audit();
