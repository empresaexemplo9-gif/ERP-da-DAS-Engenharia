-- ERP DAS Engenharia · Custo projetado no fluxo de caixa
-- Para cada obra ativa e cada um dos próximos 12 meses (a partir do mês atual), entra como saída prevista o custo
-- que ainda falta lançar: custo do mês na última projeção salva do ano (ou, sem ela, o custo direto do planejamento
-- aprovado × % do mês) menos o custo já lançado naquele mês (compras, folha, equipamentos, terceiros, caixa), porque
-- o que já foi lançado está no fluxo como título de verdade. Data prevista: dia 15 do mês seguinte.

create function custo_projetado() returns table (obra_id uuid, competencia date, valor numeric, previsto numeric, lancado numeric, fonte text, vencimento date)
language sql stable security definer set search_path = public as $$
  with meses as (
    select o.id obra_id, g::date comp, extract(year from g)::int ano, extract(month from g)::int mes
    from obras o, generate_series(date_trunc('month', current_date), date_trunc('month', current_date) + interval '11 months', interval '1 month') g
    where o.situacao = 'ativa'),
  pj as (select distinct on (p.obra_id, p.ano) p.id, p.obra_id, p.ano, p.numero from projecoes p where p.status = 'salva' order by p.obra_id, p.ano, p.numero desc),
  pl as (select distinct on (p.obra_id, p.ano) p.id, p.obra_id, p.ano from planejamentos p where p.status = 'aprovado' order by p.obra_id, p.ano, p.versao desc)
  select m.obra_id, m.comp, round(x.previsto - l.lancado, 2), round(x.previsto, 2), l.lancado, x.fonte, (m.comp + interval '1 month' + interval '14 days')::date
  from meses m
  left join pj on pj.obra_id = m.obra_id and pj.ano = m.ano
  left join projecao_meses pm on pm.projecao_id = pj.id and pm.mes = m.mes and not pm.realizado
  left join pl on pl.obra_id = m.obra_id and pl.ano = m.ano
  cross join lateral (
    select case when pm.projecao_id is not null then pm.custo
                else (select sum(ps.custo_total * d.pct_custo / 100) from v_plan_servicos ps join plan_dist d on d.plan_servico_id = ps.id and d.mes = m.mes where ps.plan_id = pl.id) end previsto,
           case when pm.projecao_id is not null then 'projeção nº ' || pj.numero else 'planejamento aprovado' end fonte) x
  cross join lateral (select coalesce(sum(c.valor), 0) lancado from v_custos c where c.obra_id = m.obra_id and c.competencia = m.comp) l
  where x.previsto - l.lancado >= 0.01
$$;
revoke execute on function custo_projetado() from public, anon, authenticated;   -- só entra pelos títulos do financeiro

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('fin_titulos(uuid)', '    select ''avulso'', a.id::text, a.tipo,',
$t$    select 'custo_proj', cp.obra_id || ':' || cp.competencia, 'pagar', cp.obra_id, 'Custo projetado de ' || to_char(cp.competencia, 'MM/YYYY') || ' ainda não lançado',
           'A definir', cp.fonte, cp.vencimento, cp.valor, 'projetado', null
    from custo_projetado() cp
    union all
    select 'avulso', a.id::text, a.tipo,$t$);
