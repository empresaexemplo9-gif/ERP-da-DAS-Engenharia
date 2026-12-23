-- Funcionalidades necessárias, seção 7: combustível.
-- Abastecimento por equipamento com placa, medidor, encerrante da bomba, responsável e foto; consumo entre abastecimentos com alerta que não bloqueia;
-- tanques com entradas, saídas e saldo no período; histórico de preço, litros e valor por combustível.
-- Modelos: ficha "Controle de abastecimento" (melosa) e aba "Ap Combustível" da planilha de apontamentos e indicadores.

-- ───────────── 7.2 o abastecimento ganha os campos da ficha de campo ─────────────
alter table equip_apontamentos
  add column encerrante_ini numeric check (encerrante_ini >= 0),
  add column encerrante_fim numeric check (encerrante_fim >= 0),
  add column abast_hora text check (abast_hora is null or abast_hora ~ '^\d{2}:\d{2}$'),
  add column abast_resp text,
  add column comb_insumo_id uuid references insumos(id);
alter table equip_apontamentos add constraint equip_apontamentos_encerrante check (encerrante_fim is null or encerrante_ini is null or encerrante_fim >= encerrante_ini);
create index ix_equip_apontamentos_comb_insumo_id_fkey on equip_apontamentos (comb_insumo_id);
comment on column equip_apontamentos.encerrante_ini is 'Leitura do encerrante da bomba (tanque ou comboio) antes do abastecimento';
comment on column equip_apontamentos.comb_insumo_id is 'Combustível abastecido; com tanque informado, é sempre o combustível do tanque';

create function fn_apont_comb() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.deposito_id is not null then select d.insumo_id into new.comb_insumo_id from depositos d where d.id = new.deposito_id; end if;
  if new.comb_insumo_id is not null and not exists (select 1 from insumos s where s.id = new.comb_insumo_id and s.combustivel) then
    raise exception 'O insumo escolhido não está marcado como combustível no cadastro.'; end if;
  new.abast_resp := nullif(trim(coalesce(new.abast_resp, '')), '');
  return new;
end $$;
create trigger trg_0comb before insert or update of deposito_id, comb_insumo_id, abast_resp on equip_apontamentos for each row execute function fn_apont_comb();
update equip_apontamentos a set comb_insumo_id = d.insumo_id from depositos d where d.id = a.deposito_id and a.comb_insumo_id is null and d.insumo_id is not null;

-- foto do abastecimento (bomba, medidor do equipamento ou cupom do posto)
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao','producao','terc_contrato','equip_contrato','obra_contrato','entrada_ticket','abastecimento'));
drop policy sel on anexos_doc; drop policy ins on anexos_doc;
create policy sel on anexos_doc for select to authenticated using (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller','financeiro') or (eh('adm_equip') and tipo in ('equip_contrato','abastecimento'))
  or (eh('adm','adm_equip') and tipo = 'entrada_ticket')));
create policy ins on anexos_doc for insert to authenticated with check (
  acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao') or (eh('adm_equip') and tipo in ('equip_contrato','abastecimento')) or (eh('adm','adm_equip') and tipo = 'entrada_ticket')) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = ref_id and p.obra_id = anexos_doc.obra_id)
            when 'producao' then ref_id = obra_id
            when 'obra_contrato' then ref_id = obra_id
            when 'terc_contrato' then exists (select 1 from terc_contratos c where c.id = ref_id and c.obra_id = anexos_doc.obra_id)
            when 'equip_contrato' then exists (select 1 from equipamentos e where e.id = ref_id and e.obra_id = anexos_doc.obra_id)
            when 'entrada_ticket' then exists (select 1 from entradas_material t where t.id = ref_id and t.obra_id = anexos_doc.obra_id)
            when 'abastecimento' then exists (select 1 from equip_apontamentos a where a.id = ref_id and a.obra_id = anexos_doc.obra_id)
            else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);

-- ───────────── 7.3 consumo entre abastecimentos ─────────────
-- Consumo = litros deste abastecimento ÷ uso do equipamento desde o abastecimento anterior (horímetro: L/h; odômetro: km/L).
-- Fora do padrão: pior que a referência do cadastro além do desvio aceito pela obra (obras.consumo_desvio_pct).
create function abast_calc(p_id uuid)
returns table (medidor numeric, medidor_ant numeric, data_ant date, uso numeric, consumo numeric, unidade text, referencia numeric, limite numeric, situacao text)
language sql stable security definer set search_path = public as $$
  with a as (select x.id, x.equipamento_id, x.data, x.litros, coalesce(x.medidor_abast, x.medidor_fim) med, e.medidor tipo_med, nullif(e.consumo_padrao, 0) ref, coalesce(o.consumo_desvio_pct, 10) / 100.0 tol
             from equip_apontamentos x join equipamentos e on e.id = x.equipamento_id join obras o on o.id = x.obra_id where x.id = p_id and x.litros > 0),
       p as (select coalesce(y.medidor_abast, y.medidor_fim) med, y.data from a join equip_apontamentos y on y.equipamento_id = a.equipamento_id
             where y.litros > 0 and y.id <> a.id and coalesce(y.medidor_abast, y.medidor_fim) is not null
               and (y.data < a.data or (y.data = a.data and a.med is not null and coalesce(y.medidor_abast, y.medidor_fim) < a.med))
             order by y.data desc, 1 desc limit 1)
  select a.med, p.med, p.data, a.med - p.med,
         case when a.med - p.med > 0 then case when a.tipo_med = 'odometro' then round((a.med - p.med) / a.litros, 2) else round(a.litros / (a.med - p.med), 2) end end,
         case when a.tipo_med = 'odometro' then 'km/L' else 'L/h' end, a.ref,
         case when a.tipo_med = 'odometro' then round(a.ref * (1 - a.tol), 2) else round(a.ref * (1 + a.tol), 2) end,
         case when a.med is null then 'sem_medidor' when p.med is null then 'primeiro' when a.med - p.med <= 0 then 'sem_avanco' when a.ref is null then 'sem_referencia'
              when a.tipo_med = 'odometro' and (a.med - p.med) / a.litros < a.ref * (1 - a.tol) then 'fora'
              when a.tipo_med is distinct from 'odometro' and a.litros / (a.med - p.med) > a.ref * (1 + a.tol) then 'fora'
              else 'ok' end
  from a left join p on true
$$;
revoke all on function abast_calc(uuid) from public, anon, authenticated;

-- preço médio do litro do combustível nas compras dos 90 dias anteriores (sem insumo: qualquer combustível)
create function comb_preco(p_obra uuid, p_insumo uuid, p_data date) returns numeric
language sql stable security definer set search_path = public as $$
  select round(sum(i.quantidade * i.valor_unit) / nullif(sum(i.quantidade * coalesce(s.fator_conversao, 1)), 0), 4)
  from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
  where s.combustivel and (p_insumo is null or s.id = p_insumo) and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_data - 90 and p_data
$$;
revoke all on function comb_preco(uuid, uuid, date) from public, anon, authenticated;

-- aviso de consumo fora do padrão: avisa o engenheiro, o controller e o administrativo de equipamentos, sem impedir o lançamento
create function fn_abast_alerta() returns trigger language plpgsql security definer set search_path = public as $$
declare c record; cod text;
begin
  if coalesce(new.litros, 0) <= 0 then return new; end if;
  if tg_op = 'UPDATE' and new.litros is not distinct from old.litros and new.medidor_abast is not distinct from old.medidor_abast and new.medidor_fim is not distinct from old.medidor_fim
     and new.equipamento_id = old.equipamento_id and new.data = old.data then return new; end if;
  select * into c from abast_calc(new.id);
  if c.situacao = 'fora' then
    select e.codigo || coalesce(' · ' || nullif(e.placa, ''), '') into cod from equipamentos e where e.id = new.equipamento_id;
    perform notificar(p, null, new.obra_id, 'Consumo fora do padrão: ' || cod,
      'Abastecimento de ' || to_char(new.data, 'DD/MM') || ': ' || replace(c.consumo::text, '.', ',') || ' ' || c.unidade || ' (referência ' || replace(c.referencia::text, '.', ',') || ', limite ' || replace(c.limite::text, '.', ',') || '). O lançamento foi gravado; confira a leitura do medidor e os litros.', 'equipamentos')
    from unnest(array['engenheiro','controller','adm_equip']::perfil_t[]) p;
  end if;
  return new;
end $$;
create trigger trg_abast_alerta after insert or update of litros, medidor_abast, medidor_fim, equipamento_id, data on equip_apontamentos for each row execute function fn_abast_alerta();

-- lista dos abastecimentos do período, com consumo, conferência do encerrante, preço e fotos
create function abastecimentos(p_obra uuid, p_ini date, p_fim date)
returns table (id uuid, data date, hora text, equipamento_id uuid, codigo text, placa text, descricao text, servico text, origem text, deposito_id uuid, tanque text, comb_insumo_id uuid, combustivel text, litros numeric,
  medidor numeric, medidor_ant numeric, data_ant date, uso numeric, consumo numeric, unidade text, referencia numeric, limite numeric, situacao text,
  encerrante_ini numeric, encerrante_fim numeric, enc_situacao text, preco numeric, valor numeric, responsavel text, operador_id uuid, operador text, obs text, fotos int, fechado boolean)
language sql stable security definer set search_path = public as $$
  select a.id, a.data, a.abast_hora, a.equipamento_id, e.codigo, e.placa, e.descricao, a.servico, coalesce(a.abast_origem, case when a.deposito_id is not null then 'tanque' end), a.deposito_id, d.nome,
         a.comb_insumo_id, coalesce(s.descricao, nullif(trim(k.produto), '')), a.litros,
         c.medidor, c.medidor_ant, c.data_ant, c.uso, c.consumo, c.unidade, c.referencia, c.limite, c.situacao,
         a.encerrante_ini, a.encerrante_fim,
         case when a.encerrante_ini is null or a.encerrante_fim is null then null
              when abs(a.encerrante_fim - a.encerrante_ini - a.litros) > 0.5 then 'difere'
              when ant.fim is not null and abs(a.encerrante_ini - ant.fim) > 0.5 then 'salto' else 'ok' end,
         pr.preco, round(coalesce(k.valor, a.litros * pr.preco), 2), a.abast_resp, a.operador_id, col.nome, a.obs,
         (select count(*)::int from anexos_doc x where x.tipo = 'abastecimento' and x.ref_id = a.id), mes_fechado(a.obra_id, a.data)
  from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id
  left join depositos d on d.id = a.deposito_id left join insumos s on s.id = a.comb_insumo_id left join colaboradores col on col.id = a.operador_id
  left join lateral (select k.produto, k.valor from comb_cartao k where k.apontamento_id = a.id limit 1) k on true
  left join lateral (select * from abast_calc(a.id)) c on true
  left join lateral (select case when k.valor is not null and a.litros > 0 then round(k.valor / a.litros, 4) else comb_preco(a.obra_id, a.comb_insumo_id, a.data) end preco) pr on true
  -- leitura final anterior da mesma bomba: se a inicial de agora não continua dela, saiu combustível sem lançamento
  left join lateral (select y.encerrante_fim fim from equip_apontamentos y where y.deposito_id = a.deposito_id and y.encerrante_fim is not null and y.id <> a.id
                       and (y.data < a.data or (y.data = a.data and y.encerrante_fim <= a.encerrante_ini)) order by y.data desc, y.encerrante_fim desc limit 1) ant on a.deposito_id is not null and a.encerrante_ini is not null
  where a.obra_id = p_obra and a.data between p_ini and p_fim and a.litros > 0
    and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
  order by a.data desc, c.medidor desc nulls last, a.id
$$;
revoke all on function abastecimentos(uuid, date, date) from public, anon; grant execute on function abastecimentos(uuid, date, date) to authenticated;

-- conferência de um abastecimento recém-lançado: a tela mostra o aviso sem impedir a gravação
create function abast_conferir(p_id uuid)
returns table (medidor numeric, medidor_ant numeric, data_ant date, uso numeric, consumo numeric, unidade text, referencia numeric, limite numeric, situacao text)
language sql stable security definer set search_path = public as $$
  select c.* from equip_apontamentos a, abast_calc(a.id) c where a.id = p_id and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(a.obra_id)
$$;
revoke all on function abast_conferir(uuid) from public, anon; grant execute on function abast_conferir(uuid) to authenticated;

-- ───────────── 7.1 tanques: entradas, saídas e saldo no período ─────────────
create function tanques_resumo(p_obra uuid, p_ini date, p_fim date)
returns table (deposito_id uuid, tanque text, combustivel text, unidade text, saldo_ini numeric, entradas numeric, abastecimentos numeric, outras numeric, saldo_fim numeric, minimo numeric, ultimo date)
language sql stable security definer set search_path = public as $$
  select d.id, d.nome, s.descricao, coalesce(s.unidade_consumo, s.unidade),
         coalesce(sum(m.quantidade) filter (where m.data < p_ini), 0),
         coalesce(sum(m.quantidade) filter (where m.data between p_ini and p_fim and m.origem in ('compra','ticket')), 0),
         coalesce(-sum(m.quantidade) filter (where m.data between p_ini and p_fim and m.origem = 'abastecimento'), 0),
         coalesce(sum(m.quantidade) filter (where m.data between p_ini and p_fim and m.origem not in ('compra','ticket','abastecimento')), 0),
         coalesce(sum(m.quantidade) filter (where m.data <= p_fim), 0), d.minimo, max(m.data) filter (where m.data <= p_fim)
  from depositos d join insumos s on s.id = d.insumo_id
  left join est_movimentos() m on m.deposito_id = d.id and m.insumo_id = d.insumo_id
  where d.obra_id = p_obra and d.ativo and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
  group by d.id, d.nome, s.descricao, s.unidade_consumo, s.unidade, d.minimo
  order by d.nome
$$;
revoke all on function tanques_resumo(uuid, date, date) from public, anon; grant execute on function tanques_resumo(uuid, date, date) to authenticated;

-- ───────────── 7.4 histórico de preço, litros e valor por combustível ─────────────
-- cada compra de combustível (nota para o tanque ou transação do cartão), com a variação do preço sobre a compra anterior do mesmo combustível
create function combustivel_compras(p_obra uuid, p_ini date, p_fim date)
returns table (data date, combustivel text, origem text, fornecedor text, documento text, litros numeric, preco numeric, valor numeric, preco_ant numeric, variacao_pct numeric)
language sql stable security definer set search_path = public as $$
  with t as (
    select c.data_emissao data, s.descricao combustivel, 'nota'::text origem, f.razao fornecedor, c.tipo_doc || ' ' || c.numero documento,
           round(i.quantidade * coalesce(s.fator_conversao, 1), 2) litros, round(i.quantidade * i.valor_unit, 2) valor
    from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id left join fornecedores f on f.id = c.fornecedor_id
    where s.combustivel and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and i.quantidade > 0
    union all
    select k.data, coalesce(nullif(trim(k.produto), ''), 'Produto não informado'), 'cartao', k.posto, k.cupom, k.litros, k.valor
    from comb_cartao k where k.obra_id = p_obra and k.litros > 0),
  u as (select t.*, round(t.valor / nullif(t.litros, 0), 4) preco from t),
  v as (select u.*, lag(u.preco) over (partition by u.combustivel order by u.data, u.documento) preco_ant from u)
  select v.data, v.combustivel, v.origem, v.fornecedor, v.documento, v.litros, v.preco, v.valor, v.preco_ant, round((v.preco / nullif(v.preco_ant, 0) - 1) * 100, 1)
  from v where v.data between p_ini and p_fim and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
  order by v.data desc, v.combustivel
$$;
revoke all on function combustivel_compras(uuid, date, date) from public, anon; grant execute on function combustivel_compras(uuid, date, date) to authenticated;

-- por mês e por combustível: comprado (litros, valor, preço médio, menor e maior) e abastecido nos equipamentos
create function combustivel_historico(p_obra uuid, p_ini date, p_fim date)
returns table (mes date, combustivel text, compras int, comprado_l numeric, comprado_valor numeric, preco_medio numeric, preco_min numeric, preco_max numeric, abastecimentos int, abastecido_l numeric, abastecido_valor numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', x.data)::date mes, x.combustivel, count(*)::int n, sum(x.litros) l, sum(x.valor) v, min(x.preco) pmin, max(x.preco) pmax
             from combustivel_compras(p_obra, p_ini, p_fim) x group by 1, 2),
       a as (select date_trunc('month', x.data)::date mes, coalesce(x.combustivel, 'Combustível não informado') combustivel, count(*)::int n, sum(x.litros) l, sum(x.valor) v
             from abastecimentos(p_obra, p_ini, p_fim) x group by 1, 2)
  select coalesce(c.mes, a.mes), coalesce(c.combustivel, a.combustivel), coalesce(c.n, 0), coalesce(c.l, 0), coalesce(c.v, 0), round(c.v / nullif(c.l, 0), 4), c.pmin, c.pmax,
         coalesce(a.n, 0), coalesce(a.l, 0), a.v
  from c full join a on a.mes = c.mes and a.combustivel = c.combustivel
  order by 1 desc, 2
$$;
revoke all on function combustivel_historico(uuid, date, date) from public, anon; grant execute on function combustivel_historico(uuid, date, date) to authenticated;
