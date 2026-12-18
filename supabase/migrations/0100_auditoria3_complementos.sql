-- Terceira auditoria, pontos que tinham ficado em parte: marmitas na trava da nota de alimentação, DGP de hora extra com a
-- base e o DSR da folha, e transporte de massa no relatório de viagens.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. marmitas lançadas por equipe que diferem das refeições marcadas no ponto seguram a aprovação da nota até a justificativa
select pg_temp._troca('fn_alim_trava()'::regprocedure, 'declare n alim_nf; v_nf numeric; v_ap numeric; tol numeric;', 'declare n alim_nf; v_nf numeric; v_ap numeric; tol numeric; v_mm numeric;');
select pg_temp._troca('fn_alim_trava()'::regprocedure, '  v_ap := v_ap + coalesce((select sum(x.valor) from alim_taxas',
  '  select sum(round(r.qtd * coalesce(k.preco, 0), 2)) into v_mm
  from alim_marmitas a cross join lateral (values (''cafe'', a.cafe), (''almoco'', a.almoco), (''lanche'', a.lanche), (''jantar'', a.jantar)) r(refeicao, qtd)
  cross join lateral alim_regra(new.obra_id, a.data, r.refeicao, a.equipe_id) k
  where a.obra_id = new.obra_id and a.data between n.ini and n.fim and r.qtd > 0 and k.fornecedor_id = new.fornecedor_id;
  if v_mm is not null and abs(v_mm - v_ap) > round(greatest(v_mm, v_ap) * coalesce((select alim_tolerancia_pct from ponto_config where obra_id = new.obra_id), 0) / 100, 2) then
    raise exception ''As marmitas lançadas para este fornecedor no período (%) diferem das refeições marcadas no ponto (%). Acerte o ponto ou as marmitas, ou registre a justificativa na tela Alimentação.'',
      translate(to_char(v_mm, ''FM999,999,990.00''), '',.'', ''.,''), translate(to_char(v_ap, ''FM999,999,990.00''), '',.'', ''.,'');
  end if;
  v_ap := v_ap + coalesce((select sum(x.valor) from alim_taxas');

-- 2. DGP de hora extra: mesma conta da folha (salário mais insalubridade ou periculosidade, percentual da obra e DSR do período de referência)
create function dgp_valor_he(p_colab uuid, p_obra uuid, p_comp date, p_qtd numeric, p_folga boolean) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare sal numeric; ins numeric := 0; per numeric := 0; pr record; uteis int; descansos int; cfg ponto_config; v numeric;
begin
  select salario into sal from colaborador_privado where colaborador_id = p_colab;
  select coalesce(sum(case a.tipo when 'insalubridade' then a.valor else 0 end), 0), coalesce(sum(case a.tipo when 'periculosidade' then a.valor else 0 end), 0)
    into ins, per from folha_adicional(p_colab, extract(year from p_comp)::int) a;
  select * into pr from ponto_periodo(p_obra, p_comp);
  select count(*) filter (where not folga), count(*) filter (where folga) into uteis, descansos
  from (select extract(dow from d) = 0 or exists (select 1 from feriados f where f.data = d::date and (f.obra_id is null or f.obra_id = p_obra)) folga
        from generate_series(pr.ini, pr.fim, '1 day') d) x;
  cfg := ponto_cfg(p_obra, (p_comp + interval '1 month - 1 day')::date);
  v := p_qtd * (coalesce(sal, 0) + ins + per) / 220 * (1 + case when p_folga then cfg.he_pct_folga else cfg.he_pct_normal end / 100);
  return v + case when uteis > 0 and (select r.inc_dsr from folha_rubricas r where r.chave = case when p_folga then 'he100' else 'he50' end) then v / uteis * descansos else 0 end;
end $$;
revoke execute on function dgp_valor_he(uuid, uuid, date, numeric, boolean) from public, anon, authenticated;
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'd.quantidade * sal / 220 * (1 + (ponto_cfg(d.obra_id, (d.competencia_ref + interval ''1 month - 1 day'')::date)).he_pct_normal / 100)', 'dgp_valor_he(d.colaborador_id, d.obra_id, d.competencia_ref, d.quantidade, false)');
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'd.quantidade * sal / 220 * (1 + (ponto_cfg(d.obra_id, (d.competencia_ref + interval ''1 month - 1 day'')::date)).he_pct_folga / 100)', 'dgp_valor_he(d.colaborador_id, d.obra_id, d.competencia_ref, d.quantidade, true)');

-- 3. relatório de viagens: transporte de massa pelos tickets da usina (toneladas e t·km), por faixa
select pg_temp._troca('viagens_relatorio(uuid, date, date)'::regprocedure, '    select ''carga'', coalesce(nullif(upper(trim(b.c->>''carga'')), ''''), ''Sem equipamento de carga informado''), null, b.n, b.vol, b.mom, b.hc from b)',
  '    select ''carga'', coalesce(nullif(upper(trim(b.c->>''carga'')), ''''), ''Sem equipamento de carga informado''), null, b.n, b.vol, b.mom, b.hc from b
    union all
    select ''massa'', ''Faixa '' || coalesce(nullif(trim(x.faixa), ''''), ''não informada''), ''massa asfáltica (t)'', x.n, x.t, x.t * x.dmt, 0
    from (select coalesce(l.dados->>''faixa'', f.cabecalho->>''faixa'') faixa, f.id, count(*)::int n,
                 sum(coalesce(nullif(l.dados->>''bruto'', '''')::numeric, 0) - coalesce(nullif(l.dados->>''tara'', '''')::numeric, 0)) t, coalesce(nullif(f.cabecalho->>''dmt'', '''')::numeric, 0) dmt
          from fichas f join ficha_linhas l on l.ficha_id = f.id
          where f.obra_id = p_obra and f.tipo = ''usina'' and f.conferida and f.data between p_ini and p_fim group by 1, f.id) x)');
