-- Projeção: ganhos e perdas com valor estimado, anexos (planilha de soluções), indireto residual em todos os meses em aberto
-- e registro das mudanças em relação à projeção anterior, com observação. Anexos com fonte e versão do levantamento.

alter table projecoes add column ganhos_valor numeric, add column perdas_valor numeric;

alter table anexos_doc add column fonte text, add column versao text;
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao'));
drop policy ins on anexos_doc;
create policy ins on anexos_doc for insert to authenticated with check (
  acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao')) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = ref_id and p.obra_id = anexos_doc.obra_id)
            else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- o custo indireto continua correndo do mês atual até dezembro, mesmo em mês sem faturamento projetado
select pg_temp._troca('projecao_custo_cc(uuid)',
  'from v_plan_recursos r join ps on ps.id = r.plan_servico_id join ft on ft.fat > 0 where coalesce(ps.faturamento, 0) = 0',
  'from v_plan_recursos r join ps on ps.id = r.plan_servico_id cross join ab ft cross join pj
    where coalesce(ps.faturamento, 0) = 0 and (make_date(pj.ano, ft.mes, 1) >= date_trunc(''month'', current_date)::date or exists (select 1 from fs where fs.mes = ft.mes and fs.fat > 0))');

-- mudanças em relação à projeção salva anterior, item a item
create table projecao_mudanca_obs (
  projecao_id uuid not null references projecoes(id) on delete cascade,
  item_id uuid not null references contrato_itens(id),
  obs text not null check (length(trim(obs)) > 0),
  por text default meu_nome(), em timestamptz default now(),
  primary key (projecao_id, item_id)
);
grant select, insert, update, delete on projecao_mudanca_obs to authenticated;
alter table projecao_mudanca_obs enable row level security;
create policy sel on projecao_mudanca_obs for select to authenticated using (exists (select 1 from projecoes p where p.id = projecao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')));
create policy esc on projecao_mudanca_obs for all to authenticated
  using (exists (select 1 from projecoes p where p.id = projecao_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')))
  with check (exists (select 1 from projecoes p where p.id = projecao_id and p.status = 'rascunho' and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro')));
create trigger trg_audit after insert or update or delete on projecao_mudanca_obs for each row execute function fn_audit();

create function projecao_mudancas(p_proj uuid) returns table (item_id uuid, codigo text, descricao text, unidade text, situacao text,
  qtd_antes numeric, qtd_depois numeric, valor_antes numeric, valor_depois numeric, distribuicao_mudou boolean, obs text)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  ant as (select p.id from projecoes p, pj where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'salva' and p.numero < pj.numero order by p.numero desc limit 1),
  a as (select i.* from projecao_itens i where i.projecao_id = (select id from ant)),
  d as (select i.* from projecao_itens i where i.projecao_id = p_proj)
  select ci.id, ci.codigo, ci.descricao, ci.unidade,
         case when a.item_id is null then 'incluído' when d.item_id is null then 'retirado' else 'alterado' end,
         a.saldo_qtd, d.saldo_qtd, a.valor, d.valor, coalesce(a.pct is distinct from d.pct, false) and a.item_id is not null and d.item_id is not null,
         (select o.obs from projecao_mudanca_obs o where o.projecao_id = p_proj and o.item_id = ci.id)
  from a full join d on d.item_id = a.item_id join contrato_itens ci on ci.id = coalesce(a.item_id, d.item_id), pj
  where exists (select 1 from ant) and acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
    and (a.item_id is null or d.item_id is null or a.saldo_qtd is distinct from d.saldo_qtd or a.valor is distinct from d.valor or a.pct is distinct from d.pct)
  order by ci.codigo
$$;
revoke execute on function projecao_mudancas(uuid) from public, anon;
grant execute on function projecao_mudancas(uuid) to authenticated;
