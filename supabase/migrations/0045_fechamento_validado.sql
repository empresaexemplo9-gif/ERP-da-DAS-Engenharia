-- EAR · Fechamento validado no banco: o mês só fecha com justificativa em toda linha (serviço × centro de custo) cujo desvio
-- Realizado − Projetado II passa dos limites da obra. É a mesma conta da tela do RD.

create function rd_pendencias(p_obra uuid, p_comp date) returns table (servico text, cc text, realizado numeric, projetado2 numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  pl as (select p.* from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = 'aprovado' order by p.versao desc limit 1),
  sv as (select s.*, (select coalesce(sum(pr.quantidade), 0) from producao pr, c where pr.obra_id = p_obra and pr.servico = s.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(s.unidade, ''))
                        and pr.data between c.comp and (c.comp + interval '1 month - 1 day')::date) prod_real
         from v_plan_servicos s where s.plan_id = (select id from pl)),
  fat as (select coalesce((select f.valor from v_faturamento f, c where f.obra_id = p_obra and f.competencia = c.comp limit 1), 0) real,
                 coalesce((select sum(case when sv.quantidade <> 0 then sv.faturamento / sv.quantidade else 0 end * sv.prod_real) from sv where sv.producao_dia > 0), 0) p2),
  linhas as (
    select v.servico, v.cc, sum(v.valor) real, 0::numeric p2 from v_custos v, c where v.obra_id = p_obra and v.competencia = c.comp group by 1, 2
    union all
    select r.servico, r.cc, 0, sum(case when sv.producao_dia > 0 then r.custo_30d * sv.prod_real / nullif(sv.producao_30d, 0) else r.custo_30d end)
    from v_plan_recursos r join sv on sv.id = r.plan_servico_id group by 1, 2
    union all
    select 'C.INDIRETO', 'CC0028', fat.real * coalesce((select adm_central_pct from pl), 0) / 100, fat.p2 * coalesce((select adm_central_pct from pl), 0) / 100 from fat
    union all
    select 'C.INDIRETO', 'CC0030', fat.real * coalesce(imposto_pct(p_obra, (select comp from c)), 0) / 100, fat.p2 * coalesce((select imposto_pct from pl), 0) / 100 from fat),
  t as (select l.servico, l.cc, round(sum(l.real), 2) real, round(coalesce(sum(l.p2), 0), 2) p2 from linhas l group by 1, 2)
  select t.servico, t.cc, t.real, t.p2, t.real - t.p2
  from t join obras o on o.id = p_obra, c
  where acesso_obra(p_obra) and abs(t.real - t.p2) > o.desvio_valor and (t.p2 = 0 or abs(t.real - t.p2) / abs(t.p2) * 100 > o.desvio_pct)
    and not exists (select 1 from justificativas j where j.obra_id = p_obra and j.competencia = c.comp and j.servico = t.servico and j.cc = t.cc)
  order by 1, 2
$$;

create or replace function fechar_mes(p_obra uuid, p_comp date) returns void
language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date; falta text; n int;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('engenheiro','diretor') then
    raise exception 'Só o engenheiro da obra ou o diretor fecha o mês.'; end if;
  if mes_fechado(p_obra, c) then raise exception 'Mês já está fechado.'; end if;
  select count(*), string_agg(servico || ' / ' || cc, '; ') into n, falta from rd_pendencias(p_obra, c);
  if n > 0 then raise exception 'Faltam justificativas de desvio para % linha(s): %. Justifique no RD antes de fechar o mês.', n, falta; end if;
  insert into fechamentos (obra_id, competencia, status, fechado_por, fechado_em, snapshot)
  values (p_obra, c, 'fechado', meu_nome(), now(), resultado_mes(p_obra, c))
  on conflict (obra_id, competencia) do update
    set status = 'fechado', fechado_por = excluded.fechado_por, fechado_em = excluded.fechado_em,
        snapshot = coalesce(fechamentos.snapshot, excluded.snapshot);  -- preserva a versão fechada original
end $$;
revoke execute on function rd_pendencias(uuid, date) from public, anon;
grant execute on function rd_pendencias(uuid, date) to authenticated;
