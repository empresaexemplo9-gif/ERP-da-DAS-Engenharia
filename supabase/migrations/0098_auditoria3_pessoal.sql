-- Terceira auditoria da especificação, pessoal: nota de alimentação só aprova vinculada ao período, rateio por centro de custo,
-- mapa de marmitas, premiação com rubrica própria, DGP no CC do componente e com o percentual de hora extra da obra,
-- taxa de entrega autorizada pelo ADM, recibo do eSocial na admissão, horas acima do limite por colaborador e equipe do dia no ponto.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. nota com centro de custo de alimentação só é aprovada depois de vinculada ao período de refeições (a comparação com o ponto depende do vínculo)
select pg_temp._troca('fn_alim_trava()'::regprocedure, '  if not found or coalesce(trim(n.justificativa), '''') <> '''' then return new; end if;',
  '  if not found then
    if auth.uid() is not null and exists (select 1 from compra_itens i where i.compra_id = new.id and i.cc in (select codigo from centros_custo where nome ilike ''Alimenta%'')) then
      raise exception ''Nota de alimentação sem período: vincule a nota ao período de refeições na tela Alimentação antes de aprovar, para conferir com o ponto.''; end if;
    return new;
  end if;
  if coalesce(trim(n.justificativa), '''') <> '''' then return new; end if;');
-- a tela de alimentação lista também a nota ainda em rascunho, para vincular e ratear antes do envio
select pg_temp._troca('alim_nfs(uuid)'::regprocedure, 'c.status not in (''rascunho'',''cancelada'')', 'c.status <> ''cancelada''');

-- 2. rateio da nota pelos serviços: só os itens de alimentação, mantendo cada centro de custo (refeição e café da manhã)
create or replace function alim_ratear_nota(p_compra uuid) returns integer language plpgsql security definer set search_path = public as $$
declare c compras; nf alim_nf; r record; g record; n int := 0; acum numeric; v numeric; nr int; k int;
begin
  select * into c from compras where id = p_compra for update;
  if not found or not acesso_obra(c.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller','adm') then raise exception 'Compra não encontrada.'; end if;
  if c.status not in ('rascunho','devolvida') then raise exception 'A nota já seguiu para aprovação: o rateio é aplicado antes do envio (ou depois de devolvida).'; end if;
  select * into nf from alim_nf where compra_id = p_compra;
  if not found then raise exception 'Vincule a nota ao período de refeições antes de ratear.'; end if;
  if not exists (select 1 from compra_itens i where i.compra_id = p_compra and i.cc in (select codigo from centros_custo where nome ilike 'Alimenta%') and i.valor_total > 0) then
    raise exception 'A nota não tem itens em centro de custo de alimentação.'; end if;
  select count(*) into nr from alim_rateio(c.obra_id, nf.ini, nf.fim, c.fornecedor_id) x where x.pct > 0;
  if nr = 0 then raise exception 'Não há refeições marcadas no ponto deste período para este fornecedor.'; end if;
  perform set_config('app.rpc', '1', true);
  for g in select i.cc, sum(i.valor_total) tot from compra_itens i where i.compra_id = p_compra and i.cc in (select codigo from centros_custo where nome ilike 'Alimenta%') group by i.cc having sum(i.valor_total) > 0 order by i.cc loop
    delete from compra_itens where compra_id = p_compra and cc = g.cc;
    acum := 0; k := 0;
    for r in select x.servico, x.pct from alim_rateio(c.obra_id, nf.ini, nf.fim, c.fornecedor_id) x where x.pct > 0 order by x.pct loop
      k := k + 1; n := n + 1;
      v := case when k = nr then g.tot - acum else round(g.tot * r.pct / 100, 2) end;   -- a última linha fecha o total do centro de custo
      acum := acum + v;
      insert into compra_itens (compra_id, descricao, quantidade, unidade, valor_unit, servico, cc)
      values (p_compra, 'Alimentação de ' || to_char(nf.ini, 'DD/MM') || ' a ' || to_char(nf.fim, 'DD/MM') || ' · ' || round(r.pct, 1) || '% das refeições', 1, 'vb', v, r.servico, g.cc);
    end loop;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

-- 3. mapa de marmitas do período por fornecedor: marmitas lançadas × refeições marcadas no ponto, com o valor pelo preço combinado
create function alim_marmitas_mapa(p_obra uuid, p_ini date, p_fim date)
returns table (fornecedor_id uuid, fornecedor text, refeicao text, marmitas integer, pelo_ponto integer, valor_marmitas numeric, valor_ponto numeric)
language sql stable security definer set search_path = public as $$
  with m as (
    select k.fornecedor_id, r.refeicao, sum(r.qtd)::int qtd, sum(round(r.qtd * coalesce(k.preco, 0), 2)) valor
    from alim_marmitas a cross join lateral (values ('cafe', a.cafe), ('almoco', a.almoco), ('lanche', a.lanche), ('jantar', a.jantar)) r(refeicao, qtd)
    cross join lateral alim_regra(p_obra, a.data, r.refeicao, a.equipe_id) k
    where a.obra_id = p_obra and a.data between p_ini and p_fim and r.qtd > 0 group by 1, 2),
  p as (
    select k.fornecedor_id, r.refeicao, count(*)::int qtd, sum(coalesce(k.preco, 0)) valor
    from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
    cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, ok)
    cross join lateral alim_regra(p_obra, pd.data, r.refeicao, coalesce(pd.equipe_id, c.equipe_id)) k
    where pd.obra_id = p_obra and pd.data between p_ini and p_fim and r.ok group by 1, 2)
  select coalesce(m.fornecedor_id, p.fornecedor_id), coalesce(f.razao, 'Sem fornecedor definido'), coalesce(m.refeicao, p.refeicao), coalesce(m.qtd, 0), coalesce(p.qtd, 0), coalesce(m.valor, 0), coalesce(p.valor, 0)
  from m full join p on p.fornecedor_id is not distinct from m.fornecedor_id and p.refeicao = m.refeicao
  left join fornecedores f on f.id = coalesce(m.fornecedor_id, p.fornecedor_id)
  where meu_perfil() in ('diretor','dp','adm','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra))
  order by 2, 3
$$;

-- 4. premiação com rubrica própria (incidências próprias); a gratificação continua na sua
alter table folha_rubricas drop constraint folha_rubricas_chave_check;
alter table folha_rubricas add constraint folha_rubricas_chave_check check (chave in ('salario','insalubridade','periculosidade','he50','he100','noturno','dsr','gratificacao','premiacao','reembolso','inss','irrf','desconto'));
insert into folha_rubricas (chave, codigo, descricao, tipo, nat_esocial, inc_inss, inc_irrf, inc_fgts, exemplo) values ('premiacao', '0051', 'Premiação (horas acima do limite)', 'provento', '1211', false, true, false, true);
alter table folha_itens add column v_premiacao numeric not null default 0;   -- parte de v_gratificacao paga como premiação
select pg_temp._troca('folha_calcular(uuid, date)'::regprocedure,
  '''he50'', i.v_he50, ''he100'', i.v_he100, ''noturno'', i.v_noturno)) / uteis * descansos, 2) else 0 end;',
  '''he50'', i.v_he50, ''he100'', i.v_he100, ''noturno'', i.v_noturno,
      ''gratificacao'', coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = ''gratificacao''), 0) + i.v_acima_premio - i.v_premiacao, ''premiacao'', i.v_premiacao)) / uteis * descansos, 2) else 0 end;');
select pg_temp._troca('folha_calcular(uuid, date)'::regprocedure, '    i.he50_h := r.he50 - case when v_banco then r.a50 else 0 end',
  '    i.v_premiacao := case when (select pa.tratamento = ''premiacao'' from ponto_acima pa where pa.obra_id = p_obra and pa.competencia = c) then i.v_acima_premio else 0 end;
    i.he50_h := r.he50 - case when v_banco then r.a50 else 0 end');
select pg_temp._troca('folha_calcular(uuid, date)'::regprocedure, '''dsr'', i.v_dsr, ''gratificacao'', i.v_gratificacao, ''reembolso'', i.v_reembolso);',
  '''dsr'', i.v_dsr, ''gratificacao'', i.v_gratificacao - i.v_premiacao, ''premiacao'', i.v_premiacao, ''reembolso'', i.v_reembolso);');

-- 5. DGP: centro de custo do componente ajustado (sem encargos quando não é salário) e hora extra pelo percentual da obra
alter table dgp add column cc text references centros_custo(codigo);
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'case col.tipo when ''direto'' then ''CC0031'' else ''CC0001'' end', 'coalesce(d.cc, case col.tipo when ''direto'' then ''CC0031'' else ''CC0001'' end)');
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'if d.tipo <> ''desconto'' then', 'if d.tipo <> ''desconto'' and d.cc is null then');
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'd.quantidade * sal / 220 * 1.5', 'd.quantidade * sal / 220 * (1 + (ponto_cfg(d.obra_id, (d.competencia_ref + interval ''1 month - 1 day'')::date)).he_pct_normal / 100)');
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'd.quantidade * sal / 220 * 2', 'd.quantidade * sal / 220 * (1 + (ponto_cfg(d.obra_id, (d.competencia_ref + interval ''1 month - 1 day'')::date)).he_pct_folga / 100)');

-- 6. taxa de entrega: quem autoriza é o ADM da obra (engenheiro e diretor continuam podendo)
select pg_temp._troca('alim_taxa_autorizar(uuid)'::regprocedure, 'meu_perfil() not in (''engenheiro'',''diretor'') or not acesso_obra(t.obra_id) then raise exception ''Só o engenheiro da obra ou o diretor autorizam a taxa de entrega.''',
  'meu_perfil() not in (''adm'',''engenheiro'',''diretor'') or not acesso_obra(t.obra_id) then raise exception ''Só o ADM da obra, o engenheiro ou o diretor autorizam a taxa de entrega.''');

-- 7. admissão: o DP informa a chapa, a data e o recibo do eSocial
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)'::regprocedure, '      raise exception ''Informe a matrícula (chapa) e a data de admissão.''; end if;',
  '      raise exception ''Informe a matrícula (chapa) e a data de admissão.''; end if;
    if coalesce(trim(p_dados->>''recibo''), '''') = '''' then raise exception ''Informe o número do recibo do eSocial da admissão.''; end if;');

-- 8. ponto: "sem hora extra" e escala valem pela equipe gravada no dia, não pela equipe atual do cadastro
select pg_temp._troca('fn_ponto_calc()'::regprocedure, 'from equipes e where e.id = col.equipe_id;', 'from equipes e where e.id = coalesce(new.equipe_id, col.equipe_id);');
select pg_temp._troca('fn_ponto_calc()'::regprocedure, 'from colaboradores c left join equipes e on e.id = c.equipe_id where c.id = new.colaborador_id;', 'from colaboradores c left join equipes e on e.id = coalesce(new.equipe_id, c.equipe_id) where c.id = new.colaborador_id;');

-- 9. horas acima do limite por colaborador, mês a mês, com a produção da equipe ao lado
create function he_acima_colab_mensal(p_obras uuid[], p_ano integer)
returns table (obra_id uuid, obra text, mes integer, equipe text, chapa text, nome text, dias_acima integer, horas_extras numeric, horas_acima numeric, producao numeric, unidades text)
language sql stable security definer set search_path = public as $$
  with g as (
    select o.id obra_id, o.codigo, extract(month from d.data)::int mes, coalesce(e.nome, 'Sem equipe') equipe, c.chapa, c.nome,
           (count(*) filter (where d.he50_acima + d.he100_acima > 0))::int dias, sum(d.he50 + d.he100) he, sum(d.he50_acima + d.he100_acima) acima
    from ponto_dias d join obras o on o.id = d.obra_id join colaboradores c on c.id = d.colaborador_id left join equipes e on e.id = coalesce(d.equipe_id, c.equipe_id)
    where o.id = any(p_obras) and extract(year from d.data) = p_ano and d.tipo in ('T','DT')
      and (acesso_pessoal(o.id) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(o.id)))
    group by o.id, o.codigo, extract(month from d.data), e.nome, c.chapa, c.nome having sum(d.he50_acima + d.he100_acima) > 0)
  select g.obra_id, g.codigo, g.mes, g.equipe, g.chapa, g.nome, g.dias, g.he, g.acima,
         (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = g.obra_id and extract(year from p.data) = p_ano and extract(month from p.data) = g.mes and lower(p.frente) = lower(g.equipe)),
         (select string_agg(distinct p.unidade, ', ') from producao p where p.obra_id = g.obra_id and extract(year from p.data) = p_ano and extract(month from p.data) = g.mes and lower(p.frente) = lower(g.equipe))
  from g order by 2, 3, 4, 6
$$;
revoke execute on function alim_marmitas_mapa(uuid, date, date), he_acima_colab_mensal(uuid[], integer), alim_ratear_nota(uuid) from public, anon;
grant execute on function alim_marmitas_mapa(uuid, date, date), he_acima_colab_mensal(uuid[], integer), alim_ratear_nota(uuid) to authenticated;
