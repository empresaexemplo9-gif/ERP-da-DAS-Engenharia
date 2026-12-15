-- EAR · Planejamento (seção 4): parâmetros que faltavam, plano de ataque com mês de início e distribuição automática,
-- faturamento com reajuste, plano do ano seguinte a partir do saldo, e o executado e não medido como previsão de recebimento

alter table planejamentos
  add column lubrificante_pct numeric not null default 5 check (lubrificante_pct >= 0),       -- lubrificante = % do diesel (4.2)
  add column leis_sociais_pct numeric not null default 95 check (leis_sociais_pct >= 0),      -- encargos sobre salário e horas extras
  add column mes_inicio int check (mes_inicio between 1 and 12),
  add column parametros jsonb not null default '{}';                                          -- parâmetros técnicos: teor de CAP, densidades...
alter table plan_servicos add column mes_inicio int check (mes_inicio between 1 and 12), add column ordem int not null default 0;
alter table plan_dist add column qtd_fisica numeric not null default 0, add column dias_trab numeric not null default 0;

-- plano de ataque → cronograma: distribui cada serviço a partir do mês de início, pelos dias corridos (30 por mês)
create function plan_distribuir(p_plan uuid) returns int
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; s record; resto numeric; m int; d numeric; n int := 0;
begin
  select * into pl from planejamentos where id = p_plan;
  if not found or not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão para distribuir o plano.'; end if;
  if pl.status <> 'rascunho' then raise exception 'Só o rascunho pode ser redistribuído.'; end if;
  for s in select * from v_plan_servicos where plan_id = p_plan and dias_corridos > 0 and coalesce((select ps.mes_inicio from plan_servicos ps where ps.id = v_plan_servicos.id), pl.mes_inicio) is not null loop
    delete from plan_dist where plan_servico_id = s.id;
    resto := s.dias_corridos; m := coalesce((select ps.mes_inicio from plan_servicos ps where ps.id = s.id), pl.mes_inicio);
    while resto > 0.0001 and m <= 12 loop
      d := least(resto, 30);
      insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat, qtd_fisica, dias_trab)
      values (s.id, m, round(d / s.dias_corridos * 100, 2), round(d / s.dias_corridos * 100, 2), round(s.quantidade * d / s.dias_corridos, 2), round(s.dias_trab * d / s.dias_corridos, 2));
      resto := resto - d; m := m + 1;
    end loop;
    n := n + 1;
  end loop;
  return n;   -- o que não couber até dezembro fica sem distribuir (segue para o plano do ano seguinte)
end $$;

-- faturamento do plano: quantidade vigente do contrato × preço reajustado, com os arredondamentos da medição
-- (fator com 4 casas, preço com 2, total do item truncado em 2 casas) e o deságio da obra
create function plan_faturamento(p_plan uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; o obras; tot numeric := 0; s record; v numeric;
begin
  select * into pl from planejamentos where id = p_plan;
  if not found or not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pl.status <> 'rascunho' then raise exception 'Só o rascunho pode ser alterado.'; end if;
  select * into o from obras where id = pl.obra_id;
  for s in select * from plan_servicos where plan_id = p_plan loop
    select coalesce(sum(trunc(i.saldo_a_medir * round(round(i.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2), 2)), 0) into v
    from v_saldo_itens i join contrato_itens ci on ci.id = i.item_id where i.obra_id = pl.obra_id and i.servico = s.servico and i.saldo_a_medir > 0;
    update plan_servicos set faturamento = v where id = s.id;
    tot := tot + v;
  end loop;
  return tot;
end $$;

-- plano do ano seguinte: nasce do plano aprovado mais recente, com a quantidade de cada serviço igual ao saldo a medir
create function plan_do_saldo(p_obra uuid, p_ano int) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_base uuid; nid uuid; s record; nsid uuid; q numeric;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Só o engenheiro da obra ou o diretor cria o planejamento.'; end if;
  select id into v_base from planejamentos where obra_id = p_obra and status = 'aprovado' and ano < p_ano order by ano desc, versao desc limit 1;
  if v_base is null then raise exception 'Não há planejamento aprovado de ano anterior para servir de base.'; end if;
  insert into planejamentos (obra_id, ano, versao, nome, fator_dias, adm_central_pct, imposto_pct, lubrificante_pct, leis_sociais_pct, parametros, obs)
  select p_obra, p_ano, coalesce((select max(versao) from planejamentos where obra_id = p_obra and ano = p_ano), 0) + 1, 'Saldo a executar em ' || p_ano,
         fator_dias, adm_central_pct, imposto_pct, lubrificante_pct, leis_sociais_pct, parametros, 'Criado a partir do saldo do contrato (RPFO vigente − medido).' from planejamentos where id = v_base
  returning id into nid;
  for s in select * from plan_servicos where plan_id = v_base loop
    select coalesce(sum(greatest(i.saldo_a_medir, 0)), 0) into q from v_saldo_itens i where i.obra_id = p_obra and i.servico = s.servico and lower(i.unidade) = lower(s.unidade);
    -- serviço sem item medível (indireto) mantém a quantidade; serviço produtivo já concluído não entra
    if exists (select 1 from contrato_itens ci where ci.obra_id = p_obra and ci.servico = s.servico) and q <= 0 then continue; end if;
    insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia, faturamento, ordem)
    values (nid, s.servico, s.unidade, case when q > 0 then q else s.quantidade end, s.producao_dia, 0, s.ordem) returning id into nsid;
    insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      select nsid, cc, tipo, descricao, base, quantidade, coef, preco, meses from plan_recursos where plan_servico_id = s.id;
  end loop;
  return nid;
end $$;

-- executado e não medido (5.5): o que já foi produzido e o cliente ainda não mediu, com o valor e o mês previsto de medição
create function exec_nao_medido(p_obra uuid) returns table (item_id uuid, codigo text, descricao text, unidade text, servico text, quantidade numeric, valor numeric, mes_previsto date)
language sql stable security definer set search_path = public as $$
  select i.item_id, i.codigo, i.descricao, i.unidade, i.servico, i.aguardando_medicao,
         round(i.aguardando_medicao * i.preco_unit * (1 - o.desagio_pct / 100), 2),
         (select max(p.mes_previsto_medicao) from producao p where p.item_id = i.item_id)
  from v_saldo_itens i join obras o on o.id = i.obra_id
  where i.obra_id = p_obra and i.aguardando_medicao > 0 and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
$$;

-- ...e ele entra no fluxo de caixa como faturamento previsto no mês informado (ou no mês atual, se o mês informado já passou)
create or replace function fat_projetado() returns table (obra_id uuid, competencia date, valor numeric, fonte text, vencimento date)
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
  union all
  select o.id, k.comp, sum(round(i.aguardando_medicao * i.preco_unit * (1 - o.desagio_pct / 100), 2)), 'executado e não medido',
         (k.comp + interval '1 month' + interval '14 days')::date + o.prazo_recebimento_dias
  from obras o join v_saldo_itens i on i.obra_id = o.id and i.aguardando_medicao > 0
  cross join lateral (select greatest(coalesce((select date_trunc('month', max(p.mes_previsto_medicao))::date from producao p where p.item_id = i.item_id), date_trunc('month', current_date)::date),
                                      date_trunc('month', current_date)::date) comp) k
  where o.situacao = 'ativa' and not exists (select 1 from medicoes md where md.obra_id = o.id and md.competencia = k.comp)
  group by o.id, k.comp, o.prazo_recebimento_dias
$$;
do $$ declare d text := pg_get_functiondef('fin_titulos(uuid)'::regprocedure);
begin
  if position('select ''projetado'', fp.obra_id || '':'' || fp.competencia,' in d) = 0 then raise exception 'Trecho não encontrado em fin_titulos.'; end if;
  execute replace(d, 'select ''projetado'', fp.obra_id || '':'' || fp.competencia,', 'select ''projetado'', fp.obra_id || '':'' || fp.competencia || case when fp.fonte = ''executado e não medido'' then '':nm'' else '''' end,');
end $$;

revoke execute on function plan_distribuir(uuid), plan_faturamento(uuid), plan_do_saldo(uuid, int), exec_nao_medido(uuid), fat_projetado() from public, anon;
revoke execute on function fat_projetado() from authenticated;
grant execute on function plan_distribuir(uuid), plan_faturamento(uuid), plan_do_saldo(uuid, int), exec_nao_medido(uuid) to authenticated;
