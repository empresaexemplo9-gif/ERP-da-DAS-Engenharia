-- Projeção com cópia editável do planejamento: o engenheiro atualiza a produção por dia, os preços e os recursos,
-- inclui ou retira serviços, e o custo do saldo é recalculado por essa cópia. Percentual de custo separado do de faturamento.

create table projecao_servicos (
  id uuid primary key default gen_random_uuid(),
  projecao_id uuid not null references projecoes(id) on delete cascade,
  plan_servico_id uuid,                                   -- de onde veio (vazio = serviço incluído na projeção)
  servico text not null references servicos(codigo),
  unidade text not null default 'un',
  quantidade numeric not null default 0, producao_dia numeric not null default 0, faturamento numeric not null default 0,
  incluido boolean not null default true, obs text,
  unique (projecao_id, servico, unidade)
);
create table projecao_recursos (
  id uuid primary key default gen_random_uuid(),
  projecao_servico_id uuid not null references projecao_servicos(id) on delete cascade,
  plan_recurso_id uuid,
  cc text not null references centros_custo(codigo),
  tipo text not null check (tipo in ('equipamento','mao_de_obra','material','terceiro','indireto','outro')),
  descricao text not null, base text not null check (base in ('dia','unidade','mes')),
  quantidade numeric not null default 1, coef numeric not null default 1, preco numeric not null default 0, meses numeric not null default 1,
  incluido boolean not null default true
);
create index on projecao_servicos (projecao_id); create index on projecao_recursos (projecao_servico_id);
grant select, insert, update, delete on projecao_servicos, projecao_recursos to authenticated;
alter table projecao_servicos enable row level security; alter table projecao_recursos enable row level security;
create policy sel on projecao_servicos for select to authenticated using (exists (select 1 from projecoes p where p.id = projecao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')));
create policy esc on projecao_servicos for all to authenticated
  using (exists (select 1 from projecoes p where p.id = projecao_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')))
  with check (exists (select 1 from projecoes p where p.id = projecao_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')));
create policy sel on projecao_recursos for select to authenticated using (exists (select 1 from projecao_servicos s join projecoes p on p.id = s.projecao_id where s.id = projecao_servico_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')));
create policy esc on projecao_recursos for all to authenticated
  using (exists (select 1 from projecao_servicos s join projecoes p on p.id = s.projecao_id where s.id = projecao_servico_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')))
  with check (exists (select 1 from projecao_servicos s join projecoes p on p.id = s.projecao_id where s.id = projecao_servico_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')));
create trigger trg_audit after insert or update or delete on projecao_servicos for each row execute function fn_audit();
create trigger trg_audit after insert or update or delete on projecao_recursos for each row execute function fn_audit();

alter table projecao_itens add column pct_custo numeric[];

-- copia o planejamento aprovado (ou a cópia já ajustada da projeção salva anterior) para a projeção em rascunho
create function projecao_copiar_plano(p_proj uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare pj projecoes; pl uuid; ant uuid; s record; nsid uuid; n int := 0;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pj.status <> 'rascunho' then raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
  delete from projecao_servicos where projecao_id = p_proj;
  select p.id into ant from projecoes p where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'salva' and p.numero < pj.numero
    and exists (select 1 from projecao_servicos x where x.projecao_id = p.id) order by p.numero desc limit 1;
  if ant is not null then
    for s in select * from projecao_servicos where projecao_id = ant loop
      insert into projecao_servicos (projecao_id, plan_servico_id, servico, unidade, quantidade, producao_dia, faturamento, incluido, obs)
      values (p_proj, s.plan_servico_id, s.servico, s.unidade, s.quantidade, s.producao_dia, s.faturamento, s.incluido, s.obs) returning id into nsid;
      insert into projecao_recursos (projecao_servico_id, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, incluido)
        select nsid, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, incluido from projecao_recursos where projecao_servico_id = s.id;
      n := n + 1;
    end loop;
    return n;
  end if;
  select id into pl from planejamentos where obra_id = pj.obra_id and ano = pj.ano and status = 'aprovado' order by versao desc limit 1;
  if pl is null then raise exception 'Não há planejamento aprovado para %.', pj.ano; end if;
  for s in select * from plan_servicos where plan_id = pl loop
    insert into projecao_servicos (projecao_id, plan_servico_id, servico, unidade, quantidade, producao_dia, faturamento)
    values (p_proj, s.id, s.servico, s.unidade, s.quantidade, s.producao_dia, s.faturamento) returning id into nsid;
    insert into projecao_recursos (projecao_servico_id, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      select nsid, id, cc, tipo, descricao, base, quantidade, coef, preco, meses from plan_recursos where plan_servico_id = s.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- percentual de custo do item, separado do de faturamento (em branco = o mesmo)
create function projecao_item_dist_custo(p_proj uuid, p_item uuid, p_pct numeric[]) returns void
language plpgsql security definer set search_path = public as $$
declare pj projecoes;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pj.status <> 'rascunho' then raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
  if p_pct is not null and (array_length(p_pct, 1) is distinct from 12 or exists (select 1 from unnest(p_pct) x where x is null or x < 0)) then raise exception 'Informe os 12 percentuais (zero ou mais).'; end if;
  if p_pct is not null and (select sum(x) from unnest(p_pct) x) > 100.005 then raise exception 'A distribuição do custo passa de 100%%.'; end if;
  update projecao_itens set pct_custo = p_pct where projecao_id = p_proj and item_id = p_item;
  if not found then raise exception 'Item não está nesta projeção.'; end if;
end $$;

-- custo do saldo por mês, serviço e CC: pela cópia editável quando existir; senão pelo planejamento aprovado
create or replace function projecao_custo_cc(p_proj uuid) returns table (mes integer, servico text, cc text, custo numeric)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  pl as (select p.id, p.fator_dias from planejamentos p, pj where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'aprovado' order by p.versao desc limit 1),
  usa as (select exists (select 1 from projecao_servicos x where x.projecao_id = p_proj) u),
  ab as (select pm.mes from projecao_meses pm where pm.projecao_id = p_proj and not pm.realizado),
  fs as (select ci.servico, ab.mes, sum(i.valor * i.pct[ab.mes] / 100) fat,
                sum(i.valor * (coalesce(i.pct_custo, i.pct))[ab.mes] / 100 * (1 - coalesce(i.qtd_exec, 0) / nullif(i.saldo_qtd, 0))) fat_c
         from projecao_itens i join contrato_itens ci on ci.id = i.item_id cross join ab where i.projecao_id = p_proj group by 1, 2),
  ft as (select fs.mes, sum(fs.fat) fat from fs group by 1),
  ps as (select s.id, s.servico, s.faturamento from v_plan_servicos s, usa where not usa.u and s.plan_id = (select id from pl)
         union all
         select s.id, s.servico, s.faturamento from projecao_servicos s, usa where usa.u and s.projecao_id = p_proj and s.incluido),
  rec as (select r.plan_servico_id sid, r.cc, r.custo_total, r.custo_30d from v_plan_recursos r, usa where not usa.u and r.plan_id = (select id from pl)
          union all
          select r.projecao_servico_id, r.cc,
                 case r.base when 'dia' then r.quantidade * r.coef * r.preco * coalesce(s.quantidade / nullif(s.producao_dia, 0), 0)
                             when 'unidade' then r.quantidade * r.coef * r.preco * s.quantidade else r.quantidade * r.coef * r.preco * r.meses end,
                 case r.base when 'dia' then r.quantidade * r.coef * r.preco * 30 / (select fator_dias from pl)
                             when 'unidade' then r.quantidade * r.coef * r.preco * s.producao_dia * 30 / (select fator_dias from pl) else r.quantidade * r.coef * r.preco end
          from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id, usa where usa.u and s.projecao_id = p_proj and s.incluido and r.incluido),
  linhas as (
    select fs.mes, ps.servico, r.cc, r.custo_total / ps.faturamento * fs.fat_c v
    from rec r join ps on ps.id = r.sid join fs on fs.servico = ps.servico where ps.faturamento > 0
    union all
    select ft.mes, ps.servico, r.cc, r.custo_30d
    from rec r join ps on ps.id = r.sid cross join ab ft cross join pj
    where coalesce(ps.faturamento, 0) = 0 and (make_date(pj.ano, ft.mes, 1) >= date_trunc('month', current_date)::date or exists (select 1 from fs where fs.mes = ft.mes and fs.fat > 0))
    union all
    select ft.mes, 'C.INDIRETO', 'CC0028', ft.fat * adm_central_pct(pj.obra_id, make_date(pj.ano, ft.mes, 1)) / 100 from ft, pj
    union all
    select ft.mes, 'C.INDIRETO', 'CC0030', ft.fat * coalesce(imposto_pct(pj.obra_id, make_date(pj.ano, ft.mes, 1)), 0) / 100 from ft, pj)
  select l.mes, l.servico, l.cc, round(sum(l.v), 2) from linhas l, pj
  where acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') group by 1, 2, 3 having round(sum(l.v), 2) <> 0 order by 1, 2, 3
$$;

-- o que a cópia mudou em relação ao planejamento aprovado
create function projecao_plano_mudancas(p_proj uuid) returns table (servico text, recurso text, campo text, antes text, depois text)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  s as (select ps.*, p.servico p_servico, p.producao_dia p_prod, p.quantidade p_qtd, p.faturamento p_fat from projecao_servicos ps left join plan_servicos p on p.id = ps.plan_servico_id where ps.projecao_id = p_proj),
  x as (
    select s.servico, null::text recurso, 'serviço incluído na projeção' campo, null::text antes, null::text depois, 1 o from s where s.plan_servico_id is null
    union all select s.servico, null, 'serviço retirado', 'no plano', 'fora da projeção', 2 from s where not s.incluido
    union all select s.servico, null, 'produção por dia', s.p_prod::text, s.producao_dia::text, 3 from s where s.plan_servico_id is not null and s.producao_dia is distinct from s.p_prod
    union all select s.servico, null, 'quantidade', s.p_qtd::text, s.quantidade::text, 4 from s where s.plan_servico_id is not null and s.quantidade is distinct from s.p_qtd
    union all select s.servico, null, 'faturamento', s.p_fat::text, s.faturamento::text, 5 from s where s.plan_servico_id is not null and s.faturamento is distinct from s.p_fat
    union all select s.servico, r.descricao, 'recurso incluído', null, (r.quantidade * r.coef * r.preco)::text, 6 from projecao_recursos r join s on s.id = r.projecao_servico_id where r.plan_recurso_id is null
    union all select s.servico, r.descricao, 'recurso retirado', 'no plano', 'fora da projeção', 7 from projecao_recursos r join s on s.id = r.projecao_servico_id where not r.incluido
    union all select s.servico, r.descricao, 'preço', p.preco::text, r.preco::text, 8 from projecao_recursos r join s on s.id = r.projecao_servico_id join plan_recursos p on p.id = r.plan_recurso_id where r.preco is distinct from p.preco
    union all select s.servico, r.descricao, 'quantidade', p.quantidade::text, r.quantidade::text, 9 from projecao_recursos r join s on s.id = r.projecao_servico_id join plan_recursos p on p.id = r.plan_recurso_id where r.quantidade is distinct from p.quantidade
    union all select s.servico, r.descricao, 'coeficiente', p.coef::text, r.coef::text, 10 from projecao_recursos r join s on s.id = r.projecao_servico_id join plan_recursos p on p.id = r.plan_recurso_id where r.coef is distinct from p.coef)
  select x.servico, x.recurso, x.campo, x.antes, x.depois from x, pj
  where acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') order by x.servico, x.o, x.recurso
$$;

revoke execute on function projecao_copiar_plano(uuid), projecao_item_dist_custo(uuid, uuid, numeric[]), projecao_plano_mudancas(uuid) from public, anon;
grant execute on function projecao_copiar_plano(uuid), projecao_item_dist_custo(uuid, uuid, numeric[]), projecao_plano_mudancas(uuid) to authenticated;
