-- EAR · Projeção: custo dos meses em aberto montado pelos recursos do planejamento e aberto por serviço e centro de custo.
-- Direto = relação custo ÷ faturamento de cada recurso no plano × faturamento projetado do serviço no mês (pelo saldo distribuído);
-- indireto = custo mensal do plano; administração central e impostos = taxas vigentes sobre o faturamento projetado.

create function projecao_custo_cc(p_proj uuid) returns table (mes int, servico text, cc text, custo numeric)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  pl as (select p.id from planejamentos p, pj where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'aprovado' order by p.versao desc limit 1),
  ab as (select pm.mes from projecao_meses pm where pm.projecao_id = p_proj and not pm.realizado),
  fs as (select ci.servico, ab.mes, sum(i.valor * i.pct[ab.mes] / 100) fat
         from projecao_itens i join contrato_itens ci on ci.id = i.item_id cross join ab where i.projecao_id = p_proj group by 1, 2),
  ft as (select fs.mes, sum(fs.fat) fat from fs group by 1),
  ps as (select s.* from v_plan_servicos s where s.plan_id = (select id from pl)),
  linhas as (
    select fs.mes, ps.servico, r.cc, r.custo_total / ps.faturamento * fs.fat v
    from v_plan_recursos r join ps on ps.id = r.plan_servico_id join fs on fs.servico = ps.servico where ps.faturamento > 0
    union all
    select ft.mes, ps.servico, r.cc, r.custo_30d
    from v_plan_recursos r join ps on ps.id = r.plan_servico_id join ft on ft.fat > 0 where coalesce(ps.faturamento, 0) = 0
    union all
    select ft.mes, 'C.INDIRETO', 'CC0028', ft.fat * adm_central_pct(pj.obra_id, make_date(pj.ano, ft.mes, 1)) / 100 from ft, pj
    union all
    select ft.mes, 'C.INDIRETO', 'CC0030', ft.fat * coalesce(imposto_pct(pj.obra_id, make_date(pj.ano, ft.mes, 1)), 0) / 100 from ft, pj)
  select l.mes, l.servico, l.cc, round(sum(l.v), 2) from linhas l, pj
  where acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') group by 1, 2, 3 having round(sum(l.v), 2) <> 0 order by 1, 2, 3
$$;

create function projecao_aplicar_custo(p_proj uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare pj projecoes; tot numeric;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pj.status <> 'rascunho' then raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
  if not exists (select 1 from projecao_itens where projecao_id = p_proj) then raise exception 'Esta projeção não tem itens de saldo. Gere os itens primeiro.'; end if;
  perform set_config('app.rpc', '1', true);
  update projecao_meses pm set custo = coalesce((select sum(c.custo) from projecao_custo_cc(p_proj) c where c.mes = pm.mes), 0)
  where pm.projecao_id = p_proj and not pm.realizado;
  perform set_config('app.rpc', '', true);
  select sum(custo) into tot from projecao_meses where projecao_id = p_proj and not realizado;
  return tot;
end $$;
revoke execute on function projecao_custo_cc(uuid), projecao_aplicar_custo(uuid) from public, anon;
grant execute on function projecao_custo_cc(uuid), projecao_aplicar_custo(uuid) to authenticated;
