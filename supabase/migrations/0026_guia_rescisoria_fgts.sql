-- ERP DAS Engenharia · Guia rescisória do FGTS
-- Uma guia por rescisão aprovada: FGTS sobre aviso prévio indenizado e 13º da rescisão, mais a multa de 40% (ou 20% no
-- acordo) sobre o saldo informado. Vence em 10 dias corridos a partir do desligamento, junto com as verbas rescisórias.
create or replace function folha_guias(p_obra uuid default null) returns table (
  obra_id uuid, competencia date, tributo text, descricao text, favorecido text, documento text, vencimento date, valor numeric)
language sql stable security definer set search_path = public as $$
  with partes as (
    select fi.obra_id, fi.competencia, sum(fi.inss + fi.inss_patronal) inss, 0::numeric inss13, sum(fi.irrf) irrf, sum(fi.fgts) fgts
    from folha_itens fi join ponto_periodos pp on pp.obra_id = fi.obra_id and pp.competencia = fi.competencia and pp.status = 'folha_fechada'
    group by 1, 2
    union all
    select e.obra_id, e.competencia,
           sum(case when e.tipo <> 'decimo2' then e.inss + greatest(e.encargos - e.fgts, 0) else 0 end),
           sum(case when e.tipo = 'decimo2' then e.inss + greatest(e.encargos - e.fgts, 0) else 0 end),
           sum(e.irrf), sum(case when e.tipo <> 'rescisao' then e.fgts else 0 end)   -- FGTS da rescisão vai em guia rescisória própria
    from folha_eventos e where e.status in ('aprovado','pago') group by 1, 2),
  tot as (
    select t.obra_id, t.competencia, sum(t.inss) inss, sum(t.inss13) inss13, sum(t.irrf) irrf, sum(t.fgts) fgts,
           (t.competencia + interval '1 month' + interval '19 days')::date d20,
           make_date(extract(year from t.competencia)::int, 12, 20) d13
    from partes t group by 1, 2)
  select t.obra_id, t.competencia, g.tributo, g.descricao || ' · folha de ' || to_char(t.competencia, 'MM/YYYY'), g.favorecido,
         g.documento || ' ' || to_char(t.competencia, 'MM/YYYY'),
         g.venc - case extract(dow from g.venc) when 6 then 1 when 0 then 2 else 0 end, g.valor
  from tot t cross join lateral (values
    ('INSS', 'INSS (segurados, empresa, RAT e terceiros)', 'Receita Federal', 'DARF previdenciário', t.inss, t.d20),
    ('INSS13', 'INSS sobre o 13º salário (segurados, empresa, RAT e terceiros)', 'Receita Federal', 'DARF previdenciário do 13º', t.inss13, t.d13),
    ('FGTS', 'FGTS mensal', 'Caixa Econômica Federal', 'Guia do FGTS Digital', t.fgts, t.d20),
    ('IRRF', 'IRRF sobre salários (código 0561)', 'Receita Federal', 'DARF 0561', t.irrf, t.d20)) g(tributo, descricao, favorecido, documento, valor, venc)
  where meu_perfil() in ('dp','diretor','financeiro') and g.valor > 0 and (p_obra is null or t.obra_id = p_obra)
  union all
  -- guia rescisória: uma por rescisão aprovada, com o FGTS das verbas rescisórias e a multa sobre o saldo
  select e.obra_id, e.competencia, 'GRRF ' || coalesce(c.chapa || ' ', '') || left(e.id::text, 8),
         'FGTS rescisório · ' || c.nome || case when m.multa > 0 then ' (verbas rescisórias + multa)' else ' (verbas rescisórias)' end,
         'Caixa Econômica Federal', 'Guia rescisória do FGTS Digital' || coalesce(' · ' || c.chapa, ''),
         e.data_ref + 10, e.fgts + m.multa
  from folha_eventos e join colaboradores c on c.id = e.colaborador_id
  cross join lateral (select coalesce(sum((x->>'v')::numeric), 0) multa from jsonb_array_elements(e.rubricas) x where x->>'t' = 'i' and x->>'r' like 'Multa do FGTS%') m
  where e.tipo = 'rescisao' and e.status in ('aprovado','pago') and e.fgts + m.multa > 0
    and meu_perfil() in ('dp','diretor','financeiro') and (p_obra is null or e.obra_id = p_obra)
$$;
