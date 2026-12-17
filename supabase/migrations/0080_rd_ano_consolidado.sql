-- RD por serviço e centro de custo no servidor (realizado, Projetado I e II), para o acumulado do ano, os 12 meses lado a lado
-- e a consolidação de várias obras. Mesma regra do RD mensal da tela.
create function rd_mes(p_obra uuid, p_comp date) returns table (servico text, cc text, realizado numeric, projetado1 numeric, projetado2 numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  pl as (select p.* from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = 'aprovado' order by p.versao desc limit 1),
  sv as (select s.*, (select coalesce(sum(pr.quantidade), 0) from producao pr, c where pr.obra_id = p_obra and pr.servico = s.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(s.unidade, ''))
                        and pr.data between c.comp and (c.comp + interval '1 month - 1 day')::date) prod_real
         from v_plan_servicos s where s.plan_id = (select id from pl)),
  fat as (select coalesce((select f.valor from v_faturamento f, c where f.obra_id = p_obra and f.competencia = c.comp limit 1), 0) real,
                 coalesce((select sum(case when sv.quantidade <> 0 then sv.faturamento / sv.quantidade else 0 end * sv.producao_30d) from sv where sv.producao_dia > 0), 0) p1,
                 coalesce((select sum(case when sv.quantidade <> 0 then sv.faturamento / sv.quantidade else 0 end * sv.prod_real) from sv where sv.producao_dia > 0), 0) p2),
  linhas as (
    select v.servico, v.cc, sum(v.valor) real, 0::numeric p1, 0::numeric p2 from v_custos v, c where v.obra_id = p_obra and v.competencia = c.comp group by 1, 2
    union all
    select r.servico, r.cc, 0, sum(r.custo_30d), sum(case when sv.producao_dia > 0 then r.custo_30d * sv.prod_real / nullif(sv.producao_30d, 0) else r.custo_30d end)
    from v_plan_recursos r join sv on sv.id = r.plan_servico_id group by 1, 2
    union all
    select 'C.INDIRETO', 'CC0028', fat.real * adm_central_pct(p_obra, (select comp from c)) / 100, fat.p1 * coalesce((select adm_central_pct from pl), 0) / 100, fat.p2 * coalesce((select adm_central_pct from pl), 0) / 100 from fat
    union all
    select 'C.INDIRETO', 'CC0030', fat.real * coalesce(imposto_pct(p_obra, (select comp from c)), 0) / 100, fat.p1 * coalesce((select imposto_pct from pl), 0) / 100, fat.p2 * coalesce((select imposto_pct from pl), 0) / 100 from fat)
  select l.servico, l.cc, round(sum(l.real), 2), round(coalesce(sum(l.p1), 0), 2), round(coalesce(sum(l.p2), 0), 2)
  from linhas l where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by 1, 2 having round(sum(l.real), 2) <> 0 or round(coalesce(sum(l.p1), 0), 2) <> 0 or round(coalesce(sum(l.p2), 0), 2) <> 0
$$;

-- uma linha por obra, mês, serviço e CC; só entram obras a que o usuário tem acesso
create function rd_linhas(p_obras uuid[], p_ano int) returns table (obra_id uuid, mes int, servico text, cc text, realizado numeric, projetado1 numeric, projetado2 numeric, faturamento numeric)
language sql stable security definer set search_path = public as $$
  select o.id, m, r.servico, r.cc, r.realizado, r.projetado1, r.projetado2, null::numeric
  from obras o cross join generate_series(1, 12) m cross join lateral rd_mes(o.id, make_date(p_ano, m, 1)) r
  where o.id = any(p_obras) and acesso_obra(o.id) and meu_perfil() in ('diretor','engenheiro','controller')
  union all
  select f.obra_id, extract(month from f.competencia)::int, null, null, null, null, null, f.valor
  from v_faturamento f where f.obra_id = any(p_obras) and extract(year from f.competencia) = p_ano and acesso_obra(f.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
$$;
revoke execute on function rd_mes(uuid, date), rd_linhas(uuid[], int) from public, anon;
grant execute on function rd_mes(uuid, date), rd_linhas(uuid[], int) to authenticated;
