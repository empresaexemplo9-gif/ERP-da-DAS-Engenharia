-- Equipamentos: peças da compra somadas na ocorrência, diesel comprado direto para o equipamento no consumo,
-- cartão combustível com serviço e lançamento no apontamento, e consumo planejado por equipamento.

-- 1. diesel comprado direto para o equipamento conta como diesel (litros e valor), não como manutenção
create or replace function equip_custos(p_obra uuid, p_ini date, p_fim date) returns table (equipamento_id uuid, horas numeric, paradas numeric, disposicao numeric, disponibilidade numeric,
  litros numeric, lubrificante numeric, preco_litro numeric, custo_diesel numeric, custo_manutencao numeric, custo_lubrificante numeric)
language sql stable security definer set search_path = public as $$
  with a as (select equipamento_id, sum(horas_trab) h, sum(horas_paradas) p, sum(horas_disposicao) d, sum(litros) l, sum(lubrificante_l) lub
             from equip_apontamentos where obra_id = p_obra and data between p_ini and p_fim group by 1),
       pr as (select sum(i.quantidade * i.valor_unit) / nullif(sum(i.quantidade), 0) v
              from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
              where s.combustivel and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_fim - 90 and p_fim),
       m as (select i.equipamento_id, sum(i.valor_total) filter (where not coalesce(s.combustivel, false)) v,
                    sum(i.quantidade * coalesce(s.fator_conversao, 1)) filter (where s.combustivel) ld, sum(i.valor_total) filter (where s.combustivel) vd
             from compra_itens i join compras c on c.id = i.compra_id left join insumos s on s.id = i.insumo_id
             where i.equipamento_id is not null and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim group by 1)
  select coalesce(a.equipamento_id, m.equipamento_id), coalesce(a.h, 0), coalesce(a.p, 0), coalesce(a.d, 0),
         case when coalesce(a.h, 0) + coalesce(a.d, 0) + coalesce(a.p, 0) > 0 then round((a.h + a.d) / (a.h + a.d + a.p) * 100, 1) end,
         coalesce(a.l, 0) + coalesce(m.ld, 0), coalesce(a.lub, 0), round(pr.v, 4), round(coalesce(a.l, 0) * pr.v, 2) + coalesce(m.vd, 0), coalesce(m.v, 0),
         round(coalesce(a.lub, 0) * (select o.lubrificante_preco from obras o where o.id = p_obra), 2)
  from a full join m on m.equipamento_id = a.equipamento_id cross join pr
  where meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
$$;

-- 2. peças e serviços comprados para cada ocorrência
create function ocorrencia_custos(p_obra uuid) returns table (ocorrencia_id uuid, itens int, valor numeric, descricao text)
language sql stable security definer set search_path = public as $$
  select i.ocorrencia_id, count(*)::int, sum(i.valor_total), string_agg(i.descricao || ' (' || c.tipo_doc || ' ' || c.numero || ')', '; ' order by c.data_emissao)
  from compra_itens i join compras c on c.id = i.compra_id
  where i.ocorrencia_id is not null and c.obra_id = p_obra and c.status not in ('rascunho','cancelada')
    and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
  group by 1
$$;

-- 3. cartão combustível: serviço da transação e lançamento no apontamento do equipamento (entra no consumo sem redigitar)
alter table comb_cartao add column servico text references servicos(codigo), add column apontamento_id uuid references equip_apontamentos(id) on delete set null;
create function comb_para_apontamento(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare t comb_cartao; e equipamentos; v_serv text; aid uuid;
begin
  select * into t from comb_cartao where id = p_id for update;
  if not found or not acesso_obra(t.obra_id) or meu_perfil() not in ('diretor','engenheiro','adm_equip') then raise exception 'Transação não encontrada.'; end if;
  if t.apontamento_id is not null then raise exception 'Esta transação já foi lançada no apontamento.'; end if;
  if t.equipamento_id is null then raise exception 'Atribua o equipamento à transação antes de lançar.'; end if;
  select * into e from equipamentos where id = t.equipamento_id;
  v_serv := coalesce(t.servico, e.servico);
  if v_serv is null then raise exception 'Informe o serviço da transação (o equipamento não tem serviço no cadastro).'; end if;
  insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas, litros, abast_origem, medidor_abast, obs)
  values (t.obra_id, t.equipamento_id, t.data, v_serv, 0, 0, t.litros, 'cartao', t.medidor, 'Cartão combustível' || coalesce(' · ' || t.posto, '') || coalesce(' · cupom ' || t.cupom, ''))
  returning id into aid;
  update comb_cartao set apontamento_id = aid, servico = v_serv where id = p_id;
  return aid;
end $$;

-- 4. consumo planejado (L/h) de cada equipamento, pelas linhas do plano aprovado ligadas a ele
create function equip_consumo_plano(p_obra uuid, p_ano int) returns table (equipamento_id uuid, consumo_lh numeric, horas_dia numeric)
language sql stable security definer set search_path = public as $$
  select v.equipamento_id, max(r.consumo_lh), max(r.coef)
  from planejamentos p join plan_servicos s on s.plan_id = p.id join plan_recursos r on r.plan_servico_id = s.id join plan_recurso_vinculo v on v.plan_recurso_id = r.id
  where p.obra_id = p_obra and p.ano = p_ano and p.status = 'aprovado' and v.equipamento_id is not null and r.tipo = 'equipamento'
    and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
  group by 1
$$;

revoke execute on function ocorrencia_custos(uuid), comb_para_apontamento(uuid), equip_consumo_plano(uuid, int) from public, anon;
grant execute on function ocorrencia_custos(uuid), comb_para_apontamento(uuid), equip_consumo_plano(uuid, int) to authenticated;

-- o relatório por equipamento e serviço segue a mesma regra do diesel comprado direto
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('equip_custos_servico(uuid, date, date)',
  'sum(i.valor_total) v from compra_itens i join compras c on c.id = i.compra_id
        where i.equipamento_id is not null',
  'sum(i.valor_total) filter (where not coalesce(si.combustivel, false)) v, sum(i.quantidade * coalesce(si.fator_conversao, 1)) filter (where si.combustivel) ld, sum(i.valor_total) filter (where si.combustivel) vd
        from compra_itens i join compras c on c.id = i.compra_id left join insumos si on si.id = i.insumo_id
        where i.equipamento_id is not null');
select pg_temp._troca('equip_custos_servico(uuid, date, date)',
  'coalesce(a.l, 0), round(coalesce(a.l, 0) * pr.v, 2), coalesce(a.lub, 0),',
  'coalesce(a.l, 0) + coalesce(m.ld, 0), round(coalesce(a.l, 0) * pr.v, 2) + coalesce(m.vd, 0), coalesce(a.lub, 0),');
