-- Ensaio dos fluxos complementares pelas telas (férias, caixa da obra, cartão, projeção, terceiros).
-- 1) Caixa da obra: a reposição paga pelo financeiro entra no dinheiro entregue e no saldo em mãos.
-- 2) Plano criado pelo saldo do contrato já nasce com o faturamento do saldo.
-- 3) Projeção: serviço do contrato sem faturamento no plano tem o custo levado pelo percentual do saldo,
--    e não o custo mensal repetido em todos os meses em aberto.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'trecho encontrado % vez(es) em %: %', n, p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- ---------------------------------------------------------------- 1) caixa da obra
-- Antes: "entregue" somava só as entregas registradas à mão; a reposição paga em contas a pagar não aparecia,
-- e o saldo em mãos da obra ficava abaixo do real até alguém registrar a mesma entrega de novo.
drop function caixa_saldo(uuid);
create function caixa_saldo(p_obra uuid)
returns table(entregue numeric, gasto numeric, saldo numeric, fundo numeric, ultima_reposicao date,
              manual numeric, reposto numeric, a_repor numeric, aguardando numeric)
language sql stable security definer set search_path to 'public' as $$
  with t as (   -- títulos de reposição do caixa e quanto de cada um já foi pago
    select a.valor,
           case when e.pago_em is not null then a.valor
                else coalesce((select sum(p.valor) from fin_parciais p where p.origem = 'avulso' and p.origem_id = a.id::text), 0) end pago,
           greatest(e.pago_em, (select max(p.data) from fin_parciais p where p.origem = 'avulso' and p.origem_id = a.id::text)) dt
    from fin_avulsos a left join fin_estado e on e.origem = 'avulso' and e.origem_id = a.id::text
    where a.obra_id = p_obra and a.categoria = 'reposicao_caixa' and not a.cancelado)
  select m.v + r.pago, g.v, m.v + r.pago - g.v, o.caixa_fundo, greatest(m.d, r.d), m.v, r.pago, g.v - r.tit, r.tit - r.pago
  from obras o,
       (select coalesce(sum(valor), 0) v, max(data) d from caixa_reposicoes where obra_id = p_obra) m,
       (select coalesce(sum(pago), 0) pago, coalesce(sum(valor), 0) tit, max(dt) d from t) r,
       (select coalesce(sum(valor), 0) v from lancamentos_custo where obra_id = p_obra and origem = 'caixa' and not cancelado) g
  where o.id = p_obra and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','adm','financeiro')
$$;
revoke all on function caixa_saldo(uuid) from public, anon;
grant execute on function caixa_saldo(uuid) to authenticated;

-- as reposições pagas, para a obra ver de onde veio o dinheiro (uma linha por pagamento, parcial ou final)
create function caixa_reposicoes_pagas(p_obra uuid)
returns table(data date, valor numeric, descricao text, forma text, conta text, por text)
language sql stable security definer set search_path to 'public' as $$
  select x.data, x.valor, a.descricao, x.forma, c.nome, x.por
  from fin_avulsos a
  join lateral (
    select e.pago_em as data,
           a.valor - coalesce((select sum(p.valor) from fin_parciais p where p.origem = 'avulso' and p.origem_id = a.id::text), 0) as valor,
           e.forma, e.conta_id, e.por
    from fin_estado e where e.origem = 'avulso' and e.origem_id = a.id::text and e.pago_em is not null
    union all
    select p.data, p.valor, p.forma, p.conta_id, p.por from fin_parciais p where p.origem = 'avulso' and p.origem_id = a.id::text) x on true
  left join fin_contas c on c.id = x.conta_id
  where a.obra_id = p_obra and a.categoria = 'reposicao_caixa' and not a.cancelado
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','adm','financeiro')
  order by 1 desc, 2 desc
$$;
revoke all on function caixa_reposicoes_pagas(uuid) from public, anon;
grant execute on function caixa_reposicoes_pagas(uuid) to authenticated;

-- ---------------------------------------------------------------- 2) plano pelo saldo do contrato
-- Antes: quantidades vinham do saldo, mas o faturamento de cada serviço nascia zerado; se o engenheiro não usasse
-- "Puxar faturamento do contrato", o plano do ano seguinte era aprovado e congelado sem faturamento.
select pg_temp._troca('plan_do_saldo(uuid, integer)'::regprocedure,
  '  return nid;',
  '  perform plan_faturamento(nid, ''saldo'');
  return nid;');

-- ---------------------------------------------------------------- 3) custo da projeção
select pg_temp._troca('projecao_custo_cc(uuid)'::regprocedure,
  '  linhas as (',
  '  vs as (select ci.servico, sum(i.valor) valor from projecao_itens i join contrato_itens ci on ci.id = i.item_id where i.projecao_id = p_proj group by 1),
  linhas as (');
select pg_temp._troca('projecao_custo_cc(uuid)'::regprocedure,
  'where coalesce(ps.faturamento, 0) = 0 and (make_date(',
  'where coalesce(ps.faturamento, 0) = 0 and not exists (select 1 from vs where vs.servico = ps.servico and vs.valor > 0) and (make_date(');
select pg_temp._troca('projecao_custo_cc(uuid)'::regprocedure,
  '    select ft.mes, ''C.INDIRETO'', ''CC0028'',',
  '    select fs.mes, ps.servico, r.cc, r.custo_total * fs.fat_c / vs.valor
    from rec r join ps on ps.id = r.sid join vs on vs.servico = ps.servico and vs.valor > 0 join fs on fs.servico = ps.servico
    where coalesce(ps.faturamento, 0) = 0
    union all
    select ft.mes, ''C.INDIRETO'', ''CC0028'',');

-- ---------------------------------------------------------------- 4) reajuste no faturamento do plano
-- Antes: o plano usava o índice de janeiro do ano do plano; feito em dezembro ou no começo de janeiro, esse índice ainda
-- não está lançado e o fator caía para 1 (preço inicial, sem reajuste). Agora vale o último índice lançado até janeiro,
-- como a projeção já faz.
create function reajuste_mes_ref(p_grupo text, p_ate date) returns date
language sql stable security definer set search_path to 'public' as $$
  select coalesce((select max(x.mes) from indices x where x.grupo = p_grupo and x.mes <= p_ate), p_ate)
$$;
revoke all on function reajuste_mes_ref(text, date) from public, anon;
grant execute on function reajuste_mes_ref(text, date) to authenticated;

create function pg_temp._troca_n(p_fn regprocedure, p_de text, p_para text, p_n int) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> p_n then raise exception 'trecho encontrado % vez(es) em % (esperado %): %', n, p_fn, p_n, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca_n('plan_faturamento(uuid, text)'::regprocedure,
  'reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1))',
  'reajuste_fator(pl.obra_id, ci.grupo_reajuste, reajuste_mes_ref(ci.grupo_reajuste, make_date(pl.ano, 1, 1)))', 2);
select pg_temp._troca_n('plan_precos_itens(uuid)'::regprocedure,
  'reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1))',
  'reajuste_fator(pl.obra_id, ci.grupo_reajuste, reajuste_mes_ref(ci.grupo_reajuste, make_date(pl.ano, 1, 1)))', 1);

notify pgrst, 'reload schema';
