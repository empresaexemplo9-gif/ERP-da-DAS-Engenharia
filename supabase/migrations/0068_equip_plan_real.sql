-- EAR · Equipamentos por serviço: custo planejado × ajustado pela produção × realizado no mês, com o efeito da produção
-- separado do desvio de custo, e as horas planejadas × apontadas

create function equip_plan_real(p_obra uuid, p_comp date) returns table (
  servico text, planejado numeric, ajustado numeric, realizado numeric, efeito_producao numeric, desvio numeric, horas_plan numeric, horas_real numeric, custo_hora_plan numeric, custo_hora_real numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date ini, (date_trunc('month', p_comp) + interval '1 month - 1 day')::date fim),
  pl as (select p.id from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.ini) and p.status = 'aprovado' order by p.versao desc limit 1),
  sv as (select s.*, (select coalesce(sum(pr.quantidade), 0) from producao pr, c where pr.obra_id = p_obra and pr.servico = s.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(s.unidade, '')) and pr.data between c.ini and c.fim) prod_real
         from v_plan_servicos s where s.plan_id = (select id from pl)),
  p as (select sv.servico, sum(r.custo_30d) p1, sum(case when sv.producao_dia > 0 then r.custo_30d * sv.prod_real / nullif(sv.producao_30d, 0) else r.custo_30d end) p2,
               sum(case when r.base = 'dia' then r.quantidade * r.coef * 30 / nullif(sv.fator_dias, 0) end) h1,
               sum(case when r.base = 'dia' then r.quantidade * r.coef * 30 / nullif(sv.fator_dias, 0) * case when sv.producao_dia > 0 then sv.prod_real / nullif(sv.producao_30d, 0) else 1 end end) h2
        from v_plan_recursos r join sv on sv.id = r.plan_servico_id where r.tipo = 'equipamento' group by 1),
  re as (select v.servico, sum(v.valor) v from v_custos v, c where v.obra_id = p_obra and v.competencia = c.ini and v.origem = 'equipamento' group by 1),
  hr as (select a.servico, sum(a.horas_trab) h from equip_apontamentos a, c where a.obra_id = p_obra and a.data between c.ini and c.fim group by 1),
  k as (select servico from p union select servico from re union select servico from hr)
  select k.servico, round(coalesce(p.p1, 0), 2), round(coalesce(p.p2, 0), 2), round(coalesce(re.v, 0), 2), round(coalesce(p.p2, 0) - coalesce(p.p1, 0), 2), round(coalesce(re.v, 0) - coalesce(p.p2, 0), 2),
         round(coalesce(p.h2, 0), 1), coalesce(hr.h, 0), round(p.p2 / nullif(p.h2, 0), 2), round(re.v / nullif(hr.h, 0), 2)
  from k left join p using (servico) left join re using (servico) left join hr using (servico)
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller') order by 1
$$;
revoke execute on function equip_plan_real(uuid, date) from public, anon;
grant execute on function equip_plan_real(uuid, date) to authenticated;
