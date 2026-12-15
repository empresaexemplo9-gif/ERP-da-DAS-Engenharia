-- ERP DAS Engenharia · Faturamento projetado no fluxo de caixa
-- Para cada obra ativa e cada um dos próximos 12 meses (a partir do mês atual) que ainda não tem medição lançada,
-- entra uma previsão de recebimento: o faturamento do mês na última projeção salva do ano ou, se não houver,
-- no planejamento aprovado (faturamento do serviço × % do mês). A data segue a regra da prévia de medição:
-- dia 15 do mês seguinte mais o prazo de recebimento da obra. Quando a medição do mês é lançada, a projeção some.

create function fat_projetado() returns table (obra_id uuid, competencia date, valor numeric, fonte text, vencimento date)
language sql stable security definer set search_path = public as $$
  with meses as (
    select o.id obra_id, o.prazo_recebimento_dias prazo, g::date comp, extract(year from g)::int ano, extract(month from g)::int mes
    from obras o, generate_series(date_trunc('month', current_date), date_trunc('month', current_date) + interval '11 months', interval '1 month') g
    where o.situacao = 'ativa'),
  pj as (select distinct on (p.obra_id, p.ano) p.id, p.obra_id, p.ano, p.numero from projecoes p where p.status = 'salva' order by p.obra_id, p.ano, p.numero desc),
  pl as (select distinct on (p.obra_id, p.ano) p.id, p.obra_id, p.ano from planejamentos p where p.status = 'aprovado' order by p.obra_id, p.ano, p.versao desc)
  select m.obra_id, m.comp, round(x.valor, 2), x.fonte, (m.comp + interval '1 month' + interval '14 days')::date + m.prazo
  from meses m
  left join pj on pj.obra_id = m.obra_id and pj.ano = m.ano
  left join projecao_meses pm on pm.projecao_id = pj.id and pm.mes = m.mes and not pm.realizado
  left join pl on pl.obra_id = m.obra_id and pl.ano = m.ano
  cross join lateral (
    select case when pm.projecao_id is not null then pm.faturamento
                else (select sum(ps.faturamento * d.pct_fat / 100) from plan_servicos ps join plan_dist d on d.plan_servico_id = ps.id and d.mes = m.mes where ps.plan_id = pl.id) end valor,
           case when pm.projecao_id is not null then 'projeção nº ' || pj.numero else 'planejamento aprovado' end fonte) x
  where x.valor > 0 and not exists (select 1 from medicoes md where md.obra_id = m.obra_id and md.competencia = m.comp)
$$;
revoke execute on function fat_projetado() from public, anon, authenticated;   -- só entra pelos títulos do financeiro

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('fin_titulos(uuid)', '    select ''avulso'', a.id::text, a.tipo,',
$t$    select 'projetado', fp.obra_id || ':' || fp.competencia, 'receber', fp.obra_id, 'Faturamento projetado de ' || to_char(fp.competencia, 'MM/YYYY'), o.cliente,
           fp.fonte, fp.vencimento, fp.valor, 'projetado', null
    from fat_projetado() fp join obras o on o.id = fp.obra_id
    union all
    select 'avulso', a.id::text, a.tipo,$t$);
select pg_temp._troca('fin_titulos(uuid)', 'when b.base_sit in (''pendente_aprovacao'',''previsto'') then b.base_sit', 'when b.base_sit in (''pendente_aprovacao'',''previsto'',''projetado'') then b.base_sit');
