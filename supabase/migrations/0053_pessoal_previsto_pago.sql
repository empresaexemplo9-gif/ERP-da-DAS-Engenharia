-- EAR · Mão de obra prevista × paga: custo de pessoal do planejamento aprovado (um mês) contra a folha fechada, por serviço e tipo,
-- com quantidade de pessoas e horas extras; sem valores individuais

create function pessoal_previsto_pago(p_obra uuid, p_comp date) returns table (
  servico text, tipo text, previsto numeric, pago numeric, diferenca numeric, pessoas int, he_horas numeric, he_valor numeric, acima_h numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  pl as (select p.id from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = 'aprovado' order by p.versao desc limit 1),
  prev as (select r.servico, case when r.cc in ('CC0001','CC0002') then 'indireto' else 'direto' end tipo, sum(r.custo_30d) v
           from v_plan_recursos r where r.plan_id = (select id from pl) and r.cc in ('CC0001','CC0002','CC0031','CC0032') group by 1, 2),
  pg as (select co.servico, co.tipo, sum(fi.custo_total) v, count(*)::int n, sum(fi.he50_h + fi.he100_h) h, sum(fi.v_he50 + fi.v_he100 + fi.v_dsr) hv, sum(fi.acima_h) ac
         from folha_itens fi join colaboradores co on co.id = fi.colaborador_id, c where fi.obra_id = p_obra and fi.competencia = c.comp group by 1, 2)
  select coalesce(prev.servico, pg.servico), coalesce(prev.tipo, pg.tipo), round(coalesce(prev.v, 0), 2), round(coalesce(pg.v, 0), 2), round(coalesce(pg.v, 0) - coalesce(prev.v, 0), 2),
         coalesce(pg.n, 0), coalesce(pg.h, 0), round(coalesce(pg.hv, 0), 2), coalesce(pg.ac, 0)
  from prev full join pg on pg.servico = prev.servico and pg.tipo = prev.tipo
  where meu_perfil() in ('diretor','dp','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra))
  order by 2 desc, 1
$$;
revoke execute on function pessoal_previsto_pago(uuid, date) from public, anon;
grant execute on function pessoal_previsto_pago(uuid, date) to authenticated;
