-- Equipamentos e diesel: custo do lubrificante, custos por equipamento e serviço, medido e efeito de preço no comparativo,
-- pedido de carga do tanque com aviso de saldo mínimo, e leitura final do medidor no checklist.

alter table obras add column lubrificante_preco numeric check (lubrificante_preco is null or lubrificante_preco >= 0);
alter table chk add column medidor_fim numeric;

-- 1. custos do período por equipamento, agora com o lubrificante valorizado
drop function equip_custos(uuid, date, date);
create function equip_custos(p_obra uuid, p_ini date, p_fim date) returns table (equipamento_id uuid, horas numeric, paradas numeric, disposicao numeric, disponibilidade numeric,
  litros numeric, lubrificante numeric, preco_litro numeric, custo_diesel numeric, custo_manutencao numeric, custo_lubrificante numeric)
language sql stable security definer set search_path = public as $$
  with a as (select equipamento_id, sum(horas_trab) h, sum(horas_paradas) p, sum(horas_disposicao) d, sum(litros) l, sum(lubrificante_l) lub
             from equip_apontamentos where obra_id = p_obra and data between p_ini and p_fim group by 1),
       pr as (select sum(i.quantidade * i.valor_unit) / nullif(sum(i.quantidade), 0) v
              from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
              where s.combustivel and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_fim - 90 and p_fim),
       m as (select i.equipamento_id, sum(i.valor_total) v from compra_itens i join compras c on c.id = i.compra_id
             where i.equipamento_id is not null and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim group by 1)
  select coalesce(a.equipamento_id, m.equipamento_id), coalesce(a.h, 0), coalesce(a.p, 0), coalesce(a.d, 0),
         case when coalesce(a.h, 0) + coalesce(a.d, 0) + coalesce(a.p, 0) > 0 then round((a.h + a.d) / (a.h + a.d + a.p) * 100, 1) end,
         coalesce(a.l, 0), coalesce(a.lub, 0), round(pr.v, 4), round(coalesce(a.l, 0) * pr.v, 2), coalesce(m.v, 0),
         round(coalesce(a.lub, 0) * (select o.lubrificante_preco from obras o where o.id = p_obra), 2)
  from a full join m on m.equipamento_id = a.equipamento_id cross join pr
  where meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
$$;

-- 2. horas, diesel, lubrificante e manutenção por equipamento e serviço (o que o equipamento custou em cada serviço)
create function equip_custos_servico(p_obra uuid, p_ini date, p_fim date) returns table (equipamento_id uuid, servico text, mes int, horas numeric, paradas numeric, motivos text,
  litros numeric, custo_diesel numeric, lubrificante numeric, custo_lubrificante numeric, custo_manutencao numeric)
language sql stable security definer set search_path = public as $$
  with pr as (select sum(i.quantidade * i.valor_unit) / nullif(sum(i.quantidade), 0) v
              from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
              where s.combustivel and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_fim - 90 and p_fim),
  a as (select ap.equipamento_id, ap.servico, extract(month from ap.data)::int mes, sum(ap.horas_trab) h, sum(ap.horas_paradas) p, sum(ap.litros) l, sum(ap.lubrificante_l) lub,
               string_agg(distinct nullif(trim(ap.motivo_parada), ''), '; ') mot
        from equip_apontamentos ap where ap.obra_id = p_obra and ap.data between p_ini and p_fim group by 1, 2, 3),
  m as (select i.equipamento_id, i.servico, extract(month from c.data_emissao)::int mes, sum(i.valor_total) v from compra_itens i join compras c on c.id = i.compra_id
        where i.equipamento_id is not null and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim group by 1, 2, 3)
  select coalesce(a.equipamento_id, m.equipamento_id), coalesce(a.servico, m.servico), coalesce(a.mes, m.mes), coalesce(a.h, 0), coalesce(a.p, 0), a.mot,
         coalesce(a.l, 0), round(coalesce(a.l, 0) * pr.v, 2), coalesce(a.lub, 0),
         round(coalesce(a.lub, 0) * (select o.lubrificante_preco from obras o where o.id = p_obra), 2), coalesce(m.v, 0)
  from a full join m on m.equipamento_id = a.equipamento_id and m.servico = a.servico and m.mes = a.mes cross join pr
  where meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
  order by 1, 3, 2
$$;

-- 3. comparativo planejado × praticado × medido por serviço, separando o efeito do preço e o da produção
drop function equip_plan_real(uuid, date);
create function equip_plan_real(p_obra uuid, p_comp date) returns table (servico text, planejado numeric, ajustado numeric, realizado numeric, efeito_producao numeric, desvio numeric,
  horas_plan numeric, horas_real numeric, custo_hora_plan numeric, custo_hora_real numeric, medido numeric, efeito_preco numeric, efeito_horas numeric, diesel numeric, manutencao numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date ini, (date_trunc('month', p_comp) + interval '1 month - 1 day')::date fim),
  pl as (select p.id from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.ini) and p.status = 'aprovado' order by p.versao desc limit 1),
  sv as (select s.*, (select coalesce(sum(pr.quantidade), 0) from producao pr, c where pr.obra_id = p_obra and pr.servico = s.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(s.unidade, '')) and pr.data between c.ini and c.fim) prod_real
         from v_plan_servicos s where s.plan_id = (select id from pl)),
  p as (select sv.servico, sum(r.custo_30d) p1, sum(case when sv.producao_dia > 0 then r.custo_30d * sv.prod_real / nullif(sv.producao_30d, 0) else r.custo_30d end) p2,
               sum(case when r.base = 'dia' then r.quantidade * r.coef * 30 / nullif(sv.fator_dias, 0) end) h1,
               sum(case when r.base = 'dia' then r.quantidade * r.coef * 30 / nullif(sv.fator_dias, 0) * case when sv.producao_dia > 0 then sv.prod_real / nullif(sv.producao_30d, 0) else 1 end end) h2
        from v_plan_recursos r join sv on sv.id = r.plan_servico_id where r.tipo = 'equipamento' group by 1),
  re as (select v.servico, sum(v.valor) v from v_custos v, c where v.obra_id = p_obra and v.competencia = c.ini and v.origem = 'equipamento' group by 1),
  hr as (select a.servico, sum(a.horas_trab) h from equip_apontamentos a, c where a.obra_id = p_obra and a.data between c.ini and c.fim group by 1),
  md as (select coalesce(e.servico, 'Sem serviço') servico, sum(em.valor_final) v from equip_medicoes em join equipamentos e on e.id = em.equipamento_id, c
         where em.obra_id = p_obra and em.competencia = c.ini and em.status = 'aprovada' group by 1),
  cs as (select x.servico, sum(x.custo_diesel + coalesce(x.custo_lubrificante, 0)) d, sum(x.custo_manutencao) m from c, equip_custos_servico(p_obra, c.ini, c.fim) x group by 1),
  k as (select servico from p union select servico from re union select servico from hr union select servico from md union select servico from cs)
  select k.servico, round(coalesce(p.p1, 0), 2), round(coalesce(p.p2, 0), 2), round(coalesce(re.v, 0), 2), round(coalesce(p.p2, 0) - coalesce(p.p1, 0), 2), round(coalesce(re.v, 0) - coalesce(p.p2, 0), 2),
         round(coalesce(p.h2, 0), 1), coalesce(hr.h, 0), round(p.p2 / nullif(p.h2, 0), 2), round(re.v / nullif(hr.h, 0), 2),
         round(coalesce(md.v, 0), 2),
         -- desvio = efeito do preço (R$/h diferente do plano, nas horas reais) + efeito das horas (mais ou menos horas que o plano ajustado, ao preço do plano)
         round((re.v / nullif(hr.h, 0) - p.p2 / nullif(p.h2, 0)) * hr.h, 2),
         round((coalesce(hr.h, 0) - coalesce(p.h2, 0)) * (p.p2 / nullif(p.h2, 0)), 2),
         round(coalesce(cs.d, 0), 2), round(coalesce(cs.m, 0), 2)
  from k left join p using (servico) left join re using (servico) left join hr using (servico) left join md using (servico) left join cs using (servico)
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller') order by 1
$$;

-- 4. pedido de carga de diesel para o tanque
create table diesel_pedidos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  deposito_id uuid not null references depositos(id),
  data date not null default current_date,
  litros numeric not null check (litros > 0),
  status text not null default 'pedido' check (status in ('pedido','atendido','cancelado')),
  obs text, pedido_por text default meu_nome(), em timestamptz default now(), atendido_em date
);
grant select, insert, update on diesel_pedidos to authenticated;
alter table diesel_pedidos enable row level security;
create policy sel on diesel_pedidos for select to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller','adm','adm_equip'));
create policy ins on diesel_pedidos for insert to authenticated with check (acesso_obra(obra_id) and eh('diretor','engenheiro','adm','adm_equip') and exists (select 1 from depositos d where d.id = deposito_id and d.obra_id = diesel_pedidos.obra_id));
create policy upd on diesel_pedidos for update to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','adm','adm_equip')) with check (acesso_obra(obra_id) and eh('diretor','engenheiro','adm','adm_equip'));
create trigger trg_audit after insert or update or delete on diesel_pedidos for each row execute function fn_audit();

-- abastecimento que deixa o tanque abaixo do mínimo avisa o ADM de equipamentos (uma vez, enquanto não houver pedido em aberto)
create function fn_tanque_minimo() returns trigger language plpgsql security definer set search_path = public as $$
declare d depositos; v_saldo numeric;
begin
  if new.deposito_id is null or coalesce(new.litros, 0) <= 0 then return new; end if;
  select * into d from depositos where id = new.deposito_id;
  if d.minimo is null or d.insumo_id is null then return new; end if;
  select coalesce(sum(m.quantidade), 0) into v_saldo from est_mov m where m.deposito_id = d.id and m.insumo_id = d.insumo_id;
  v_saldo := v_saldo + coalesce((select sum(round(i.quantidade * s.fator_conversao, 4)) from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
                                 where i.deposito_id = d.id and i.insumo_id = d.insumo_id and c.status not in ('rascunho','cancelada')), 0);
  if v_saldo < d.minimo and not exists (select 1 from diesel_pedidos p where p.deposito_id = d.id and p.status = 'pedido')
     and not exists (select 1 from notificacoes n where n.obra_id = d.obra_id and n.titulo = 'Tanque abaixo do mínimo: pedir carga' and n.corpo like d.nome || ' · %' and n.criado_em > now() - interval '1 day') then
    perform notificar('adm_equip', null, d.obra_id, 'Tanque abaixo do mínimo: pedir carga', d.nome || ' · saldo de ' || round(v_saldo) || ' L, mínimo de ' || round(d.minimo) || ' L', 'estoque');
  end if;
  return new;
end $$;
create trigger trg_tanque_minimo after insert or update of litros, deposito_id on equip_apontamentos for each row execute function fn_tanque_minimo();

revoke execute on function equip_custos(uuid, date, date), equip_custos_servico(uuid, date, date), equip_plan_real(uuid, date), fn_tanque_minimo() from public, anon;
grant execute on function equip_custos(uuid, date, date), equip_custos_servico(uuid, date, date), equip_plan_real(uuid, date) to authenticated;
