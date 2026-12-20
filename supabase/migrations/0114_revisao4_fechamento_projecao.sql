-- Revisão 4: fechamento mensal (RD), resultado da obra e projeção anual.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. Mês fechado guarda as taxas (adm. central e impostos) usadas no fechamento: regra ou alíquota nova só vale para mês aberto
alter table fechamentos add column taxas jsonb;
update fechamentos f set taxas = jsonb_build_object(
  'adm', case when (f.snapshot->>'faturamento')::numeric > 0 then (f.snapshot->>'adm_central')::numeric / (f.snapshot->>'faturamento')::numeric * 100 else adm_central_pct(f.obra_id, f.competencia) end,
  'imp', case when (f.snapshot->>'faturamento')::numeric > 0 then (f.snapshot->>'impostos')::numeric / (f.snapshot->>'faturamento')::numeric * 100 else coalesce(imposto_pct(f.obra_id, f.competencia), 0) end)
where f.taxas is null;

create function adm_central_pct_rd(p_obra uuid, p_comp date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select (f.taxas->>'adm')::numeric from fechamentos f where f.obra_id = p_obra and f.competencia = date_trunc('month', p_comp)::date and f.status = 'fechado'),
                  adm_central_pct(p_obra, p_comp))
$$;
create function imposto_pct_rd(p_obra uuid, p_comp date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select (f.taxas->>'imp')::numeric from fechamentos f where f.obra_id = p_obra and f.competencia = date_trunc('month', p_comp)::date and f.status = 'fechado'),
                  imposto_pct(p_obra, p_comp), 0)
$$;
revoke all on function adm_central_pct_rd(uuid, date), imposto_pct_rd(uuid, date) from public, anon;
grant execute on function adm_central_pct_rd(uuid, date), imposto_pct_rd(uuid, date) to authenticated;

select pg_temp._troca('resultado_mes(uuid, date)'::regprocedure, 'adm_central_pct(p_obra, p_comp) a', 'adm_central_pct_rd(p_obra, p_comp) a');
select pg_temp._troca('resultado_mes(uuid, date)'::regprocedure, 'imposto_pct(p_obra, p_comp) i', 'imposto_pct_rd(p_obra, p_comp) i');
-- o financeiro vê o resultado da obra no painel (obra_resultado já o autorizava)
select pg_temp._troca('resultado_mes(uuid, date)'::regprocedure, 'meu_perfil() in (''diretor'',''engenheiro'',''controller'')', 'meu_perfil() in (''diretor'',''engenheiro'',''controller'',''financeiro'')');
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure, 'adm_central_pct(p_obra, (select comp from c))', 'adm_central_pct_rd(p_obra, (select comp from c))');
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure, 'imposto_pct(p_obra, (select comp from c))', 'imposto_pct_rd(p_obra, (select comp from c))');

-- 2. Pendências de justificativa e RD por grupo usam a mesma conta do RD do mês (inclusive "projetado pela projeção"); só diretor, engenheiro e controller
create or replace function rd_pendencias(p_obra uuid, p_comp date) returns table (servico text, cc text, realizado numeric, projetado2 numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  select r.servico, r.cc, r.realizado, r.projetado2, r.realizado - r.projetado2
  from rd_mes(p_obra, date_trunc('month', p_comp)::date) r join obras o on o.id = p_obra
  where abs(r.realizado - r.projetado2) > o.desvio_valor and (r.projetado2 = 0 or abs(r.realizado - r.projetado2) / abs(r.projetado2) * 100 > o.desvio_pct)
    and not exists (select 1 from justificativas j where j.obra_id = p_obra and j.competencia = date_trunc('month', p_comp)::date and j.servico = r.servico and j.cc = r.cc)
  order by 1, 2
$$;
create or replace function rd_grupos(p_obra uuid, p_comp date) returns table (servico text, grupo text, tipo text, projetado1 numeric, projetado2 numeric, realizado numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  select r.servico, coalesce(cc.gcc, 'Sem grupo'), cc.tipo, sum(r.projetado1), sum(r.projetado2), sum(r.realizado), sum(r.realizado) - sum(r.projetado2)
  from rd_mes(p_obra, date_trunc('month', p_comp)::date) r left join centros_custo cc on cc.codigo = r.cc
  where not (r.servico = 'C.INDIRETO' and r.cc in ('CC0028','CC0030'))   -- adm. central e impostos ficam fora do quadro por grupo
  group by 1, 2, 3 order by 1, 2
$$;

-- 3. Preço praticado do material pelo mês de custo da compra (o mesmo do realizado), não pela data de emissão
select pg_temp._troca('rd_precos(uuid, date)'::regprocedure, 'c.data_emissao between per.ini and per.fim', 'coalesce(c.competencia, date_trunc(''month'', c.data_emissao)::date) = per.ini');

-- 4. Resultado da obra: o custo planejado inclui adm. central e impostos do plano, como o realizado e como as telas de planejamento e projeção
select pg_temp._troca('obra_resultado(uuid, integer)'::regprocedure, 'select p.id from planejamentos p where p.obra_id = p_obra', 'select p.id, p.adm_central_pct, p.imposto_pct from planejamentos p where p.obra_id = p_obra');
select pg_temp._troca('obra_resultado(uuid, integer)'::regprocedure, 'round(sum(ps.custo_total * d.pct_custo / 100), 2)',
  'round(sum(ps.custo_total * d.pct_custo / 100 + ps.faturamento * d.pct_fat / 100 * (coalesce((select adm_central_pct from pl), 0) + coalesce((select imposto_pct from pl), 0)) / 100), 2)');

-- 5. Rascunho de projeção: mês que fechou depois de criado o rascunho entra como realizado, com os valores do fechamento
create function projecao_meses_fechados(p_proj uuid) returns void language plpgsql security definer set search_path = public as $$
declare pj projecoes; m int; res jsonb;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or pj.status <> 'rascunho' then return; end if;
  perform set_config('app.rpc', '1', true);
  for m in 1..12 loop
    if mes_fechado(pj.obra_id, make_date(pj.ano, m, 1)) then
      res := resultado_mes(pj.obra_id, make_date(pj.ano, m, 1));
      if res is not null then
        update projecao_meses set custo = (res->>'custo')::numeric, faturamento = (res->>'faturamento')::numeric, realizado = true where projecao_id = p_proj and mes = m;
        update projecao_itens set pct[m] = 0 where projecao_id = p_proj and pct[m] <> 0;
      end if;
    end if;
  end loop;
  perform set_config('app.rpc', '', true);
end $$;
revoke all on function projecao_meses_fechados(uuid) from public, anon, authenticated;   -- só é chamada pelas rotinas abaixo

select pg_temp._troca('projecao_salvar(uuid)'::regprocedure, 'raise exception ''Projeção já está salva.''; end if;', 'raise exception ''Projeção já está salva.''; end if;
  perform projecao_meses_fechados(p_id);');
select pg_temp._troca('projecao_aplicar_saldo(uuid)'::regprocedure, 'Gere os itens primeiro.''; end if;', 'Gere os itens primeiro.''; end if;
  perform projecao_meses_fechados(p_proj);');
select pg_temp._troca('projecao_aplicar_custo(uuid)'::regprocedure, 'Gere os itens primeiro.''; end if;', 'Gere os itens primeiro.''; end if;
  perform projecao_meses_fechados(p_proj);');

-- 6. Itens do saldo: herdam também o percentual de custo da projeção anterior; preço pelo último índice de reajuste disponível até hoje (antes: o de janeiro)
do $$ begin
  perform pg_temp._troca('projecao_itens_gerar(uuid)'::regprocedure, 'v_pct numeric[];', 'v_pct numeric[]; v_pc numeric[];');
  perform pg_temp._troca('projecao_itens_gerar(uuid)'::regprocedure, 'delete from projecao_itens where projecao_id = p_proj;', 'perform projecao_meses_fechados(p_proj);
  delete from projecao_itens where projecao_id = p_proj;');
  perform pg_temp._troca('projecao_itens_gerar(uuid)'::regprocedure, 'reajuste_fator(pj.obra_id, ci.grupo_reajuste, make_date(pj.ano, 1, 1))',
    'reajuste_fator(pj.obra_id, ci.grupo_reajuste, coalesce((select max(x.mes) from indices x where x.grupo = ci.grupo_reajuste and x.mes <= least(current_date, make_date(pj.ano, 12, 1))), make_date(pj.ano, 1, 1)))');
  perform pg_temp._troca('projecao_itens_gerar(uuid)'::regprocedure, 'select pct into v_pct from projecao_itens', 'select pct, pct_custo into v_pct, v_pc from projecao_itens');
  perform pg_temp._troca('projecao_itens_gerar(uuid)'::regprocedure, 'insert into projecao_itens values (p_proj, i.item_id, i.q, i.pr, trunc(i.q * i.pr, 2), v_pct, i.qe);',
    'insert into projecao_itens values (p_proj, i.item_id, i.q, i.pr, trunc(i.q * i.pr, 2), v_pct, i.qe, v_pc);');
end $$;

-- 7. Nova projeção já nasce com a cópia ajustada do plano da projeção anterior (preços, produção, recursos)
select pg_temp._troca('projecao_nova(uuid, integer)'::regprocedure, 'perform projecao_itens_gerar(nid);', 'perform projecao_itens_gerar(nid);
  if ant is not null and exists (select 1 from projecao_servicos where projecao_id = ant) then perform projecao_copiar_plano(nid); end if;');

-- 8. Só o engenheiro e o diretor alteram os meses do rascunho (o controller só consulta)
drop policy upd on projecao_meses;
create policy upd on projecao_meses for update to authenticated
  using (exists (select 1 from projecoes p where p.id = projecao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')))
  with check (exists (select 1 from projecoes p where p.id = projecao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')));

-- 9. Observação por mudança de serviço ou recurso entre projeções
create table projecao_recurso_obs (
  projecao_id uuid not null references projecoes(id) on delete cascade,
  servico text not null, recurso text not null default '', campo text not null,
  obs text not null check (length(trim(obs)) > 0), por text default meu_nome(), em timestamptz default now(),
  primary key (projecao_id, servico, recurso, campo));
alter table projecao_recurso_obs enable row level security;
grant select, insert, update, delete on projecao_recurso_obs to authenticated;
create policy sel on projecao_recurso_obs for select to authenticated using (exists (select 1 from projecoes p where p.id = projecao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')));
create policy esc on projecao_recurso_obs for all to authenticated
  using (exists (select 1 from projecoes p where p.id = projecao_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')))
  with check (exists (select 1 from projecoes p where p.id = projecao_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')));
create trigger trg_audit after insert or update or delete on projecao_recurso_obs for each row execute function fn_audit();

-- o que mudou em serviços e recursos: quando um dos lados não tem cópia do plano, compara com o planejamento aprovado (antes listava tudo como incluído ou retirado)
drop function projecao_recursos_mudancas(uuid);
create function projecao_recursos_mudancas(p_proj uuid) returns table (servico text, recurso text, campo text, antes text, depois text, obs text)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  ant as (select p.id from projecoes p, pj where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'salva' and p.numero < pj.numero order by p.numero desc limit 1),
  pl as (select p.id from planejamentos p, pj where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'aprovado' order by p.versao desc limit 1),
  sv as (select projecao_id lado, id, servico, unidade, quantidade, producao_dia, faturamento, incluido from projecao_servicos where projecao_id in (p_proj, (select id from ant))
         union all
         select l.lado, s.id, s.servico, s.unidade, s.quantidade, s.producao_dia, s.faturamento, true
         from plan_servicos s cross join (select p_proj lado union all select id from ant) l
         where s.plan_id = (select id from pl) and not exists (select 1 from projecao_servicos x where x.projecao_id = l.lado)),
  rc as (select projecao_servico_id sid, coalesce(plan_recurso_id::text, cc || '|' || descricao) k, id, descricao, quantidade, coef, preco, meses, incluido from projecao_recursos
         union all select plan_servico_id, id::text, id, descricao, quantidade, coef, preco, meses, true from plan_recursos),
  sa as (select * from sv where lado = (select id from ant)), sd as (select * from sv where lado = p_proj),
  ra as (select s.servico, s.unidade, r.* from rc r join sa s on s.id = r.sid), rd as (select s.servico, s.unidade, r.* from rc r join sd s on s.id = r.sid),
  s as (select coalesce(a.servico, d.servico) servico, a.id a_id, d.id d_id, a.incluido a_inc, d.incluido d_inc, a.producao_dia a_prod, d.producao_dia d_prod, a.quantidade a_qtd, d.quantidade d_qtd, a.faturamento a_fat, d.faturamento d_fat
        from sa a full join sd d on d.servico = a.servico and d.unidade = a.unidade),
  r as (select coalesce(a.servico, d.servico) servico, coalesce(d.descricao, a.descricao) recurso, a.id a_id, d.id d_id, a.incluido a_inc, d.incluido d_inc,
               a.preco a_preco, d.preco d_preco, a.quantidade a_qtd, d.quantidade d_qtd, a.coef a_coef, d.coef d_coef, a.meses a_meses, d.meses d_meses,
               a.quantidade * a.coef * a.preco a_tot, d.quantidade * d.coef * d.preco d_tot
        from ra a full join rd d on d.servico = a.servico and d.unidade = a.unidade and d.k = a.k),
  x as (
    select s.servico, null::text recurso, 'serviço incluído' campo, null::text antes, null::text depois, 1 o from s where s.a_id is null
    union all select s.servico, null, 'serviço retirado', null, null, 2 from s where s.d_id is null
    union all select s.servico, null, 'serviço na projeção', case when s.a_inc then 'sim' else 'não' end, case when s.d_inc then 'sim' else 'não' end, 3 from s where s.a_id is not null and s.d_id is not null and s.a_inc <> s.d_inc
    union all select s.servico, null, 'produção por dia', s.a_prod::text, s.d_prod::text, 4 from s where s.a_id is not null and s.d_id is not null and s.a_prod <> s.d_prod
    union all select s.servico, null, 'quantidade', s.a_qtd::text, s.d_qtd::text, 5 from s where s.a_id is not null and s.d_id is not null and s.a_qtd <> s.d_qtd
    union all select s.servico, null, 'faturamento', s.a_fat::text, s.d_fat::text, 6 from s where s.a_id is not null and s.d_id is not null and s.a_fat <> s.d_fat
    union all select r.servico, r.recurso, 'recurso incluído', null, r.d_tot::text, 7 from r where r.a_id is null
    union all select r.servico, r.recurso, 'recurso retirado', r.a_tot::text, null, 8 from r where r.d_id is null
    union all select r.servico, r.recurso, 'recurso na projeção', case when r.a_inc then 'sim' else 'não' end, case when r.d_inc then 'sim' else 'não' end, 9 from r where r.a_id is not null and r.d_id is not null and r.a_inc <> r.d_inc
    union all select r.servico, r.recurso, 'preço', r.a_preco::text, r.d_preco::text, 10 from r where r.a_id is not null and r.d_id is not null and r.a_preco <> r.d_preco
    union all select r.servico, r.recurso, 'quantidade', r.a_qtd::text, r.d_qtd::text, 11 from r where r.a_id is not null and r.d_id is not null and r.a_qtd <> r.d_qtd
    union all select r.servico, r.recurso, 'coeficiente', r.a_coef::text, r.d_coef::text, 12 from r where r.a_id is not null and r.d_id is not null and r.a_coef <> r.d_coef
    union all select r.servico, r.recurso, 'meses', r.a_meses::text, r.d_meses::text, 13 from r where r.a_id is not null and r.d_id is not null and r.a_meses <> r.d_meses)
  select x.servico, x.recurso, x.campo, x.antes, x.depois,
         (select o.obs from projecao_recurso_obs o where o.projecao_id = p_proj and o.servico = x.servico and o.recurso = coalesce(x.recurso, '') and o.campo = x.campo)
  from x, pj
  where exists (select 1 from ant) and acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') order by x.servico, x.o, x.recurso
$$;
revoke all on function projecao_recursos_mudancas(uuid) from public, anon;
grant execute on function projecao_recursos_mudancas(uuid) to authenticated;

-- 10. Fechar o mês: não aceita mês futuro; guarda as taxas do fechamento; atualiza os rascunhos de projeção da obra
do $$ begin
  perform pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, 'raise exception ''Mês já está fechado.''; end if;', 'raise exception ''Mês já está fechado.''; end if;
  if c > date_trunc(''month'', current_date)::date then raise exception ''Não é possível fechar um mês que ainda não começou.''; end if;');
  perform pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, 'fechado_em, snapshot)', 'fechado_em, snapshot, taxas)');
  perform pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, 'now(), resultado_mes(p_obra, c))',
    'now(), resultado_mes(p_obra, c), jsonb_build_object(''adm'', adm_central_pct(p_obra, c), ''imp'', coalesce(imposto_pct(p_obra, c), 0)))');
  perform pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, 'set status = ''fechado'', ressalvas = null,', 'set status = ''fechado'', ressalvas = null, taxas = excluded.taxas,');
  perform pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, 'snapshot = coalesce(fechamentos.snapshot, excluded.snapshot);', 'snapshot = coalesce(fechamentos.snapshot, excluded.snapshot);
  perform projecao_meses_fechados(pj.id) from projecoes pj where pj.obra_id = p_obra and pj.ano = extract(year from c) and pj.status = ''rascunho'';');
end $$;
