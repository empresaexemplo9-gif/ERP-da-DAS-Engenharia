-- ERP DAS Engenharia · RD: análise de preço por recurso (Projetado I) e visão dos 12 meses (seções 10.2 e 10.3)

-- Liga cada recurso do planejamento ao cadastro que permite achar o preço praticado.
-- Fica fora do planejamento de propósito: o plano aprovado é congelado, mas o vínculo pode ser feito depois.
create table plan_recurso_vinculo (
  plan_recurso_id uuid primary key references plan_recursos(id) on delete cascade,
  insumo_id uuid references insumos(id),
  equipamento_id uuid references equipamentos(id),
  funcao_id uuid references funcoes(id),
  por text default meu_nome(),
  check (num_nonnulls(insumo_id, equipamento_id, funcao_id) = 1)
);
alter table plan_recurso_vinculo enable row level security;
revoke all on plan_recurso_vinculo from anon;
grant select, insert, update, delete on plan_recurso_vinculo to authenticated;
create policy sel on plan_recurso_vinculo for select to authenticated using (exists (select 1 from plan_recursos r where r.id = plan_recurso_id));
create policy esc on plan_recurso_vinculo for all to authenticated
  using (eh('diretor','engenheiro','controller') and exists (select 1 from plan_recursos r where r.id = plan_recurso_id))
  with check (eh('diretor','engenheiro','controller') and exists (select 1 from plan_recursos r where r.id = plan_recurso_id));

-- preço planejado × praticado no mês, por recurso vinculado; diferença = (praticado − planejado) × quantidade praticada
create function rd_precos(p_obra uuid, p_comp date) returns table (
  plan_recurso_id uuid, servico text, cc text, tipo text, descricao text, vinculo text, unidade text,
  preco_plan numeric, preco_prat numeric, qtd_prat numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  with per as (select date_trunc('month', p_comp)::date ini, (date_trunc('month', p_comp) + interval '1 month - 1 day')::date fim),
  pl as (select p.id, p.fator_dias from planejamentos p where p.obra_id = p_obra and p.ano = extract(year from p_comp) and p.status = 'aprovado'),
  rec as (select r.*, s.servico, pl.fator_dias, v.insumo_id, v.equipamento_id, v.funcao_id
          from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id join pl on pl.id = s.plan_id left join plan_recurso_vinculo v on v.plan_recurso_id = r.id),
  base as (
    -- material: preço médio ponderado das compras do insumo no mês
    select rec.id, rec.servico, rec.cc, rec.tipo, rec.descricao, i.codigo || ' · ' || i.descricao vinculo, i.unidade, rec.preco preco_plan,
           (select sum(ci.valor_total) / nullif(sum(ci.quantidade), 0) from compra_itens ci join compras c on c.id = ci.compra_id, per
            where ci.insumo_id = rec.insumo_id and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between per.ini and per.fim) preco_prat,
           (select sum(ci.quantidade) from compra_itens ci join compras c on c.id = ci.compra_id, per
            where ci.insumo_id = rec.insumo_id and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between per.ini and per.fim) qtd
    from rec join insumos i on i.id = rec.insumo_id
    union all
    -- equipamento: valor da medição do mês ÷ quantidade medida (horas, dias ou meses)
    select rec.id, rec.servico, rec.cc, rec.tipo, rec.descricao, e.codigo || ' · ' || e.descricao, e.valor_unidade, rec.preco,
           (select sum(l.valor) / nullif(sum(l.quantidade), 0) from lancamentos_custo l, per where l.obra_id = p_obra and l.origem = 'equipamento' and not l.cancelado
              and l.data between per.ini and per.fim and l.descricao like e.codigo || ' · %'),
           (select sum(l.quantidade) from lancamentos_custo l, per where l.obra_id = p_obra and l.origem = 'equipamento' and not l.cancelado
              and l.data between per.ini and per.fim and l.descricao like e.codigo || ' · %')
    from rec join equipamentos e on e.id = rec.equipamento_id
    union all
    -- mão de obra: custo mensal por pessoa da função na folha × o mensal equivalente do plano (só diretor e engenheiro veem)
    select rec.id, rec.servico, rec.cc, rec.tipo, rec.descricao, f.nome, 'pessoa/mês',
           round(rec.coef * rec.preco * case rec.base when 'dia' then 30 / rec.fator_dias else 1 end, 2),
           (select avg(fi.bruto) from folha_itens fi join colaboradores c on c.id = fi.colaborador_id, per where fi.obra_id = p_obra and fi.competencia = per.ini and c.funcao_id = rec.funcao_id),
           (select count(*)::numeric from folha_itens fi join colaboradores c on c.id = fi.colaborador_id, per where fi.obra_id = p_obra and fi.competencia = per.ini and c.funcao_id = rec.funcao_id)
    from rec join funcoes f on f.id = rec.funcao_id where meu_perfil() in ('diretor','engenheiro')
    union all
    select rec.id, rec.servico, rec.cc, rec.tipo, rec.descricao, null, null, rec.preco, null, null
    from rec where rec.insumo_id is null and rec.equipamento_id is null and rec.funcao_id is null and rec.tipo in ('material','equipamento','mao_de_obra')
  )
  select b.id, b.servico, b.cc, b.tipo, b.descricao, b.vinculo, b.unidade, b.preco_plan, round(b.preco_prat, 4), b.qtd,
         case when b.preco_prat is not null and coalesce(b.qtd, 0) > 0 then round((b.preco_prat - b.preco_plan) * b.qtd, 2) end
  from base b
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  order by b.servico, b.tipo, b.descricao
$$;

-- os 12 meses do ano lado a lado: faturamento, custo (com adm. central e impostos) e custo lançado por serviço
create function rd_ano(p_obra uuid, p_ano int) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller') then jsonb_build_object(
    'meses', (select jsonb_agg(resultado_mes(p_obra, make_date(p_ano, m, 1)) || jsonb_build_object('mes', m,
                'fechado', exists (select 1 from fechamentos f where f.obra_id = p_obra and f.competencia = make_date(p_ano, m, 1) and f.status = 'fechado')) order by m) from generate_series(1, 12) m),
    'servicos', coalesce((select jsonb_agg(jsonb_build_object('servico', servico, 'mes', mes, 'valor', v) order by servico, mes)
                 from (select servico, extract(month from competencia)::int mes, sum(valor) v from v_custos where obra_id = p_obra and extract(year from competencia) = p_ano group by 1, 2) x), '[]')) end
$$;

revoke execute on function rd_precos(uuid, date), rd_ano(uuid, int) from public, anon;
grant execute on function rd_precos(uuid, date), rd_ano(uuid, int) to authenticated;
