-- Revisão 4: planejamento, produção, fichas do apontador, medição do cliente, contrato e terceiros.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- unidade sem acento, sinal nem caixa: "m³·km", "M3.km" e "m3 km" viram "m3km"
create function un_norm(u text) returns text language sql immutable set search_path = public as $$
  select regexp_replace(translate(lower(coalesce(u, '')), '²³', '23'), '[^a-z0-9]', '', 'g')
$$;
revoke all on function un_norm(text) from public, anon;
grant execute on function un_norm(text) to authenticated;

-- 1. sugestão da medição do cliente: produção até o fim da competência, sem o "executado e não medido" com mês previsto posterior,
--    menos o que já foi medido e o que está em outras prévias. Grava os itens da prévia (as permissões são as da própria tabela).
create function medicao_sugerir(p_id uuid) returns integer language plpgsql set search_path = public as $$
declare m medicoes; n int;
begin
  select * into m from medicoes where id = p_id;
  if not found then raise exception 'Medição não encontrada.'; end if;
  if m.status <> 'previa' then raise exception 'Só a prévia recebe sugestão.'; end if;
  insert into medicao_itens (medicao_id, item_id, quantidade)
  select p_id, i.id, round(greatest(0,
           coalesce((select sum(p.quantidade) from producao p where p.item_id = i.id and p.data <= (m.competencia + interval '1 month - 1 day')::date
                       and (p.mes_previsto_medicao is null or p.mes_previsto_medicao <= m.competencia)), 0)
         - coalesce((select sum(mi.quantidade) from medicao_itens mi join medicoes x on x.id = mi.medicao_id where mi.item_id = i.id and x.id <> p_id), 0)), 4)
  from contrato_itens i where i.obra_id = m.obra_id
  on conflict (medicao_id, item_id) do update set quantidade = excluded.quantidade;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function medicao_sugerir(uuid) from public, anon;
grant execute on function medicao_sugerir(uuid) to authenticated;

-- 2. faturamento do plano na mesma ordem de arredondamento da medição: preço reajustado com 2 casas, total do item truncado, deságio sobre a soma
select pg_temp._troca('plan_faturamento(uuid, text)'::regprocedure,
  'coalesce(sum(trunc(i.saldo_a_medir * round(round(i.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2), 2)), 0) into v',
  'coalesce(round(sum(trunc(i.saldo_a_medir * round(i.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2), 2)) * (1 - o.desagio_pct / 100), 2), 0) into v');
select pg_temp._troca('plan_faturamento(uuid, text)'::regprocedure,
  'max(round(round(ci.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2)), max(lower(ci.unidade))',
  'max(round(ci.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2)), max(lower(ci.unidade))');
select pg_temp._troca('plan_faturamento(uuid, text)'::regprocedure, 'v := trunc(s.quantidade * pr, 2);', 'v := round(trunc(s.quantidade * pr, 2) * (1 - o.desagio_pct / 100), 2);');
-- o preço com deságio não é mais arredondado ao centavo (o deságio incide sobre o total)
create or replace function plan_precos_itens(p_plan uuid) returns table(item_id uuid, preco numeric) language sql stable security definer set search_path = public as $$
  select ci.id, round(ci.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100)
  from planejamentos pl join obras o on o.id = pl.obra_id join contrato_itens ci on ci.obra_id = pl.obra_id
  where pl.id = p_plan and acesso_obra(pl.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

-- 11. a simulação de reequilíbrio aplica o deságio, como a medição
create or replace function reequilibrio_simular(p_obra uuid, p_data date)
returns table(item_id uuid, codigo text, descricao text, unidade text, grupo text, saldo numeric, preco numeric, fator_atual numeric, fator_novo numeric, valor_atual numeric, valor_novo numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  select i.item_id, i.codigo, i.descricao, i.unidade, ci.grupo_reajuste, i.saldo_a_medir, i.preco_unit, fa.f, fn.f, va.v, vn.v, vn.v - va.v
  from v_saldo_itens i join contrato_itens ci on ci.id = i.item_id join obras o on o.id = i.obra_id
  cross join lateral (select coalesce(reajuste_fator(p_obra, ci.grupo_reajuste, current_date), 1) f) fa
  cross join lateral (select coalesce(reajuste_fator(p_obra, ci.grupo_reajuste, p_data), 1) f) fn
  cross join lateral (select round(trunc(i.saldo_a_medir * round(i.preco_unit * fa.f, 2), 2) * (1 - o.desagio_pct / 100), 2) v) va
  cross join lateral (select round(trunc(i.saldo_a_medir * round(i.preco_unit * fn.f, 2), 2) * (1 - o.desagio_pct / 100), 2) v) vn
  where i.obra_id = p_obra and i.saldo_a_medir > 0 and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  order by i.codigo
$$;

-- 6. medição acima do saldo da revisão vigente: regra medicao_acima_saldo = 'avisa' (padrão, a tela pede confirmação) ou 'bloqueia'
select pg_temp._troca('medicao_aprovar(uuid, text, date)'::regprocedure, 'declare m medicoes;', 'declare m medicoes; v_ac text;');
select pg_temp._troca('medicao_aprovar(uuid, text, date)'::regprocedure, 'raise exception ''Mês fechado.''; end if;',
  'raise exception ''Mês fechado.''; end if;
  if regra_t(''medicao_acima_saldo'', ''avisa'', m.obra_id) = ''bloqueia'' then
    select string_agg(s.codigo, '', '' order by s.codigo) into v_ac from medicao_itens mi join v_saldo_itens s on s.item_id = mi.item_id
    where mi.medicao_id = p_id and mi.quantidade > 0 and s.medido + mi.quantidade > s.qtd_contrato;
    if v_ac is not null then raise exception ''A medição passa do saldo da revisão vigente do contrato nos itens: %. Ajuste a quantidade ou registre a nova revisão (RPFO).'', v_ac; end if;
  end if;');

-- 4. ficha: a unidade lançada tem de ser a do item do contrato
create or replace function ficha_conferir(p_id uuid, p_qtd numeric, p_unidade text, p_obs text default null) returns uuid language plpgsql security definer set search_path = public as $$
declare f fichas; pid uuid; v_un text;
begin
  select * into f from fichas where id = p_id for update;
  if not found or not acesso_obra(f.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Ficha não encontrada.'; end if;
  if f.conferida then raise exception 'Ficha já conferida.'; end if;
  if not exists (select 1 from ficha_linhas where ficha_id = p_id) then raise exception 'A ficha não tem nenhuma linha digitada.'; end if;
  if mes_fechado(f.obra_id, f.data) then raise exception 'Mês fechado: a produção desta data não pode mais ser lançada.'; end if;
  if coalesce(p_qtd, 0) > 0 then
    if f.item_id is not null then
      select unidade into v_un from contrato_itens where id = f.item_id;
      if un_norm(v_un) <> un_norm(p_unidade) then
        raise exception 'A ficha lança em % e o item do contrato é medido em %. Escolha um item da mesma unidade ou deixe a ficha sem item.', p_unidade, v_un; end if;
    end if;
    insert into producao (obra_id, data, servico, item_id, frente, quantidade, unidade, conferido, obs)
    values (f.obra_id, f.data, f.servico, f.item_id, f.frente, p_qtd, coalesce(nullif(trim(p_unidade), ''), 'un'), meu_perfil() in ('engenheiro','diretor'), coalesce(p_obs, 'Ficha do apontador: ' || f.tipo))
    returning id into pid;
  end if;
  perform set_config('app.rpc', '1', true);
  update fichas set conferida = true, conferida_por = meu_nome(), conferida_em = now(), producao_id = pid where id = p_id;
  perform set_config('app.rpc', '', true);
  return pid;
end $$;

-- 12. liberação de frente registrada pela ficha de topografia conferida
alter table frente_liberacoes add column ficha_id uuid references fichas(id) on delete cascade;
create index ix_frente_liberacoes_ficha_id_fkey on frente_liberacoes (ficha_id);

-- ficha de viagens com item em m³·km ou t·km lança o momento de transporte; ficha de topografia gera as liberações
create or replace function ficha_conferir_ext(p_id uuid, p_qtd numeric, p_unidade text, p_obs text, p_extra jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pid uuid; f fichas; x record; v_un text; v_q numeric := p_qtd; v_u text := p_unidade;
begin
  select * into f from fichas where id = p_id;
  if f.tipo = 'viagens' and f.item_id is not null and coalesce((p_extra->>'momento')::numeric, 0) > 0 then
    select unidade into v_un from contrato_itens where id = f.item_id;
    if un_norm(v_un) in ('m3km', 'tkm') then v_q := (p_extra->>'momento')::numeric; v_u := v_un; end if;
  end if;
  pid := ficha_conferir(p_id, v_q, v_u, p_obs);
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
  if f.tipo = 'topografia' then
    insert into frente_liberacoes (obra_id, servico, frente, estaca_ini, estaca_fim, data, obs, ficha_id)
    select f.obra_id, f.servico, f.frente, nullif(replace(l.dados->>'estaca_ini', ',', '.'), '')::numeric, nullif(replace(l.dados->>'estaca_fim', ',', '.'), '')::numeric, f.data,
           'Ficha de topografia: ' || trim(l.dados->>'liberado'), p_id
    from ficha_linhas l where l.ficha_id = p_id and coalesce(trim(l.dados->>'liberado'), '') <> '' order by l.ordem;
  end if;
  return pid;
end $$;
select pg_temp._troca('ficha_reabrir(uuid)'::regprocedure, 'delete from equip_apontamentos where ficha_id = p_id;',
  'delete from equip_apontamentos where ficha_id = p_id; delete from frente_liberacoes where ficha_id = p_id;');

-- 7. produção lançada por ficha conferida só muda reabrindo a conferência da ficha
create function fn_producao_ficha_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if exists (select 1 from fichas f where f.producao_id = old.id)
     and (tg_op = 'DELETE' or new.quantidade is distinct from old.quantidade or new.unidade is distinct from old.unidade or new.item_id is distinct from old.item_id
          or new.servico is distinct from old.servico or new.data is distinct from old.data or new.obra_id is distinct from old.obra_id) then
    raise exception 'Este lançamento veio de uma ficha do apontador conferida. Reabra a conferência da ficha para corrigir.'; end if;
  return coalesce(new, old);
end $$;
revoke all on function fn_producao_ficha_guard() from public, anon, authenticated;
create trigger trg_ficha_guard before update or delete on producao for each row execute function fn_producao_ficha_guard();

-- 8. plano pelo saldo: serviço com saldo no contrato em outra unidade fica com a quantidade anterior e é listado na observação do plano
select pg_temp._troca('plan_do_saldo(uuid, integer)'::regprocedure, 'nrid uuid; q numeric;', 'nrid uuid; q numeric; nc text[] := ''{}'';');
select pg_temp._troca('plan_do_saldo(uuid, integer)'::regprocedure, 'and q <= 0 then continue; end if;',
  'and q <= 0 then
      if exists (select 1 from v_saldo_itens i where i.obra_id = p_obra and i.servico = s.servico and i.saldo_a_medir > 0) then nc := nc || s.servico; else continue; end if;
    end if;');
select pg_temp._troca('plan_do_saldo(uuid, integer)'::regprocedure, 'return nid;',
  'if cardinality(nc) > 0 then
    update planejamentos set obs = obs || '' Mantidos com a quantidade do plano anterior (unidade diferente da do contrato): '' || array_to_string(nc, '', '') || ''.'' where id = nid;
  end if;
  return nid;');

-- 9. a cópia leva a data de início do cronograma
select pg_temp._troca('plan_duplicar(uuid, text)'::regprocedure, 'faturamento, mes_inicio, ordem)', 'faturamento, mes_inicio, ordem, inicio)');
select pg_temp._troca('plan_duplicar(uuid, text)'::regprocedure, 's.mes_inicio, s.ordem)', 's.mes_inicio, s.ordem, s.inicio)');

-- 10. a distribuição mensal fecha em 100%: o último mês recebe a diferença do arredondamento
select pg_temp._troca('plan_distribuir(uuid)'::regprocedure, 'n := n + 1;',
  'if resto <= 0.0001 then
      update plan_dist d2 set pct_custo = d2.pct_custo + 100 - t.sc, pct_fat = d2.pct_fat + 100 - t.sc
      from (select sum(pct_custo) sc, max(mes) mm from plan_dist where plan_servico_id = s.id) t where d2.plan_servico_id = s.id and d2.mes = t.mm;
    end if;
    n := n + 1;');

-- medição de terceiro: as quantidades são trocadas numa transação só (as permissões são as das tabelas)
create function terc_medicao_gravar(p_medicao uuid, p_itens jsonb) returns void language plpgsql set search_path = public as $$
begin
  if not exists (select 1 from terc_medicoes where id = p_medicao) then raise exception 'Medição não encontrada.'; end if;
  delete from terc_medicao_itens where medicao_id = p_medicao;
  insert into terc_medicao_itens (medicao_id, item_id, quantidade)
  select p_medicao, a.item_id, a.quantidade from jsonb_to_recordset(coalesce(p_itens, '[]')) a(item_id uuid, quantidade numeric) where a.quantidade > 0;
end $$;
revoke all on function terc_medicao_gravar(uuid, jsonb) from public, anon;
grant execute on function terc_medicao_gravar(uuid, jsonb) to authenticated;
