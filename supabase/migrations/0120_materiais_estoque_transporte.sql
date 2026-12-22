-- Funcionalidades necessárias, seção 3: materiais, estoque e transporte.
-- Entrada por ticket (a nota vem no fechamento), caminhão na entrada, transporte do fornecedor × contratado pela obra,
-- distância e valor de cada viagem, previsto × comprado e aviso de produção sem baixa de material.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 3.2 e 3.3 na nota: caminhão e quem fez o transporte (em branco = como era antes)
alter table compras add column placa text, add column transporte text check (transporte in ('fornecedor','obra'));
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)'::regprocedure,
  $a$insert into compras (obra_id, fornecedor_id, tipo_doc, numero, serie, data_emissao, obs, competencia)$a$,
  $a$insert into compras (obra_id, fornecedor_id, tipo_doc, numero, serie, data_emissao, obs, competencia, placa, transporte)$a$);
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)'::regprocedure,
  $a$date_trunc('month', nullif(p_cab->>'competencia', '')::date)::date) returning id into v;$a$,
  $a$date_trunc('month', nullif(p_cab->>'competencia', '')::date)::date, nullif(upper(trim(p_cab->>'placa')), ''), nullif(p_cab->>'transporte', '')) returning id into v;$a$);
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)'::regprocedure,
  $a$competencia = date_trunc('month', nullif(p_cab->>'competencia', '')::date)::date where id = v;$a$,
  $a$competencia = date_trunc('month', nullif(p_cab->>'competencia', '')::date)::date, placa = nullif(upper(trim(p_cab->>'placa')), ''), transporte = nullif(p_cab->>'transporte', '') where id = v;$a$);

-- 3.6 distância de transporte: fornecedor até o trecho + percurso no trecho (diferença de estacas × comprimento da estaca) + afastamento do depósito.
-- Sem o cadastro do material no fornecedor, vale a rota de frete fornecedor → depósito.
create function viagem_distancia_calc(p_obra uuid, p_fornecedor uuid, p_insumo uuid, p_deposito uuid, p_data date)
returns table (forn_km numeric, trecho_km numeric, afast_km numeric, total_km numeric, preco_km numeric, origem text)
language sql stable security definer set search_path = public as $$
  with fm as (select m.distancia_km, m.estaca_acesso, m.preco_km from fornecedor_materiais m
              where m.obra_id = p_obra and m.fornecedor_id = p_fornecedor and m.insumo_id = p_insumo and (m.vigencia_ini is null or m.vigencia_ini <= p_data)
              order by m.vigencia_ini desc nulls last limit 1),
       loc as (select x.estaca, x.afastamento_m from (
                 select p.estaca, p.afastamento_m, 0 o, p.desde from deposito_posicoes p where p.deposito_id = p_deposito and p.desde <= p_data
                 union all select d.estaca, d.afastamento_m, 1, null from depositos d where d.id = p_deposito) x order by x.o, x.desde desc limit 1),
       rt as (select greatest(r.distancia_km, coalesce(r.dt_fixa_km, 0)) km, r.preco_km from frete_rotas r
              where r.obra_id = p_obra and r.fornecedor_id = p_fornecedor and r.deposito_id = p_deposito order by r.distancia_km desc limit 1),
       b as (select (select distancia_km from fm) fd, (select estaca_acesso from fm) fe, (select preco_km from fm) fp, (select estaca from loc) le,
                    (select afastamento_m from loc) la, (select km from rt) rk, (select preco_km from rt) rp, (select coalesce(estaca_m, 20) from obras where id = p_obra) em),
       c as (select case when b.fd is not null then b.fd else coalesce(b.rk, 0) end f,
                    case when b.fd is not null and b.fe is not null and b.le is not null then round(abs(b.le - b.fe) * b.em / 1000, 3) else 0 end t,
                    case when b.fd is not null then round(coalesce(b.la, 0) / 1000, 3) else 0 end a,
                    coalesce(b.fp, b.rp) p,
                    case when b.fd is not null then 'fornecedor' when b.rk is not null then 'rota' else 'sem cadastro' end o from b)
  select c.f, c.t, c.a, c.f + c.t + c.a, c.p, c.o from c
$$;
revoke all on function viagem_distancia_calc(uuid, uuid, uuid, uuid, date) from public, anon, authenticated;
create function viagem_distancia(p_obra uuid, p_fornecedor uuid, p_insumo uuid, p_deposito uuid, p_data date)
returns table (forn_km numeric, trecho_km numeric, afast_km numeric, total_km numeric, preco_km numeric, origem text)
language sql stable security definer set search_path = public as $$
  select * from viagem_distancia_calc(p_obra, p_fornecedor, p_insumo, p_deposito, p_data) where acesso_obra(p_obra) and not eh('pendente','dp')
$$;
revoke all on function viagem_distancia(uuid, uuid, uuid, uuid, date) from public, anon; grant execute on function viagem_distancia(uuid, uuid, uuid, uuid, date) to authenticated;

-- 3.1 entrada de material por ticket: a nota chega no fechamento e os tickets são juntados a ela
create table entradas_material (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null default hoje_br(),
  ticket text not null check (length(trim(ticket)) > 0),
  fornecedor_id uuid not null references fornecedores(id),
  insumo_id uuid not null references insumos(id),
  quantidade numeric not null check (quantidade > 0),        -- na unidade de consumo do material (t, m³, L)
  deposito_id uuid not null references depositos(id),
  servico text not null references servicos(codigo),
  placa text, veiculo_id uuid references veiculos_terceiros(id), motorista text,
  transporte text not null default 'fornecedor' check (transporte in ('fornecedor','obra')),
  transportador_id uuid references fornecedores(id),           -- quem transportou, quando contratado pela obra
  frete_modalidade text,                                       -- momento (quantidade × km), viagem, diaria ou hora, conforme o veículo
  dist_forn_km numeric, dist_trecho_km numeric, dist_afast_km numeric,
  distancia_km numeric check (distancia_km is null or distancia_km >= 0), dist_manual boolean not null default false,
  preco_km numeric check (preco_km is null or preco_km >= 0), preco_manual boolean not null default false,
  valor_frete numeric,
  compra_id uuid references compras(id) on delete set null,
  obs text, por text default meu_nome(), em timestamptz not null default now(),
  unique (obra_id, fornecedor_id, ticket)
);
create index on entradas_material (obra_id, data);
create index on entradas_material (compra_id) where compra_id is not null;
revoke all on entradas_material from anon; grant select, insert, update, delete on entradas_material to authenticated;
alter table entradas_material enable row level security;
create policy sel on entradas_material for select to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller','adm','adm_equip','financeiro'));
create policy esc on entradas_material for all to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller','adm','adm_equip'))
  with check (acesso_obra(obra_id) and eh('diretor','engenheiro','controller','adm','adm_equip'));

create function fn_entrada_material() returns trigger language plpgsql security definer set search_path = public as $$
declare d record; vt veiculos_terceiros; c compras; chave boolean;
begin
  -- juntar ou soltar da nota não recalcula nada
  if tg_op = 'UPDATE' and (to_jsonb(old) - 'compra_id') = (to_jsonb(new) - 'compra_id') then
    if new.compra_id is null then return new; end if;
  else
    if (select obra_id from depositos where id = new.deposito_id) is distinct from new.obra_id then raise exception 'O depósito não é desta obra.'; end if;
    if new.data > hoje_br() then raise exception 'A data da entrada não pode ser futura.'; end if;
    new.ticket := trim(new.ticket); new.placa := nullif(upper(trim(coalesce(new.placa, ''))), '');
    chave := tg_op = 'INSERT' or (new.fornecedor_id, new.insumo_id, new.deposito_id, new.data, new.transporte, new.placa) is distinct from (old.fornecedor_id, old.insumo_id, old.deposito_id, old.data, old.transporte, old.placa);
    -- caminhão: o cadastro de veículos de terceiros identifica o transportador e a forma de pagamento
    new.veiculo_id := null; vt := null;
    if new.placa is not null then
      select * into vt from veiculos_terceiros where placa = new.placa order by ativo desc limit 1;
      if found then
        if not vt.ativo and (tg_op = 'INSERT' or new.placa is distinct from old.placa or new.data is distinct from old.data) then
          raise exception 'O veículo % está inativo no cadastro de veículos de terceiros.', vt.placa; end if;
        new.veiculo_id := vt.id;
      end if;
    end if;
    if new.transporte = 'fornecedor' then new.transportador_id := null; new.frete_modalidade := null;
    else
      if new.veiculo_id is not null and (new.transportador_id is null or chave) then new.transportador_id := vt.fornecedor_id; end if;
      new.frete_modalidade := coalesce(case when new.veiculo_id is not null then vt.modalidade end, 'momento');
    end if;
    -- distância: digitada vale como informada; em branco volta a ser calculada
    if tg_op = 'INSERT' then new.dist_manual := new.distancia_km is not null;
    elsif new.distancia_km is null then new.dist_manual := false;
    elsif new.distancia_km is distinct from old.distancia_km then new.dist_manual := true; end if;
    select * into d from viagem_distancia_calc(new.obra_id, new.fornecedor_id, new.insumo_id, new.deposito_id, new.data);
    if new.dist_manual then new.dist_forn_km := null; new.dist_trecho_km := null; new.dist_afast_km := null;
    elsif chave or new.distancia_km is null then
      new.dist_forn_km := d.forn_km; new.dist_trecho_km := d.trecho_km; new.dist_afast_km := d.afast_km; new.distancia_km := d.total_km;
    end if;
    -- preço do frete por unidade × km: digitado vale; em branco vem do veículo, do material no fornecedor, da rota ou do transportador
    if tg_op = 'INSERT' then new.preco_manual := new.preco_km is not null;
    elsif new.preco_km is null then new.preco_manual := false;
    elsif new.preco_km is distinct from old.preco_km then new.preco_manual := true; end if;
    if not new.preco_manual and (chave or new.preco_km is null) then
      new.preco_km := case when new.transporte = 'obra' and new.frete_modalidade = 'momento' then coalesce(case when new.veiculo_id is not null and coalesce(vt.modalidade, 'momento') = 'momento' then nullif(vt.preco, 0) end,
                                                                         d.preco_km, (select f.preco_km from fornecedores f where f.id = new.transportador_id)) end;
    end if;
    -- valor da viagem: quantidade × distância × preço; veículo pago por viagem usa o preço da viagem; por diária ou hora, não há valor por viagem
    new.valor_frete := case when new.transporte <> 'obra' then null
                            when new.frete_modalidade = 'viagem' then vt.preco
                            when new.frete_modalidade in ('diaria','hora') then null
                            when new.distancia_km is not null and new.preco_km is not null then round(new.quantidade * new.distancia_km * new.preco_km, 2) end;
  end if;
  if new.compra_id is not null and (tg_op = 'INSERT' or new.compra_id is distinct from old.compra_id or new.insumo_id is distinct from old.insumo_id or new.fornecedor_id is distinct from old.fornecedor_id) then
    select * into c from compras where id = new.compra_id;
    if c.obra_id is distinct from new.obra_id or c.fornecedor_id is distinct from new.fornecedor_id then raise exception 'A nota escolhida é de outro fornecedor ou de outra obra.'; end if;
    if c.status = 'cancelada' then raise exception 'A nota escolhida está cancelada.'; end if;
    if not exists (select 1 from compra_itens i where i.compra_id = c.id and i.insumo_id = new.insumo_id) then raise exception 'A nota escolhida não tem este material.'; end if;
  end if;
  return new;
end $$;
create trigger trg_0calc before insert or update on entradas_material for each row execute function fn_entrada_material();
create trigger trg_fechado before insert or delete on entradas_material for each row execute function fn_bloqueia_fechado('data');
create trigger trg_fechado_u before update on entradas_material for each row
  when ((to_jsonb(old) - 'compra_id') is distinct from (to_jsonb(new) - 'compra_id')) execute function fn_bloqueia_fechado('data');
create trigger trg_audit after insert or update or delete on entradas_material for each row execute function fn_audit();

-- foto ou cópia do ticket
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao','producao','terc_contrato','equip_contrato','obra_contrato','entrada_ticket'));
drop policy sel on anexos_doc; drop policy ins on anexos_doc;
create policy sel on anexos_doc for select to authenticated using (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller','financeiro') or (eh('adm_equip') and tipo = 'equip_contrato')
  or (eh('adm','adm_equip') and tipo = 'entrada_ticket')));
create policy ins on anexos_doc for insert to authenticated with check (
  acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao') or (eh('adm_equip') and tipo = 'equip_contrato') or (eh('adm','adm_equip') and tipo = 'entrada_ticket')) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = ref_id and p.obra_id = anexos_doc.obra_id)
            when 'producao' then ref_id = obra_id
            when 'obra_contrato' then ref_id = obra_id
            when 'terc_contrato' then exists (select 1 from terc_contratos c where c.id = ref_id and c.obra_id = anexos_doc.obra_id)
            when 'equip_contrato' then exists (select 1 from equipamentos e where e.id = ref_id and e.obra_id = anexos_doc.obra_id)
            when 'entrada_ticket' then exists (select 1 from entradas_material t where t.id = ref_id and t.obra_id = anexos_doc.obra_id)
            else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);

-- 3.5 estoque: o ticket dá a entrada na data da entrega; a nota que recebeu tickets não entra de novo no saldo
create or replace function est_movimentos()
returns table (obra_id uuid, deposito_id uuid, insumo_id uuid, data date, origem text, quantidade numeric, documento text, por text)
language sql stable security definer set search_path = public as $$
  select x.* from (
    select c.obra_id, i.deposito_id, i.insumo_id, c.data_emissao, 'compra'::text, round(i.quantidade * s.fator_conversao, 4), c.tipo_doc || ' ' || c.numero, c.criado_por_nome
    from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
    where i.deposito_id is not null and c.status not in ('rascunho','cancelada')
      and not exists (select 1 from entradas_material t where t.compra_id = c.id and t.insumo_id = i.insumo_id)
    union all
    select t.obra_id, t.deposito_id, t.insumo_id, t.data, 'ticket', t.quantidade,
           'Ticket ' || t.ticket || ' · ' || f.razao || coalesce(' · ' || t.placa, '') || coalesce(' · ' || (select c.tipo_doc || ' ' || c.numero from compras c where c.id = t.compra_id), ''), t.por
    from entradas_material t join insumos s on s.id = t.insumo_id and s.estoque join fornecedores f on f.id = t.fornecedor_id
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

-- 3.3 frete esperado: nota com transporte por conta do fornecedor não gera frete a pagar pela obra
create or replace function frete_esperado(p_obra uuid, p_ini date, p_fim date)
returns table (insumo_id uuid, quantidade numeric, frete numeric)
language sql stable security definer set search_path = public as $$
  select ci.insumo_id, sum(ci.quantidade * coalesce(i.fator_conversao, 1)), round(sum(ci.quantidade * coalesce(i.fator_conversao, 1) * greatest(fr.distancia_km, fr.dt_fixa_km) * fr.preco_km), 2)
  from compra_itens ci join compras c on c.id = ci.compra_id join insumos i on i.id = ci.insumo_id join frete_rotas fr on fr.fornecedor_id = c.fornecedor_id and fr.deposito_id = ci.deposito_id
  where c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim and ci.frete_insumo_id is null
    and c.transporte is distinct from 'fornecedor'
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by 1
$$;

-- 3.6 frete das entradas por ticket no período, por transportador e caminhão
create function entradas_frete_resumo(p_obra uuid, p_ini date, p_fim date)
returns table (transportador_id uuid, transportador text, placa text, modalidade text, viagens int, quantidade numeric, momento numeric, valor numeric, sem_valor int)
language sql stable security definer set search_path = public as $$
  select t.transportador_id, coalesce(f.razao, 'Sem transportador informado'), coalesce(t.placa, '—'), coalesce(t.frete_modalidade, 'momento'), count(*)::int, sum(t.quantidade),
         round(sum(t.quantidade * coalesce(t.distancia_km, 0)), 2), coalesce(sum(t.valor_frete), 0), count(*) filter (where t.valor_frete is null)::int
  from entradas_material t left join fornecedores f on f.id = t.transportador_id
  where t.obra_id = p_obra and t.data between p_ini and p_fim and t.transporte = 'obra'
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  group by 1, 2, 3, 4 order by 2, 3
$$;
revoke all on function entradas_frete_resumo(uuid, date, date) from public, anon; grant execute on function entradas_frete_resumo(uuid, date, date) to authenticated;

-- 3.5 consumo previsto × material comprado, por material (planejamento aprovado mais recente de cada ano)
create function material_previsto_comprado(p_obra uuid, p_ate date default null)
returns table (insumo_id uuid, insumo text, unidade text, previsto numeric, previsto_executado numeric, comprado numeric, a_faturar numeric, aplicado numeric)
language sql stable security definer set search_path = public as $$
  with lim as (select coalesce(p_ate, hoje_br()) d),
  pv as (select distinct on (p.ano) p.id, p.ano from planejamentos p where p.obra_id = p_obra and p.status = 'aprovado' order by p.ano, p.versao desc),
  tx as (select pv.ano, ps.servico, v.insumo_id, sum(r.quantidade * r.coef) taxa, max(ps.quantidade) qtd
         from pv join plan_servicos ps on ps.plan_id = pv.id join plan_recursos r on r.plan_servico_id = ps.id and r.base = 'unidade'
         join plan_recurso_vinculo v on v.plan_recurso_id = r.id and v.insumo_id is not null group by pv.ano, ps.id, ps.servico, v.insumo_id),
  prev as (select tx.insumo_id, sum(tx.taxa * tx.qtd) q from tx group by 1),
  pex as (select tx.insumo_id, sum(tx.taxa * p.quantidade) q from producao p, lim, tx
          where p.obra_id = p_obra and p.data <= lim.d and tx.servico = p.servico and tx.ano = extract(year from p.data) group by 1),
  comp as (select ci.insumo_id, sum(ci.quantidade * coalesce(i.fator_conversao, 1)) q from compra_itens ci join compras c on c.id = ci.compra_id join insumos i on i.id = ci.insumo_id, lim
           where c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao <= lim.d and ci.frete_insumo_id is null group by 1),
  fat as (select t.insumo_id, sum(t.quantidade) q from entradas_material t, lim
          where t.obra_id = p_obra and t.data <= lim.d and not exists (select 1 from compras c where c.id = t.compra_id and c.status not in ('rascunho','cancelada')) group by 1),
  apl as (select u.insumo_id, sum(u.q) q from (
            select p.insumo_id, p.material_qtd q from producao p, lim where p.obra_id = p_obra and p.data <= lim.d and p.insumo_id is not null and coalesce(p.material_qtd, 0) > 0
            union all select pm.insumo_id, pm.quantidade from producao_materiais pm join producao p on p.id = pm.producao_id, lim where p.obra_id = p_obra and p.data <= lim.d) u group by 1),
  ids as (select insumo_id from prev union select insumo_id from comp where insumo_id in (select id from insumos where estoque) union select insumo_id from fat union select insumo_id from apl)
  select i.id, i.codigo || ' · ' || i.descricao, coalesce(i.unidade_consumo, i.unidade), round((select q from prev where prev.insumo_id = i.id), 2), round((select q from pex where pex.insumo_id = i.id), 2),
         round(coalesce((select q from comp where comp.insumo_id = i.id), 0), 2), round(coalesce((select q from fat where fat.insumo_id = i.id), 0), 2), round(coalesce((select q from apl where apl.insumo_id = i.id), 0), 2)
  from ids join insumos i on i.id = ids.insumo_id
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  order by 2
$$;
revoke all on function material_previsto_comprado(uuid, date) from public, anon; grant execute on function material_previsto_comprado(uuid, date) to authenticated;

-- 3.5 produção lançada sem baixa de material: serviço com material de estoque no cadastro e nenhum consumo informado
create function producao_sem_baixa(p_obra uuid, p_ini date, p_fim date)
returns table (producao_id uuid, data date, servico text, frente text, quantidade numeric, unidade text, materiais text)
language sql stable security definer set search_path = public as $$
  select p.id, p.data, p.servico, p.frente, p.quantidade, p.unidade,
         (select string_agg(i.descricao, ', ' order by i.descricao) from servico_materiais sm join insumos i on i.id = sm.insumo_id where sm.servico = p.servico and i.estoque)
  from producao p
  where p.obra_id = p_obra and p.data between p_ini and p_fim
    and exists (select 1 from servico_materiais sm join insumos i on i.id = sm.insumo_id where sm.servico = p.servico and i.estoque)
    and not (p.insumo_id is not null and coalesce(p.material_qtd, 0) > 0 and p.deposito_id is not null)
    and not exists (select 1 from producao_materiais pm where pm.producao_id = p.id and pm.deposito_id is not null)
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip')
  order by p.data, p.servico
$$;
revoke all on function producao_sem_baixa(uuid, date, date) from public, anon; grant execute on function producao_sem_baixa(uuid, date, date) to authenticated;

-- 3.1 conferência da nota com os tickets juntados a ela: quantidade da nota × soma dos tickets, por material
create function entradas_nota_conferencia(p_obra uuid)
returns table (compra_id uuid, documento text, data_emissao date, fornecedor text, insumo_id uuid, insumo text, unidade text, qtd_nota numeric, qtd_tickets numeric, tickets int)
language sql stable security definer set search_path = public as $$
  select c.id, c.tipo_doc || ' ' || c.numero, c.data_emissao, f.razao, i.id, i.descricao, coalesce(i.unidade_consumo, i.unidade),
         (select round(sum(ci.quantidade * coalesce(i.fator_conversao, 1)), 4) from compra_itens ci where ci.compra_id = c.id and ci.insumo_id = i.id),
         round(sum(t.quantidade), 4), count(*)::int
  from entradas_material t join compras c on c.id = t.compra_id join fornecedores f on f.id = c.fornecedor_id join insumos i on i.id = t.insumo_id
  where t.obra_id = p_obra and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip','financeiro')
  group by c.id, c.tipo_doc, c.numero, c.data_emissao, f.razao, i.id, i.descricao, i.unidade_consumo, i.unidade, i.fator_conversao
  order by c.data_emissao desc, 2
$$;
revoke all on function entradas_nota_conferencia(uuid) from public, anon; grant execute on function entradas_nota_conferencia(uuid) to authenticated;
