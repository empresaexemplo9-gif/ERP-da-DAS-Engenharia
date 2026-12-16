-- EAR · RD por grupo de custo: Projetado II × realizado de cada serviço, somado por grupo (pessoal, equipamentos, combustíveis,
-- materiais, serviços, infraestrutura). Base do relatório "Terraplenagem + pavimentação" e de qualquer outra combinação de serviços.

create function rd_grupos(p_obra uuid, p_comp date) returns table (servico text, grupo text, tipo text, projetado1 numeric, projetado2 numeric, realizado numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  pl as (select p.id from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = 'aprovado' order by p.versao desc limit 1),
  sv as (select s.*, (select coalesce(sum(pr.quantidade), 0) from producao pr, c where pr.obra_id = p_obra and pr.servico = s.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(s.unidade, ''))
                        and pr.data between c.comp and (c.comp + interval '1 month - 1 day')::date) prod_real
         from v_plan_servicos s where s.plan_id = (select id from pl)),
  linhas as (
    select v.servico, v.cc, 0::numeric p1, 0::numeric p2, sum(v.valor) real from v_custos v, c where v.obra_id = p_obra and v.competencia = c.comp group by 1, 2
    union all
    select r.servico, r.cc, sum(r.custo_30d), sum(case when sv.producao_dia > 0 then r.custo_30d * sv.prod_real / nullif(sv.producao_30d, 0) else r.custo_30d end), 0
    from v_plan_recursos r join sv on sv.id = r.plan_servico_id group by 1, 2)
  select l.servico, coalesce(cc.gcc, 'Sem grupo'), cc.tipo, round(sum(l.p1), 2), round(coalesce(sum(l.p2), 0), 2), round(sum(l.real), 2), round(sum(l.real) - coalesce(sum(l.p2), 0), 2)
  from linhas l left join centros_custo cc on cc.codigo = l.cc
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by 1, 2, 3 order by 1, 2
$$;
revoke execute on function rd_grupos(uuid, date) from public, anon;
grant execute on function rd_grupos(uuid, date) to authenticated;
