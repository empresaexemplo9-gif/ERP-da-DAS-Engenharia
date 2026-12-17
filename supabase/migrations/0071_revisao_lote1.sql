-- Revisão da especificação, lote 1: duplicação completa do planejamento, materiais das fichas no estoque,
-- alçadas (aluguel interno, revisão aprovada, PI medido), operadores sem dados pessoais, DP programa a folha.

-- 1. duplicar o planejamento sem perder nada
create or replace function plan_duplicar(p_id uuid, p_nome text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; nid uuid; s record; r record; nsid uuid; nrid uuid;
begin
  select * into pl from planejamentos where id = p_id;
  if not found or not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro','diretor') then
    raise exception 'Sem permissão para duplicar.'; end if;
  insert into planejamentos (obra_id, ano, versao, nome, fator_dias, adm_central_pct, imposto_pct, lubrificante_pct, leis_sociais_pct, mes_inicio, parametros, obs)
  values (pl.obra_id, pl.ano,
          (select max(versao) + 1 from planejamentos where obra_id = pl.obra_id and ano = pl.ano),
          coalesce(nullif(trim(p_nome), ''), pl.nome || ' (cópia)'),
          pl.fator_dias, pl.adm_central_pct, pl.imposto_pct, pl.lubrificante_pct, pl.leis_sociais_pct, pl.mes_inicio, pl.parametros, pl.obs)
  returning id into nid;
  for s in select * from plan_servicos where plan_id = p_id loop
    insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia, faturamento, mes_inicio, ordem)
    values (nid, s.servico, s.unidade, s.quantidade, s.producao_dia, s.faturamento, s.mes_inicio, s.ordem) returning id into nsid;
    for r in select * from plan_recursos where plan_servico_id = s.id loop
      insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      values (nsid, r.cc, r.tipo, r.descricao, r.base, r.quantidade, r.coef, r.preco, r.meses) returning id into nrid;
      insert into plan_recurso_vinculo (plan_recurso_id, insumo_id, equipamento_id, funcao_id)
        select nrid, insumo_id, equipamento_id, funcao_id from plan_recurso_vinculo where plan_recurso_id = r.id;
    end loop;
    insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat, qtd_fisica, dias_trab)
      select nsid, mes, pct_custo, pct_fat, qtd_fisica, dias_trab from plan_dist where plan_servico_id = s.id;
  end loop;
  return nid;
end $$;

create or replace function plan_do_saldo(p_obra uuid, p_ano integer) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_base uuid; nid uuid; s record; r record; nsid uuid; nrid uuid; q numeric;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Só o engenheiro da obra ou o diretor cria o planejamento.'; end if;
  select id into v_base from planejamentos where obra_id = p_obra and status = 'aprovado' and ano < p_ano order by ano desc, versao desc limit 1;
  if v_base is null then raise exception 'Não há planejamento aprovado de ano anterior para servir de base.'; end if;
  -- o plano do saldo começa em janeiro do novo ano
  insert into planejamentos (obra_id, ano, versao, nome, fator_dias, adm_central_pct, imposto_pct, lubrificante_pct, leis_sociais_pct, mes_inicio, parametros, obs)
  select p_obra, p_ano, coalesce((select max(versao) from planejamentos where obra_id = p_obra and ano = p_ano), 0) + 1, 'Saldo a executar em ' || p_ano,
         fator_dias, adm_central_pct, imposto_pct, lubrificante_pct, leis_sociais_pct, 1, parametros, 'Criado a partir do saldo do contrato (RPFO vigente − medido).' from planejamentos where id = v_base
  returning id into nid;
  for s in select * from plan_servicos where plan_id = v_base loop
    select coalesce(sum(greatest(i.saldo_a_medir, 0)), 0) into q from v_saldo_itens i where i.obra_id = p_obra and i.servico = s.servico and lower(i.unidade) = lower(s.unidade);
    if exists (select 1 from contrato_itens ci where ci.obra_id = p_obra and ci.servico = s.servico) and q <= 0 then continue; end if;
    insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia, faturamento, mes_inicio, ordem)
    values (nid, s.servico, s.unidade, case when q > 0 then q else s.quantidade end, s.producao_dia, 0, 1, s.ordem) returning id into nsid;
    for r in select * from plan_recursos where plan_servico_id = s.id loop
      insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      values (nsid, r.cc, r.tipo, r.descricao, r.base, r.quantidade, r.coef, r.preco, r.meses) returning id into nrid;
      insert into plan_recurso_vinculo (plan_recurso_id, insumo_id, equipamento_id, funcao_id)
        select nrid, insumo_id, equipamento_id, funcao_id from plan_recurso_vinculo where plan_recurso_id = r.id;
    end loop;
  end loop;
  return nid;
end $$;

-- 2. materiais consumidos num lançamento de produção (vários por lançamento): baixam o estoque e entram no consumo plano × campo
create table producao_materiais (
  id uuid primary key default gen_random_uuid(),
  producao_id uuid not null references producao(id) on delete cascade,
  insumo_id uuid not null references insumos(id),
  quantidade numeric not null check (quantidade > 0),
  deposito_id uuid references depositos(id)
);
create index on producao_materiais (producao_id);
grant select, insert, update, delete on producao_materiais to authenticated;
alter table producao_materiais enable row level security;
create policy sel on producao_materiais for select to authenticated using (exists (select 1 from producao p where p.id = producao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip')));
create policy esc on producao_materiais for all to authenticated
  using (exists (select 1 from producao p where p.id = producao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') and not mes_fechado(p.obra_id, p.data)))
  with check (exists (select 1 from producao p where p.id = producao_id and acesso_obra(p.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') and not mes_fechado(p.obra_id, p.data)));
create trigger trg_audit after insert or update or delete on producao_materiais for each row execute function fn_audit();

create or replace function est_movimentos() returns table (obra_id uuid, deposito_id uuid, insumo_id uuid, data date, origem text, quantidade numeric, documento text, por text)
language sql stable security definer set search_path = public as $$
  select x.* from (
    select c.obra_id, i.deposito_id, i.insumo_id, c.data_emissao, 'compra'::text, round(i.quantidade * s.fator_conversao, 4), c.tipo_doc || ' ' || c.numero, c.criado_por_nome
    from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
    where i.deposito_id is not null and c.status not in ('rascunho','cancelada')
    union all
    select p.obra_id, p.deposito_id, p.insumo_id, p.data, 'producao', -p.material_qtd, p.servico || coalesce(' · ' || p.frente, ''), null
    from producao p where p.deposito_id is not null and p.insumo_id is not null and p.material_qtd is not null
    union all
    select p.obra_id, pm.deposito_id, pm.insumo_id, p.data, 'producao', -pm.quantidade, p.servico || coalesce(' · ' || p.frente, ''), null
    from producao_materiais pm join producao p on p.id = pm.producao_id where pm.deposito_id is not null
    union all
    select m.obra_id, m.deposito_id, m.insumo_id, m.data, m.tipo, m.quantidade, m.obs, m.por from est_mov m) x(obra_id, deposito_id, insumo_id, data, origem, quantidade, documento, por)
  where auth.uid() is null or (meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(x.obra_id))
$$;

create or replace function consumo_materiais(p_obra uuid, p_ini date, p_fim date) returns table (
  servico text, insumo_id uuid, insumo text, unidade text, producao numeric, aplicado numeric, taxa_campo numeric, taxa_plano numeric, preco numeric, diferenca_qtd numeric, diferenca_valor numeric)
language sql stable security definer set search_path = public as $$
  with u as (select p.servico, p.insumo_id, p.quantidade prod, p.material_qtd mat from producao p
             where p.obra_id = p_obra and p.data between p_ini and p_fim and p.insumo_id is not null and coalesce(p.material_qtd, 0) > 0
             union all
             select p.servico, pm.insumo_id, p.quantidade, pm.quantidade from producao_materiais pm join producao p on p.id = pm.producao_id
             where p.obra_id = p_obra and p.data between p_ini and p_fim),
       ap as (select u.servico, u.insumo_id, sum(u.prod) prod, sum(u.mat) mat from u group by 1, 2),
       pl as (select distinct on (ps.servico, v.insumo_id) ps.servico, v.insumo_id, r.quantidade * r.coef taxa, r.preco
              from planejamentos p join plan_servicos ps on ps.plan_id = p.id join plan_recursos r on r.plan_servico_id = ps.id and r.base = 'unidade'
              join plan_recurso_vinculo v on v.plan_recurso_id = r.id and v.insumo_id is not null
              where p.obra_id = p_obra and p.status = 'aprovado' and p.ano = extract(year from p_fim) order by ps.servico, v.insumo_id, p.versao desc)
  select ap.servico, ap.insumo_id, i.codigo || ' · ' || i.descricao, coalesce(i.unidade_consumo, i.unidade), ap.prod, ap.mat, round(ap.mat / nullif(ap.prod, 0), 4), pl.taxa,
         coalesce((select round(sum(ci.quantidade * ci.valor_unit) / nullif(sum(ci.quantidade * coalesce(i.fator_conversao, 1)), 0), 4) from compra_itens ci join compras c on c.id = ci.compra_id
                   where ci.insumo_id = ap.insumo_id and c.obra_id = p_obra and c.status not in ('rascunho','cancelada')), pl.preco),
         round(ap.mat - pl.taxa * ap.prod, 2),
         round((ap.mat - pl.taxa * ap.prod) * coalesce((select sum(ci.quantidade * ci.valor_unit) / nullif(sum(ci.quantidade * coalesce(i.fator_conversao, 1)), 0) from compra_itens ci join compras c on c.id = ci.compra_id
                   where ci.insumo_id = ap.insumo_id and c.obra_id = p_obra and c.status not in ('rascunho','cancelada')), pl.preco), 2)
  from ap join insumos i on i.id = ap.insumo_id left join pl on pl.servico = ap.servico and pl.insumo_id = ap.insumo_id
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

-- a conferência da ficha leva os materiais (cimento, brita, ligante, CAP…) junto com a produção
create or replace function ficha_conferir_ext(p_id uuid, p_qtd numeric, p_unidade text, p_obs text, p_extra jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid; f fichas; x record;
begin
  pid := ficha_conferir(p_id, p_qtd, p_unidade, p_obs);
  select * into f from fichas where id = p_id;
  if pid is not null and (p_extra->>'momento') is not null then update producao set momento = (p_extra->>'momento')::numeric where id = pid; end if;
  for x in select * from jsonb_to_recordset(coalesce(p_extra->'apontamentos', '[]')) a(equipamento_id uuid, horas numeric, paradas numeric, motivo text) loop
    insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas, motivo_parada, litros, frente, ficha_id, obs)
    values (f.obra_id, x.equipamento_id, f.data, f.servico, coalesce(x.horas, 0), coalesce(x.paradas, 0), nullif(x.motivo, ''), 0, f.frente, p_id, 'Ficha do apontador: Diário de equipamentos');
  end loop;
  for x in select * from jsonb_to_recordset(coalesce(p_extra->'materiais', '[]')) a(insumo_id uuid, quantidade numeric, deposito_id uuid) loop
    if pid is null then raise exception 'Ficha sem produção não pode levar consumo de material.'; end if;
    if x.insumo_id is null or coalesce(x.quantidade, 0) <= 0 then continue; end if;
    if x.deposito_id is not null and not exists (select 1 from depositos d where d.id = x.deposito_id and d.obra_id = f.obra_id) then raise exception 'Depósito de outra obra.'; end if;
    insert into producao_materiais (producao_id, insumo_id, quantidade, deposito_id) values (pid, x.insumo_id, x.quantidade, x.deposito_id);
  end loop;
  return pid;
end $$;

-- 3. o ADM de equipamentos anexa a nota da compra de peças
drop policy if exists anexos_sel on storage.objects;
create policy anexos_sel on storage.objects for select to authenticated
  using (bucket_id = 'anexos' and public.eh('diretor','engenheiro','controller','adm','financeiro','adm_equip')
         and public.acesso_obra(((storage.foldername(name))[1])::uuid));
drop policy if exists anexos_ins on storage.objects;
create policy anexos_ins on storage.objects for insert to authenticated
  with check (bucket_id = 'anexos' and public.eh('diretor','engenheiro','controller','adm','adm_equip')
              and public.acesso_obra(((storage.foldername(name))[1])::uuid));

-- 4. aluguel interno do equipamento próprio: só o diretor define
create function fn_equip_aluguel_interno() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or meu_perfil() = 'diretor' then return new; end if;
  if tg_op = 'INSERT' then
    if new.propriedade = 'proprio' and coalesce(new.valor, 0) <> 0 then raise exception 'O valor de aluguel interno do equipamento próprio é definido pelo diretor. Cadastre sem valor e peça a ele.'; end if;
  elsif (new.propriedade = 'proprio' or old.propriedade = 'proprio') and (new.valor is distinct from old.valor or new.valor_unidade is distinct from old.valor_unidade
        or new.garantia_horas is distinct from old.garantia_horas or new.propriedade is distinct from old.propriedade) then
    raise exception 'O valor de aluguel interno do equipamento próprio só pode ser alterado pelo diretor.';
  end if;
  return new;
end $$;
create trigger trg_aluguel_interno before insert or update on equipamentos for each row execute function fn_equip_aluguel_interno();

-- 5. operadores para quem não enxerga o cadastro de pessoal: só chapa e nome
create function operadores_lista(p_obra uuid) returns table (id uuid, chapa text, nome text)
language sql stable security definer set search_path = public as $$
  select c.id, c.chapa, c.nome from colaboradores c
  where c.obra_id = p_obra and c.situacao = 'ativo' and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip','dp')
  order by c.nome
$$;

-- 6. revisão aprovada pelo cliente fica congelada; preço do item já medido não muda
create function fn_revisao_trava() returns trigger language plpgsql security definer set search_path = public as $$
declare v_rev uuid; v_apr date;
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  if tg_table_name = 'contrato_qtd' then
    v_rev := coalesce(new.revisao_id, old.revisao_id);
    select data_aprovacao into v_apr from contrato_revisoes where id = v_rev;
    if v_apr is not null then raise exception 'Esta revisão já foi aprovada pelo cliente e não pode ser alterada. Registre a mudança numa nova revisão (RPFO).'; end if;
  elsif tg_op = 'DELETE' then
    if old.data_aprovacao is not null then raise exception 'Revisão aprovada pelo cliente não pode ser excluída.'; end if;
  elsif old.data_aprovacao is not null and (new.data_aprovacao is distinct from old.data_aprovacao or new.numero is distinct from old.numero) then
    raise exception 'A aprovação desta revisão já foi registrada e não pode ser alterada.';
  end if;
  return coalesce(new, old);
end $$;
create trigger trg_trava before insert or update or delete on contrato_qtd for each row execute function fn_revisao_trava();
create trigger trg_trava before update or delete on contrato_revisoes for each row execute function fn_revisao_trava();

create function fn_item_pi_trava() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if (new.preco_unit is distinct from old.preco_unit or new.unidade is distinct from old.unidade)
     and exists (select 1 from medicao_itens mi where mi.item_id = old.id) then
    raise exception 'Este item já tem medição: o preço inicial (PI) e a unidade não podem mais ser alterados.';
  end if;
  return new;
end $$;
create trigger trg_pi_trava before update on contrato_itens for each row execute function fn_item_pi_trava();

-- 7. o DP programa o pagamento dos salários (título da folha e guias); o resto segue com o financeiro e o diretor
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('fin_programar(jsonb, date, uuid, text)',
  'if meu_perfil() not in (''financeiro'',''diretor'') then raise exception ''Só o financeiro ou o diretor programa pagamentos.''; end if;',
  'if meu_perfil() not in (''financeiro'',''diretor'',''dp'') then raise exception ''Só o financeiro ou o diretor programa pagamentos.''; end if;
  if meu_perfil() = ''dp'' and exists (select 1 from jsonb_array_elements(p_itens) y where y->>''origem'' not in (''folha'',''guia_folha'')) then
    raise exception ''O DP programa só o pagamento da folha e das guias da folha.''; end if;');
select pg_temp._troca('fin_titulos(uuid)', 'meu_perfil() in (''financeiro'',''diretor'')',
  '(meu_perfil() in (''financeiro'',''diretor'') or (meu_perfil() = ''dp'' and b.origem in (''folha'',''guia_folha'')))');
create policy sel_dp on fin_contas for select to authenticated using (meu_perfil() = 'dp');

revoke execute on function operadores_lista(uuid) from public, anon;
grant execute on function operadores_lista(uuid) to authenticated;
revoke execute on function fn_equip_aluguel_interno(), fn_revisao_trava(), fn_item_pi_trava() from public, anon, authenticated;
