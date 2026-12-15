-- EAR · Resultado da obra: planejado × realizado por mês e acumulado, medido × faturado × recebido e prazo médio de recebimento

create function obra_resultado(p_obra uuid, p_ano int) returns table (
  mes int, plan_fat numeric, plan_custo numeric, fat numeric, custo numeric, impostos numeric, adm_central numeric, resultado numeric,
  faturado numeric, recebido numeric, fechado boolean)
language sql stable security definer set search_path = public as $$
  with pl as (select p.id from planejamentos p where p.obra_id = p_obra and p.ano = p_ano and p.status = 'aprovado' order by p.versao desc limit 1),
  r as (select m, resultado_mes(p_obra, make_date(p_ano, m, 1)) j from generate_series(1, 12) m),
  t as (select * from fin_titulos(p_obra) where origem = 'medicao')
  select r.m,
    coalesce((select round(sum(ps.faturamento * d.pct_fat / 100), 2) from v_plan_servicos ps join plan_dist d on d.plan_servico_id = ps.id and d.mes = r.m where ps.plan_id = (select id from pl)), 0),
    coalesce((select round(sum(ps.custo_total * d.pct_custo / 100), 2) from v_plan_servicos ps join plan_dist d on d.plan_servico_id = ps.id and d.mes = r.m where ps.plan_id = (select id from pl)), 0),
    (r.j->>'faturamento')::numeric, (r.j->>'custo_lancado')::numeric, (r.j->>'impostos')::numeric, (r.j->>'adm_central')::numeric,
    (r.j->>'faturamento')::numeric - (r.j->>'custo')::numeric,
    coalesce((select sum(t.valor) from t join medicoes md on md.id::text = t.origem_id where md.nf_data is not null and extract(year from md.nf_data) = p_ano and extract(month from md.nf_data) = r.m), 0),
    coalesce((select sum(t.valor_pago) from t where t.situacao = 'pago' and extract(year from t.pago_em) = p_ano and extract(month from t.pago_em) = r.m), 0),
    exists (select 1 from fechamentos f where f.obra_id = p_obra and f.competencia = make_date(p_ano, r.m, 1) and f.status = 'fechado')
  from r where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  order by r.m
$$;

-- prazo médio de recebimento: dias entre a NF da medição e o recebimento, por obra e cliente (só títulos recebidos); em aberto à parte
create function prazo_recebimento() returns table (obra_id uuid, obra text, cliente text, recebidos int, valor_recebido numeric, prazo_medio numeric, em_aberto numeric, vencido numeric, prazo_contrato int)
language sql stable security definer set search_path = public as $$
  select o.id, o.codigo, o.cliente,
    count(*) filter (where t.situacao = 'pago')::int, coalesce(sum(t.valor_pago) filter (where t.situacao = 'pago'), 0),
    round(sum((t.pago_em - md.nf_data) * t.valor_pago) filter (where t.situacao = 'pago' and md.nf_data is not null) / nullif(sum(t.valor_pago) filter (where t.situacao = 'pago' and md.nf_data is not null), 0), 1),
    coalesce(sum(t.valor) filter (where t.situacao <> 'pago'), 0), coalesce(sum(t.valor) filter (where t.situacao <> 'pago' and t.vencimento < current_date), 0), o.prazo_recebimento_dias
  from obras o join fin_titulos() t on t.obra_id = o.id and t.origem = 'medicao' join medicoes md on md.id::text = t.origem_id
  where meu_perfil() in ('diretor','financeiro') or (meu_perfil() in ('engenheiro','controller') and acesso_obra(o.id))
  group by o.id
$$;
revoke execute on function obra_resultado(uuid, int), prazo_recebimento() from public, anon;
grant execute on function obra_resultado(uuid, int), prazo_recebimento() to authenticated;
