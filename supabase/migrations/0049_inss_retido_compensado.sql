-- EAR · INSS retido pelo cliente nas notas de medição é compensado na guia previdenciária da folha do mês em que a nota foi emitida

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('folha_guias(uuid)', '  from tot t cross join lateral (values',
$t$  from tot t
  cross join lateral (select coalesce(sum(n.inss_ret), 0) v from medicoes m join medicao_nf n on n.medicao_id = m.id
                      where m.obra_id = t.obra_id and m.status = 'aprovada' and date_trunc('month', m.nf_data)::date = t.competencia) r
  cross join lateral (values$t$);
select pg_temp._troca('folha_guias(uuid)', '(''INSS'', ''INSS (segurados, empresa, RAT e terceiros)'', ''Receita Federal'', ''DARF previdenciário'', t.inss, t.d20),',
$t$('INSS', 'INSS (segurados, empresa, RAT e terceiros)' || case when r.v > 0 then ' · compensado ' || translate(to_char(least(r.v, t.inss), 'FM999,999,990.00'), ',.', '.,') || ' de INSS retido em nota' else '' end,
     'Receita Federal', 'DARF previdenciário', greatest(t.inss - r.v, 0), t.d20),$t$);

-- quanto de INSS retido em nota ainda não coube na guia do mês (crédito a compensar ou pedir restituição)
create function inss_retido_saldo(p_obra uuid) returns table (competencia date, devido numeric, retido numeric, compensado numeric, sobra numeric)
language sql stable security definer set search_path = public as $$
  with d as (
    select x.competencia, sum(x.v) v from (
      select fi.competencia, sum(fi.inss + fi.inss_patronal) v from folha_itens fi join ponto_periodos pp on pp.obra_id = fi.obra_id and pp.competencia = fi.competencia and pp.status = 'folha_fechada' where fi.obra_id = p_obra group by 1
      union all
      select e.competencia, sum(e.inss + greatest(e.encargos - e.fgts, 0)) from folha_eventos e where e.obra_id = p_obra and e.status in ('aprovado','pago') and e.tipo <> 'decimo2' group by 1) x group by 1),
  r as (select date_trunc('month', m.nf_data)::date competencia, sum(n.inss_ret) v from medicoes m join medicao_nf n on n.medicao_id = m.id where m.obra_id = p_obra and m.status = 'aprovada' and m.nf_data is not null group by 1)
  select coalesce(d.competencia, r.competencia), coalesce(d.v, 0), coalesce(r.v, 0), least(coalesce(d.v, 0), coalesce(r.v, 0)), greatest(coalesce(r.v, 0) - coalesce(d.v, 0), 0)
  from d full join r on r.competencia = d.competencia
  where meu_perfil() in ('dp','diretor','financeiro') and coalesce(r.v, 0) > 0
  order by 1
$$;
revoke execute on function inss_retido_saldo(uuid) from public, anon;
grant execute on function inss_retido_saldo(uuid) to authenticated;
