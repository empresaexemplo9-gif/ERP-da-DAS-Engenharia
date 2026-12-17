-- Terceira auditoria da especificação, planejamento, produção e gestão: garantia de horas no custo da linha de equipamento,
-- preço reajustado por item, conferência da produção pelo engenheiro, ressalvas ao fechar o mês, composição do preço do
-- carreteiro, transporte de massa em t·km, levantamentos da produção com fonte e versão, preço praticado de terceiros
-- e histórico de preços ao lado dos recursos da projeção.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. linha de equipamento por dia com garantia de horas: o custo usa o maior entre as horas previstas no mês e a garantia
create or replace view v_plan_recursos with (security_invoker = true) as
select r.id, s.plan_id, r.plan_servico_id, s.servico, r.cc, r.tipo, r.descricao, r.base, r.quantidade, r.coef, r.preco, r.meses,
       r.quantidade * r.coef * r.preco as custo_base,
       round(case r.base when 'dia' then r.quantidade * r.coef * r.preco * coalesce(s.quantidade / nullif(s.producao_dia, 0), 0) * g.f
                         when 'unidade' then r.quantidade * r.coef * r.preco * s.quantidade
                         else r.quantidade * r.coef * r.preco * r.meses end, 2) as custo_total,
       round(case r.base when 'dia' then r.quantidade * r.coef * r.preco * 30 / p.fator_dias * g.f
                         when 'unidade' then r.quantidade * r.coef * r.preco * s.producao_dia * 30 / p.fator_dias
                         else r.quantidade * r.coef * r.preco end, 2) as custo_30d
from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id join planejamentos p on p.id = s.plan_id
cross join lateral (select case when r.tipo = 'equipamento' and r.base = 'dia' and coalesce(r.garantia_h, 0) > 0 and r.coef > 0 and p.fator_dias > 0
                                then greatest(1, r.garantia_h / (r.coef * 30 / p.fator_dias)) else 1 end f) g;

-- 2. preço do item do contrato como o faturamento do plano usa: reajustado e com o deságio da obra
create function plan_precos_itens(p_plan uuid) returns table (item_id uuid, preco numeric)
language sql stable security definer set search_path = public as $$
  select ci.id, round(round(ci.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2)
  from planejamentos pl join obras o on o.id = pl.obra_id join contrato_itens ci on ci.obra_id = pl.obra_id
  where pl.id = p_plan and acesso_obra(pl.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

-- 3. produção: quem confere e quem informa o mês previsto de medição é o engenheiro (ou o diretor)
alter table producao add column conferido_por text, add column conferido_em timestamptz;
create function fn_producao_conf() returns trigger language plpgsql security definer set search_path = public as $$
declare eng boolean := meu_perfil() in ('engenheiro','diretor');
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'INSERT' then
    if new.conferido and not eng then raise exception 'A conferência da produção é do engenheiro da obra.'; end if;
    if new.mes_previsto_medicao is not null and not eng then raise exception 'O mês previsto de medição é informado pelo engenheiro da obra.'; end if;
    if new.conferido then new.conferido_por := meu_nome(); new.conferido_em := now(); end if;
    return new;
  end if;
  if new.conferido is distinct from old.conferido then
    if not eng then raise exception 'A conferência da produção é do engenheiro da obra.'; end if;
    if new.conferido then new.conferido_por := meu_nome(); new.conferido_em := now(); else new.conferido_por := null; new.conferido_em := null; end if;
  else new.conferido_por := old.conferido_por; new.conferido_em := old.conferido_em;
  end if;
  if new.mes_previsto_medicao is distinct from old.mes_previsto_medicao and not eng then raise exception 'O mês previsto de medição é informado pelo engenheiro da obra.'; end if;
  return new;
end $$;
create trigger trg_conf before insert or update on producao for each row execute function fn_producao_conf();

-- a produção criada pela conferência da ficha só nasce conferida quando quem confere é o engenheiro ou o diretor
select pg_temp._troca('ficha_conferir(uuid, numeric, text, text)'::regprocedure, 'coalesce(nullif(trim(p_unidade), ''''), ''un''), true,', 'coalesce(nullif(trim(p_unidade), ''''), ''un''), meu_perfil() in (''engenheiro'',''diretor''),');

-- 4. fechamento do mês: vem depois da folha e da medição do cliente; sem elas, só fecha com ressalva justificada
alter table fechamentos add column ressalvas text;
create function fechar_pendencias(p_obra uuid, p_comp date) returns text[]
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date d)
  select array_remove(array[
    case when exists (select 1 from ponto_periodo(p_obra, c.d) pp join ponto_dias pd on pd.obra_id = p_obra and pd.data between pp.ini and pp.fim)
              and not exists (select 1 from ponto_periodos x where x.obra_id = p_obra and x.competencia = c.d and x.status = 'fechado')
         then 'A folha de ' || to_char(c.d, 'MM/YYYY') || ' ainda não foi fechada: o custo de pessoal do mês pode estar incompleto.' end,
    case when exists (select 1 from producao p where p.obra_id = p_obra and p.data >= c.d and p.data < c.d + interval '1 month')
              and not exists (select 1 from medicoes m where m.obra_id = p_obra and m.competencia = c.d and m.status = 'aprovada')
         then 'Não há medição do cliente aprovada em ' || to_char(c.d, 'MM/YYYY') || ': o faturamento do mês fica zerado.' end], null)
  from c where acesso_obra(p_obra) and meu_perfil() in ('engenheiro','diretor','controller')
$$;
select pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, '  insert into fechamentos (obra_id, competencia, status, fechado_por, fechado_em, snapshot)',
  '  if coalesce(array_length(fechar_pendencias(p_obra, c), 1), 0) > 0 and coalesce(current_setting(''app.ciente'', true), '''') = '''' then
    raise exception ''Antes de fechar o mês: % Feche a folha e aprove a medição, ou feche com ressalva justificada.'', array_to_string(fechar_pendencias(p_obra, c), '' ''); end if;
  insert into fechamentos (obra_id, competencia, status, fechado_por, fechado_em, snapshot)');
create function fechar_mes_ciente(p_obra uuid, p_comp date, p_justificativa text) returns void language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date; pend text[] := fechar_pendencias(p_obra, p_comp);
begin
  if coalesce(trim(p_justificativa), '') = '' then raise exception 'Informe por que o mês será fechado antes da folha ou da medição.'; end if;
  perform set_config('app.ciente', '1', true);
  perform fechar_mes(p_obra, c);
  perform set_config('app.ciente', '', true);
  update fechamentos set ressalvas = nullif(array_to_string(pend, ' '), '') || ' Justificativa de ' || meu_nome() || ': ' || trim(p_justificativa) where obra_id = p_obra and competencia = c and coalesce(array_length(pend, 1), 0) > 0;
end $$;

-- 5. carreteiro: composição do preço (locação, operador e diesel)
alter table veiculos_terceiros add column preco_locacao numeric check (preco_locacao >= 0), add column preco_operador numeric check (preco_operador >= 0), add column preco_diesel numeric check (preco_diesel >= 0);

-- 6. levantamentos e cubações da produção, com fonte e versão
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao','producao'));
drop policy ins on anexos_doc;
create policy ins on anexos_doc for insert to authenticated with check (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao')) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = anexos_doc.ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = anexos_doc.ref_id and p.obra_id = anexos_doc.obra_id)
            when 'producao' then anexos_doc.ref_id = anexos_doc.obra_id
            else exists (select 1 from planejamentos p where p.id = anexos_doc.ref_id and p.obra_id = anexos_doc.obra_id) end);

-- 7. transporte de massa: tickets da usina com caminhão de terceiro cadastrado entram no resumo de carreteiros em t·km
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure, 'coalesce(vt.modalidade, ''momento'') modal, vt.preco vpreco',
  'coalesce(vt.modalidade, ''momento'') modal, vt.preco vpreco, ''m³·km''::text unb');
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure, 'from fx left join veiculos_terceiros vt on vt.id = fx.vid left join fornecedores fo on fo.id = vt.fornecedor_id),',
  'from fx left join veiculos_terceiros vt on vt.id = fx.vid left join fornecedores fo on fo.id = vt.fornecedor_id
    union all
    select f.data, vt.id, fo.razao, vt.placa, count(*)::int, sum(coalesce(nullif(l.dados->>''bruto'', '''')::numeric, 0) - coalesce(nullif(l.dados->>''tara'', '''')::numeric, 0)),
           sum(coalesce(nullif(l.dados->>''bruto'', '''')::numeric, 0) - coalesce(nullif(l.dados->>''tara'', '''')::numeric, 0)) * coalesce(nullif(f.cabecalho->>''dmt'', '''')::numeric, 0),
           0, vt.fornecedor_id, coalesce(vt.modalidade, ''momento''), vt.preco, ''t·km''
    from fichas f join ficha_linhas l on l.ficha_id = f.id join veiculos_terceiros vt on vt.placa = upper(trim(coalesce(l.dados->>''placa'', ''''))) join fornecedores fo on fo.id = vt.fornecedor_id
    where f.obra_id = p_obra and f.tipo = ''usina'' and f.conferida and f.data between p_ini and p_fim
    group by f.id, f.data, vt.id, fo.razao, vt.placa, vt.fornecedor_id, vt.modalidade, vt.preco),');
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure, 'group by v.contratada, v.placa, v.forn, v.vid, v.modal)', 'group by v.contratada, v.placa, v.forn, v.vid, v.modal, v.unb)');
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure, '(select f3.preco_km_unidade from fornecedores f3 where f3.id = v.forn) un',
  'case when v.unb = ''t·km'' then ''t·km'' else (select f3.preco_km_unidade from fornecedores f3 where f3.id = v.forn) end un');

-- 8. preço planejado × praticado também para terceiros (frete, carreteiro, subempreitada): vínculo com o item do contrato de terceiro
alter table plan_recurso_vinculo add column terc_item_id uuid references terc_itens(id);
alter table plan_recurso_vinculo drop constraint plan_recurso_vinculo_check;
alter table plan_recurso_vinculo add constraint plan_recurso_vinculo_check check (num_nonnulls(insumo_id, equipamento_id, funcao_id, terc_item_id) = 1);
select pg_temp._troca('rd_precos(uuid, date)'::regprocedure, 'v.insumo_id, v.equipamento_id, v.funcao_id', 'v.insumo_id, v.equipamento_id, v.funcao_id, v.terc_item_id');
select pg_temp._troca('rd_precos(uuid, date)'::regprocedure, '    from rec where rec.insumo_id is null and rec.equipamento_id is null and rec.funcao_id is null and rec.tipo in (''material'',''equipamento'',''mao_de_obra'')',
  '    from rec where rec.insumo_id is null and rec.equipamento_id is null and rec.funcao_id is null and rec.terc_item_id is null and rec.tipo in (''material'',''equipamento'',''mao_de_obra'',''terceiro'')
    union all
    -- terceiro: valor medido no mês ÷ quantidade medida do item do contrato de terceiro (medições aprovadas)
    select rec.id, rec.servico, rec.cc, rec.tipo, rec.descricao, fo.razao || '' · '' || ti.descricao, ti.unidade, rec.preco,
           (select sum(mi.quantidade * ti.preco) / nullif(sum(mi.quantidade), 0) from terc_medicao_itens mi join terc_medicoes m on m.id = mi.medicao_id, per where mi.item_id = ti.id and m.status = ''aprovada'' and m.competencia = per.ini),
           (select sum(mi.quantidade) from terc_medicao_itens mi join terc_medicoes m on m.id = mi.medicao_id, per where mi.item_id = ti.id and m.status = ''aprovada'' and m.competencia = per.ini)
    from rec join terc_itens ti on ti.id = rec.terc_item_id join terc_contratos tc on tc.id = ti.contrato_id join fornecedores fo on fo.id = tc.fornecedor_id');

-- 9. histórico de preços praticados ao lado de cada recurso da projeção (última referência e média recente), pelo vínculo do recurso do plano
create function projecao_precos_hist(p_proj uuid) returns table (recurso_id uuid, origem text, unidade text, ultimo numeric, ultimo_em date, media numeric)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  r as (select pr.id, v.insumo_id, v.equipamento_id, v.funcao_id, v.terc_item_id, pj.obra_id
        from projecao_recursos pr join projecao_servicos ps on ps.id = pr.projecao_servico_id join pj on pj.id = ps.projecao_id join plan_recurso_vinculo v on v.plan_recurso_id = pr.plan_recurso_id
        where acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller'))
  select r.id, 'compras do insumo', i.unidade, u.valor_unit, u.data_emissao,
         (select round(sum(ci.valor_total) / nullif(sum(ci.quantidade), 0), 4) from compra_itens ci join compras c on c.id = ci.compra_id
           where ci.insumo_id = r.insumo_id and c.obra_id = r.obra_id and c.status not in ('rascunho','cancelada') and c.data_emissao >= current_date - 90)
  from r join insumos i on i.id = r.insumo_id
  left join lateral (select ci.valor_unit, c.data_emissao from compra_itens ci join compras c on c.id = ci.compra_id
                     where ci.insumo_id = r.insumo_id and c.obra_id = r.obra_id and c.status not in ('rascunho','cancelada') order by c.data_emissao desc limit 1) u on true
  union all
  select r.id, 'medição do equipamento', e.valor_unidade, u.pu, u.data,
         (select round(sum(l.valor) / nullif(sum(l.quantidade), 0), 4) from lancamentos_custo l where l.obra_id = r.obra_id and l.origem = 'equipamento' and not l.cancelado and l.descricao like e.codigo || ' · %' and l.data >= current_date - 120)
  from r join equipamentos e on e.id = r.equipamento_id
  left join lateral (select round(sum(l.valor) / nullif(sum(l.quantidade), 0), 4) pu, l.data from lancamentos_custo l
                     where l.obra_id = r.obra_id and l.origem = 'equipamento' and not l.cancelado and l.descricao like e.codigo || ' · %' group by l.data order by l.data desc limit 1) u on true
  union all
  select r.id, 'folha da função', 'pessoa/mês', u.pu, u.competencia, u.pu
  from r join funcoes f on f.id = r.funcao_id
  left join lateral (select round(avg(fi.bruto), 2) pu, fi.competencia from folha_itens fi join colaboradores c on c.id = fi.colaborador_id
                     where fi.obra_id = r.obra_id and c.funcao_id = r.funcao_id group by fi.competencia order by fi.competencia desc limit 1) u on true
  where meu_perfil() in ('diretor','engenheiro')
  union all
  select r.id, 'contrato de terceiro', ti.unidade, ti.preco, null::date, ti.preco from r join terc_itens ti on ti.id = r.terc_item_id
$$;
revoke execute on function plan_precos_itens(uuid), fn_producao_conf(), fechar_pendencias(uuid, date), fechar_mes_ciente(uuid, date, text), projecao_precos_hist(uuid) from public, anon;
grant execute on function plan_precos_itens(uuid), fechar_pendencias(uuid, date), fechar_mes_ciente(uuid, date, text), projecao_precos_hist(uuid) to authenticated;
