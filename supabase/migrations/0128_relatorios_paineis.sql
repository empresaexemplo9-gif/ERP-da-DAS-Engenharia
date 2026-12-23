-- Seção 11 do documento de funcionalidades: relatórios e painéis.
-- Produção por dia, 7 dias, mês e acumulado com saldo; médias por dia corrido e trabalhado; produtividade por equipamento e por caminhão;
-- fechamento mensal por serviço (volume, espessura e material previstos × realizados); avanço físico por grupo de estacas com etapa e
-- excesso ou falta de material; ensaios de qualidade com limite; indicadores e pendências do período.

-- 1. Dados de projeto do serviço na obra: servem à espessura prevista e ao percentual do avanço por estacas
alter table obra_servicos
  add column espessura_proj_cm numeric check (espessura_proj_cm is null or espessura_proj_cm > 0),
  add column largura_pista numeric check (largura_pista is null or largura_pista > 0),
  add column densidade numeric check (densidade is null or densidade > 0),
  add column no_avanco boolean not null default true;

-- 2. Ensaios de qualidade: tipo com limite mínimo e máximo; o resultado guarda o limite do dia em que foi lançado
create table ensaio_tipos (
  id uuid primary key default gen_random_uuid(),
  nome text not null unique check (length(trim(nome)) > 0),
  servico text references servicos(codigo),
  unidade text,
  minimo numeric,
  maximo numeric,
  ativo boolean not null default true,
  check (minimo is null or maximo is null or maximo >= minimo)
);
create table ensaios (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id),
  data date not null default hoje_br(),
  tipo_id uuid not null references ensaio_tipos(id),
  servico text references servicos(codigo),
  estaca numeric,
  lado text,
  local text,
  resultado numeric not null,
  minimo numeric,
  maximo numeric,
  situacao text generated always as (case when (minimo is not null and resultado < minimo) or (maximo is not null and resultado > maximo) then 'fora' else 'ok' end) stored,
  laboratorio text,
  obs text,
  por text,
  em timestamptz not null default now()
);
create index on ensaios (obra_id, data);
revoke all on ensaio_tipos, ensaios from anon, authenticated;
grant select, insert, update, delete on ensaio_tipos, ensaios to authenticated;
alter table ensaio_tipos enable row level security;
alter table ensaios enable row level security;
create policy sel on ensaio_tipos for select to authenticated using (not eh('pendente'));
create policy esc on ensaio_tipos for all to authenticated using (eh('diretor', 'engenheiro')) with check (eh('diretor', 'engenheiro'));
create policy sel on ensaios for select to authenticated using (acesso_obra(obra_id) and not eh('pendente', 'dp'));
create policy esc on ensaios for all to authenticated using (acesso_obra(obra_id) and eh('diretor', 'engenheiro', 'controller')) with check (acesso_obra(obra_id) and eh('diretor', 'engenheiro', 'controller'));

create or replace function fn_ensaio() returns trigger language plpgsql security definer set search_path = public as $$
declare t ensaio_tipos;
begin
  select * into t from ensaio_tipos where id = new.tipo_id;
  if tg_op = 'INSERT' or new.tipo_id is distinct from old.tipo_id then
    new.minimo := coalesce(new.minimo, t.minimo); new.maximo := coalesce(new.maximo, t.maximo); new.servico := coalesce(new.servico, t.servico);
  end if;
  if new.minimo is not null and new.maximo is not null and new.maximo < new.minimo then raise exception 'O limite máximo do ensaio é menor que o mínimo.'; end if;
  if tg_op = 'INSERT' then new.por := meu_nome(); new.em := now(); end if;
  return new;
end $$;
create trigger trg_0quem before insert or update on ensaios for each row execute function fn_ensaio();
create trigger trg_excl_motivo before delete on ensaios for each row execute function fn_exclusao_motivo();
create trigger trg_audit after insert or update or delete on ensaios for each row execute function fn_audit();
create trigger trg_audit after insert or update or delete on ensaio_tipos for each row execute function fn_audit();

-- 3. Apoio interno
-- número digitado em campo livre da ficha (aceita vírgula); texto que não é número vira nulo
create or replace function rel_num(t text) returns numeric language sql immutable as $$
  select case when replace(trim(t), ',', '.') ~ '^-?[0-9]+(\.[0-9]+)?$' then replace(trim(t), ',', '.')::numeric end $$;

-- parte de um segmento (e1 a e2) que cai dentro do intervalo (a a b); segmento pontual conta inteiro se estiver dentro
create or replace function rel_fracao(e1 numeric, e2 numeric, a numeric, b numeric) returns numeric language sql immutable as $$
  select case when e1 is null or a is null or b is null then 0
              when coalesce(e2, e1) = e1 then case when e1 >= least(a, b) and e1 <= greatest(a, b) then 1 else 0 end
              else greatest(0, least(e2, greatest(a, b)) - greatest(e1, least(a, b))) / (e2 - e1) end $$;

-- produção aberta por segmento: cada linha de trecho da ficha conferida, ou o próprio lançamento quando não tem linhas.
-- A quantidade do lançamento é repartida entre as linhas pela quantidade da linha, pela área ou em partes iguais, nessa ordem.
create or replace function rel_segmentos(p_obra uuid, p_ate date)
returns table(producao_id uuid, data date, servico text, unidade text, ficha_id uuid, lado text, e1 numeric, e2 numeric, k1 numeric, k2 numeric,
              largura numeric, espessura numeric, qtd numeric, parte numeric, ticket text, placa text)
language sql stable security definer set search_path = public as $$
  with p as (select * from producao where obra_id = p_obra and data <= p_ate),
  t as (select t.producao_id, t.lado, t.largura, t.espessura, t.quantidade, t.ticket, t.placa,
               least(coalesce(t.estaca_ini, t.estaca_fim), coalesce(t.estaca_fim, t.estaca_ini)) e1, greatest(coalesce(t.estaca_ini, t.estaca_fim), coalesce(t.estaca_fim, t.estaca_ini)) e2,
               count(*) over w n, count(*) filter (where coalesce(t.quantidade, 0) > 0) over w nq, sum(coalesce(t.quantidade, 0)) over w sq,
               abs(coalesce(t.estaca_fim, t.estaca_ini) - coalesce(t.estaca_ini, t.estaca_fim)) * coalesce(nullif(t.largura, 0), 1) a,
               sum(abs(coalesce(t.estaca_fim, t.estaca_ini) - coalesce(t.estaca_ini, t.estaca_fim)) * coalesce(nullif(t.largura, 0), 1)) over w sa
        from producao_trechos t join p on p.id = t.producao_id window w as (partition by t.producao_id)),
  x as (select t.*, case when t.nq = t.n and t.sq > 0 then t.quantidade / t.sq when t.sa > 0 then t.a / t.sa else 1.0 / t.n end parte from t)
  select p.id, p.data, p.servico, p.unidade, p.ficha_id, coalesce(x.lado, p.lado), x.e1, x.e2, null::numeric, null::numeric,
         coalesce(x.largura, p.largura), coalesce(x.espessura, p.espessura), p.quantidade * x.parte, x.parte, x.ticket, x.placa
  from p join x on x.producao_id = p.id
  union all
  select p.id, p.data, p.servico, p.unidade, p.ficha_id, p.lado,
         least(coalesce(p.estaca_ini, p.estaca_fim), coalesce(p.estaca_fim, p.estaca_ini)), greatest(coalesce(p.estaca_ini, p.estaca_fim), coalesce(p.estaca_fim, p.estaca_ini)),
         least(coalesce(p.km_ini, p.km_fim), coalesce(p.km_fim, p.km_ini)), greatest(coalesce(p.km_ini, p.km_fim), coalesce(p.km_fim, p.km_ini)),
         p.largura, p.espessura, p.quantidade, 1, null, null
  from p where not exists (select 1 from producao_trechos t where t.producao_id = p.id)
$$;

-- segmento com área, espessura de projeto, densidade e material previsto × realizado
-- O previsto vem da ficha (espessura ou taxa de projeto do cabeçalho) e, na falta, do cadastro do serviço na obra.
create or replace function rel_segmentos_mat(p_obra uuid, p_ate date)
returns table(producao_id uuid, data date, servico text, unidade text, lado text, e1 numeric, e2 numeric, largura numeric, largura_pista numeric, espessura numeric, qtd numeric,
              ticket text, placa text, area numeric, esp_proj_cm numeric, tol_cm numeric, mat_un text, mat_prev numeric, mat_real numeric)
language sql stable security definer set search_path = public as $$
  with o as (select coalesce(nullif(estaca_m, 0), 20) m from obras where id = p_obra),
  g as (select s.*, (s.e2 - s.e1) * o.m * s.largura area, os.largura_pista,
               coalesce(rel_num(f.cabecalho->>'esp_projeto') / case when f.tipo = 'micro' then 10 else 1 end, os.espessura_proj_cm) ep,   -- a ficha de micro traz a espessura em mm
               coalesce(rel_num(f.cabecalho->>'densidade'), os.densidade) dens,
               case when f.id is null then null when f.producao_id = s.producao_id then rel_num(f.cabecalho->>'taxa_projeto') else rel_num(f.cabecalho->>'pintura_taxa') end taxa,
               case when f.producao_id = s.producao_id and rel_num(f.cabecalho->>'esp_projeto') > 0 then rel_num(f.cabecalho->>'tolerancia') end tol
        from rel_segmentos(p_obra, p_ate) s cross join o
        left join fichas f on f.id = s.ficha_id
        left join obra_servicos os on os.obra_id = p_obra and os.servico = s.servico),
  m as (select pm.producao_id, sum(pm.quantidade) q, min(coalesce(i.unidade_consumo, i.unidade)) un, count(distinct coalesce(i.unidade_consumo, i.unidade)) nun
        from producao_materiais pm join insumos i on i.id = pm.insumo_id where pm.producao_id in (select producao_id from g) group by 1)
  select g.producao_id, g.data, g.servico, g.unidade, g.lado, g.e1, g.e2, g.largura, g.largura_pista, g.espessura, g.qtd, g.ticket, g.placa,
         case when g.area > 0 then g.area end, g.ep, g.tol,
         case when g.area > 0 and g.ep > 0 and un_norm(g.unidade) = 't' and g.dens > 0 then 't'
              when g.area > 0 and g.ep > 0 and (un_norm(g.unidade) = 'm3' or g.espessura > 0) then 'm³'
              when g.area > 0 and g.taxa > 0 and m.nun = 1 then m.un end,
         case when g.area > 0 and g.ep > 0 and un_norm(g.unidade) = 't' and g.dens > 0 then g.area * g.ep / 100 * g.dens
              when g.area > 0 and g.ep > 0 and (un_norm(g.unidade) = 'm3' or g.espessura > 0) then g.area * g.ep / 100
              when g.area > 0 and g.taxa > 0 and m.nun = 1 then g.area * g.taxa end,
         case when g.area > 0 and g.ep > 0 and un_norm(g.unidade) = 't' and g.dens > 0 then g.qtd
              when g.area > 0 and g.ep > 0 and un_norm(g.unidade) = 'm3' then g.qtd
              when g.area > 0 and g.ep > 0 and g.espessura > 0 then g.area * g.espessura
              when g.area > 0 and g.taxa > 0 and m.nun = 1 then m.q * g.parte end
  from g left join m on m.producao_id = g.producao_id
$$;

create or replace function rel_pode(p_obra uuid) returns boolean language sql stable security definer set search_path = public as $$
  select acesso_obra(p_obra) and meu_perfil() in ('diretor', 'engenheiro', 'controller') $$;

-- 4. Produção por serviço: dia, últimos 7 dias, mês, período, acumulado, saldo, médias e previsão de término
create or replace function rel_producao(p_obra uuid, p_ini date, p_fim date, p_servico text default null, p_trecho uuid default null)
returns table(servico text, nome text, unidade text, no_dia numeric, ult7 numeric, no_mes numeric, no_periodo numeric, acumulado numeric, projeto numeric, origem_projeto text, saldo numeric,
              dias_corridos int, dias_trabalhados int, dias_producao int, media_corrido numeric, media_trabalhado numeric, meta_dia numeric, eficiencia numeric,
              fim_previsto date, previsao date, situacao text)
language plpgsql stable security definer set search_path = public as $$
declare tr obra_trechos; v_dc int; v_dt int; v_km boolean := false;
begin
  if not rel_pode(p_obra) then return; end if;
  if p_ini is null or p_fim is null or p_fim < p_ini then raise exception 'Informe o período: o fim não pode ser anterior ao início.'; end if;
  v_dc := p_fim - p_ini + 1;
  if p_trecho is not null then
    select * into tr from obra_trechos where id = p_trecho and obra_id = p_obra;
    if not found then raise exception 'Trecho de outra obra.'; end if;
    v_km := tr.estaca_ini is null and tr.km_ini is not null;
  end if;
  select count(*) into v_dt from obra_diario d where d.obra_id = p_obra and d.data between p_ini and p_fim and d.condicao in ('trabalhado', 'parcial');
  return query
  with s as (select g.data, g.servico, un_norm(g.unidade) un, g.unidade,
                    g.qtd * case when p_trecho is null then 1 when v_km then rel_fracao(g.k1, g.k2, tr.km_ini, tr.km_fim) else rel_fracao(g.e1, g.e2, tr.estaca_ini, tr.estaca_fim) end q
             from rel_segmentos(p_obra, p_fim) g where p_servico is null or g.servico = p_servico),
  a as (select s.servico, s.un, min(s.unidade) unidade, coalesce(sum(s.q) filter (where s.data = p_fim), 0) d1, coalesce(sum(s.q) filter (where s.data > p_fim - 7), 0) d7,
               coalesce(sum(s.q) filter (where s.data >= date_trunc('month', p_fim)::date), 0) dm, coalesce(sum(s.q) filter (where s.data >= p_ini), 0) dp, sum(s.q) ac,
               (count(distinct s.data) filter (where s.data >= p_ini))::int dias
        from s where s.q <> 0 group by 1, 2),
  c as (select v.servico, un_norm(v.unidade) un, min(v.unidade) unidade, sum(v.qtd_contrato) q from v_saldo_itens v
        where v.obra_id = p_obra and v.servico is not null and v.qtd_contrato > 0 and (p_servico is null or v.servico = p_servico) group by 1, 2),
  pl as (select ps.servico, un_norm(ps.unidade) un, sum(ps.quantidade) q, max(ps.producao_dia) pd from plan_servicos ps
         where ps.plan_id = (select p.id from planejamentos p where p.obra_id = p_obra and p.status = 'aprovado' and p.ano = extract(year from p_fim)::int order by p.versao desc limit 1) group by 1, 2),
  ef as (select e.servico, un_norm(e.unidade) un, sum(e.executado) ex, sum(e.planejado) pln, count(*) n
         from producao_eficiencia(p_obra, p_ini, least(p_fim, p_ini + 366)) e where p_trecho is null and e.planejado is not null group by 1, 2),
  k as (select a.servico, a.un from a union select c.servico, c.un from c where p_trecho is null),
  r as (select k.servico, k.un, coalesce(a.unidade, c.unidade) unidade, coalesce(a.d1, 0) d1, coalesce(a.d7, 0) d7, coalesce(a.dm, 0) dm, coalesce(a.dp, 0) dp, coalesce(a.ac, 0) ac, coalesce(a.dias, 0) dias,
               case when p_trecho is null then coalesce(c.q, pl.q) end proj, case when p_trecho is not null then null when c.q is not null then 'contrato' when pl.q is not null then 'planejamento' end orig,
               case when ef.n > 0 then round(ef.pln / ef.n, 3) else pl.pd end meta, round(ef.ex / nullif(ef.pln, 0) * 100, 1) efic
        from k left join a on a.servico = k.servico and a.un = k.un left join c on c.servico = k.servico and c.un = k.un
        left join pl on pl.servico = k.servico and pl.un = k.un left join ef on ef.servico = k.servico and ef.un = k.un)
  select r.servico, sv.nome, r.unidade, round(r.d1, 3), round(r.d7, 3), round(r.dm, 3), round(r.dp, 3), round(r.ac, 3), r.proj, r.orig, case when r.proj is not null then round(greatest(0, r.proj - r.ac), 3) end,
         v_dc, v_dt, r.dias, round(r.dp / v_dc, 3), round(r.dp / nullif(coalesce(nullif(v_dt, 0), r.dias), 0), 3), r.meta, r.efic, os.fim_previsto,
         case when r.proj - r.ac > 0 and r.dp > 0 then p_fim + least(ceil((r.proj - r.ac) / (r.dp / v_dc)), 36500)::int end,
         case when r.proj is null then 'sem_projeto' when r.proj - r.ac <= 0 then 'concluido' when r.dp <= 0 then 'sem_producao'
              when os.fim_previsto is null then 'sem_prazo'
              when p_fim + least(ceil((r.proj - r.ac) / (r.dp / v_dc)), 36500)::int > os.fim_previsto then 'atrasado' else 'no_prazo' end
  from r left join servicos sv on sv.codigo = r.servico left join obra_servicos os on os.obra_id = p_obra and os.servico = r.servico
  order by coalesce(sv.ordem, 999), r.servico, r.unidade;
end $$;

-- produção de cada dia do período por serviço (com os mesmos filtros), para o quadro dos últimos dias
create or replace function rel_producao_dias(p_obra uuid, p_ini date, p_fim date, p_servico text default null, p_trecho uuid default null)
returns table(data date, servico text, unidade text, quantidade numeric)
language plpgsql stable security definer set search_path = public as $$
declare tr obra_trechos; v_km boolean := false;
begin
  if not rel_pode(p_obra) then return; end if;
  if p_trecho is not null then
    select * into tr from obra_trechos where id = p_trecho and obra_id = p_obra;
    if not found then raise exception 'Trecho de outra obra.'; end if;
    v_km := tr.estaca_ini is null and tr.km_ini is not null;
  end if;
  return query
  select g.data, g.servico, min(g.unidade),
         round(sum(g.qtd * case when p_trecho is null then 1 when v_km then rel_fracao(g.k1, g.k2, tr.km_ini, tr.km_fim) else rel_fracao(g.e1, g.e2, tr.estaca_ini, tr.estaca_fim) end), 3)
  from rel_segmentos(p_obra, p_fim) g
  where g.data >= p_ini and (p_servico is null or g.servico = p_servico)
  group by g.data, g.servico, un_norm(g.unidade)
  having sum(g.qtd * case when p_trecho is null then 1 when v_km then rel_fracao(g.k1, g.k2, tr.km_ini, tr.km_fim) else rel_fracao(g.e1, g.e2, tr.estaca_ini, tr.estaca_fim) end) <> 0
  order by 1, 2;
end $$;

-- 5. Produtividade por equipamento: horas, disponibilidade mecânica, utilização, consumo e produção por hora
create or replace function rel_equipamentos(p_obra uuid, p_ini date, p_fim date, p_servico text default null)
returns table(equipamento_id uuid, codigo text, descricao text, tipo text, propriedade text, dias int, horas_trab numeric, horas_disp numeric, horas_paradas numeric, parada_mecanica numeric,
              disponibilidade numeric, utilizacao numeric, litros numeric, km numeric, consumo numeric, consumo_padrao numeric, medidor text,
              producao numeric, prod_unidade text, prod_hora numeric, tarifa numeric, tarifa_unidade text, custo_operacao numeric, custo_hora numeric, servicos text)
language sql stable security definer set search_path = public as $$
  with a as (select x.equipamento_id, count(distinct x.data)::int dias, sum(x.horas_trab) ht, sum(x.horas_disposicao) hd,
                    sum(x.horas_paradas) filter (where coalesce(x.motivo_parada, '') not ilike 'manuten%') hp,
                    sum(x.horas_manutencao) + coalesce(sum(x.horas_paradas) filter (where x.motivo_parada ilike 'manuten%'), 0) hm,
                    sum(x.litros) l, sum(x.km) km, string_agg(distinct x.servico, ', ' order by x.servico) sv
             from equip_apontamentos x where x.obra_id = p_obra and x.data between p_ini and p_fim and (p_servico is null or x.servico = p_servico) group by 1),
  pr as (select p.equipamento_id, sum(p.quantidade) q, min(p.unidade) un, count(distinct un_norm(p.unidade)) nun
         from producao p where p.obra_id = p_obra and p.data between p_ini and p_fim and p.equipamento_id is not null and (p_servico is null or p.servico = p_servico) group by 1),
  c as (select * from equip_custos(p_obra, p_ini, p_fim))
  select e.id, e.codigo, e.descricao, e.tipo, e.propriedade, a.dias, coalesce(a.ht, 0), coalesce(a.hd, 0), coalesce(a.hp, 0), coalesce(a.hm, 0),
         round((coalesce(a.ht, 0) + coalesce(a.hd, 0) + coalesce(a.hp, 0)) / nullif(coalesce(a.ht, 0) + coalesce(a.hd, 0) + coalesce(a.hp, 0) + coalesce(a.hm, 0), 0) * 100, 1),
         round(coalesce(a.ht, 0) / nullif(coalesce(a.ht, 0) + coalesce(a.hd, 0) + coalesce(a.hp, 0), 0) * 100, 1),
         coalesce(a.l, 0), coalesce(a.km, 0),
         round(coalesce(a.l, 0) / nullif(case when e.medidor = 'odometro' then a.km else a.ht end, 0), 2), e.consumo_padrao, e.medidor,
         case when pr.nun = 1 then pr.q end, case when pr.nun = 1 then pr.un end, case when pr.nun = 1 then round(pr.q / nullif(a.ht, 0), 2) end,
         e.valor, e.valor_unidade,
         case when p_servico is null then coalesce(c.custo_diesel, 0) + coalesce(c.custo_manutencao, 0) + coalesce(c.custo_lubrificante, 0) end,
         case when p_servico is null then round((coalesce(c.custo_diesel, 0) + coalesce(c.custo_manutencao, 0) + coalesce(c.custo_lubrificante, 0)) / nullif(a.ht, 0), 2) end,
         a.sv
  from a join equipamentos e on e.id = a.equipamento_id left join pr on pr.equipamento_id = e.id left join c on c.equipamento_id = e.id
  where rel_pode(p_obra)
  order by e.codigo
$$;

-- produtividade por caminhão (placa): entradas de material por ticket, cargas aplicadas na pista e viagens das fichas
create or replace function rel_caminhoes(p_obra uuid, p_ini date, p_fim date)
returns table(fonte text, placa text, descricao text, dias int, viagens int, quantidade numeric, unidade text, km_medio numeric, momento numeric, valor numeric, por_viagem numeric, por_dia numeric)
language sql stable security definer set search_path = public as $$
  with u as (
    select 'entrada'::text fonte, upper(trim(e.placa)) placa, e.data, 1 n, e.quantidade q, coalesce(i.unidade_consumo, i.unidade) un, e.distancia_km km, e.quantidade * e.distancia_km mom, e.valor_frete v
    from entradas_material e join insumos i on i.id = e.insumo_id
    where e.obra_id = p_obra and e.data between p_ini and p_fim and nullif(trim(e.placa), '') is not null
    union all
    select 'aplicacao', upper(trim(s.placa)), s.data, 1, s.qtd, s.unidade, null, null, null
    from rel_segmentos(p_obra, p_fim) s where s.data >= p_ini and nullif(trim(s.placa), '') is not null
    union all
    select 'viagem', upper(trim(f.cabecalho->>'placa')), f.data, (select count(*) from ficha_linhas l where l.ficha_id = f.id)::int,
           (select count(*) from ficha_linhas l where l.ficha_id = f.id) * coalesce(rel_num(f.cabecalho->>'capacidade'), 0), 'm³', null, p.momento, null
    from fichas f left join producao p on p.id = f.producao_id
    where f.obra_id = p_obra and f.tipo = 'viagens' and f.conferida and f.data between p_ini and p_fim and nullif(trim(f.cabecalho->>'placa'), '') is not null),
  g as (select u.fonte, u.placa, un_norm(u.un) nu, min(u.un) un, count(distinct u.data)::int dias, sum(u.n)::int n, sum(u.q) q,
               round(sum(u.km * u.q) / nullif(sum(u.q) filter (where u.km is not null), 0), 2) km, sum(u.mom) mom, sum(u.v) v
        from u group by 1, 2, 3)
  select g.fonte, g.placa,
         coalesce((select vt.descricao from veiculos_terceiros vt where upper(trim(vt.placa)) = g.placa limit 1), (select e.descricao from equipamentos e where upper(trim(e.placa)) = g.placa limit 1)),
         g.dias, g.n, round(g.q, 3), g.un, g.km, round(g.mom, 2), g.v, round(g.q / nullif(g.n, 0), 3), round(g.q / nullif(g.dias, 0), 3)
  from g where rel_pode(p_obra)
  order by 1, 2
$$;

-- 6. Avanço físico por grupo de estacas: percentual por serviço, com material previsto × realizado do grupo
create or replace function rel_avanco_estacas(p_obra uuid, p_ate date, p_servico text default null)
returns table(g_ini numeric, g_fim numeric, servico text, nome text, ordem int, unidade text, pct numeric, ext_m numeric, area numeric, qtd numeric,
              mat_un text, mat_prev numeric, mat_real numeric, mat_desvio numeric, mat_sit text, ultima date)
language plpgsql stable security definer set search_path = public as $$
declare o obras; v_n numeric; v_tol numeric; v_a numeric; v_b numeric;
begin
  if not rel_pode(p_obra) then return; end if;
  select * into o from obras where id = p_obra;
  v_n := coalesce((regra('avanco_estacas_grupo', p_obra) #>> '{}')::numeric, 25);
  v_tol := coalesce((regra('avanco_material_tolerancia', p_obra) #>> '{}')::numeric, 5);
  if v_n is null or v_n <= 0 then v_n := 25; end if;
  v_a := o.estaca_ini; v_b := o.estaca_fim;
  if v_a is null or v_b is null or v_b <= v_a then
    select floor(min(s.e1) / v_n) * v_n, ceil(max(s.e2) / v_n) * v_n into v_a, v_b from rel_segmentos(p_obra, p_ate) s where s.e2 > s.e1;
  end if;
  if v_a is null or v_b is null or v_b <= v_a then return; end if;
  if (v_b - v_a) / v_n > 600 then raise exception 'A obra tem mais de 600 grupos de % estacas. Aumente o tamanho do grupo nas regras da empresa.', v_n; end if;
  return query
  with gr as (select (v_a + i * v_n) a, least(v_a + (i + 1) * v_n, v_b) b from generate_series(0, ceil((v_b - v_a) / v_n)::int - 1) i),
  s as (select x.*, case when x.largura_pista > 0 and x.largura > 0 then x.largura / x.largura_pista when upper(coalesce(x.lado, '')) in ('LD', 'LE') then 0.5 else 1 end peso
        from rel_segmentos_mat(p_obra, p_ate) x where x.e2 > x.e1 and (p_servico is null or x.servico = p_servico)),
  j as (select gr.a, gr.b, s.servico, s.unidade, s.data, (least(s.e2, gr.b) - greatest(s.e1, gr.a)) ov, (least(s.e2, gr.b) - greatest(s.e1, gr.a)) / (s.e2 - s.e1) fr, s.peso, s.area, s.qtd, s.mat_un, s.mat_prev, s.mat_real
        from gr join s on s.e1 < gr.b and s.e2 > gr.a),
  t as (select j.a, j.b, j.servico, min(j.unidade) un, count(distinct un_norm(j.unidade)) nun, sum(j.ov * j.peso) ovp, sum(j.ov) ov, sum(j.area * j.fr) area, sum(j.qtd * j.fr) qtd,
               min(j.mat_un) mun, count(distinct j.mat_un) nmun, sum(j.mat_prev * j.fr) mp, sum(j.mat_real * j.fr) mr, max(j.data) ult
        from j group by 1, 2, 3)
  select t.a, t.b, t.servico, sv.nome, coalesce(sv.ordem, 999), case when t.nun = 1 then t.un end, round(t.ovp / (t.b - t.a) * 100, 1), round(t.ov * coalesce(nullif(o.estaca_m, 0), 20), 1), round(t.area, 1),
         case when t.nun = 1 then round(t.qtd, 3) end,
         case when t.nmun = 1 then t.mun end, case when t.nmun = 1 then round(t.mp, 3) end, case when t.nmun = 1 then round(t.mr, 3) end,
         case when t.nmun = 1 and t.mp > 0 then round((t.mr / t.mp - 1) * 100, 1) end,
         case when t.nmun = 1 and t.mp > 0 then case when t.mr > t.mp * (1 + v_tol / 100) then 'excesso' when t.mr < t.mp * (1 - v_tol / 100) then 'falta' else 'ok' end end,
         t.ult
  from t left join servicos sv on sv.codigo = t.servico
  where coalesce((select os.no_avanco from obra_servicos os where os.obra_id = p_obra and os.servico = t.servico), true)
  order by 1, 5, 3;
end $$;

-- 7. Fechamento mensal por serviço: volume, espessura e material previstos × realizados
create or replace function rel_fechamento_servico(p_obra uuid, p_mes date)
returns table(servico text, nome text, unidade text, vol_prev numeric, vol_real numeric, dias int, area numeric, esp_prev_cm numeric, esp_real_cm numeric, cargas int, cargas_ok int, materiais jsonb)
language sql stable security definer set search_path = public as $$
  with m as (select date_trunc('month', p_mes)::date ini, (date_trunc('month', p_mes) + interval '1 month - 1 day')::date fim),
  -- serviço com mais de uma unidade sai em mais de uma linha; espessura e material acompanham só a de maior produção
  v as (select f.servico, f.unidade, f.previsto, f.realizado, f.dias, row_number() over (partition by f.servico order by f.realizado desc nulls last, f.previsto desc nulls last) rn
        from producao_fisico(p_obra, extract(year from p_mes)::int) f where f.mes = extract(month from p_mes)::int),
  g as (select s.* from rel_segmentos_mat(p_obra, (select fim from m)) s where s.data >= (select ini from m)),
  e as (select g.servico, sum(g.area) area,
               round(sum(g.area * g.esp_proj_cm) filter (where g.esp_proj_cm > 0) / nullif(sum(g.area) filter (where g.esp_proj_cm > 0), 0), 2) ep,
               round(sum(g.area * g.espessura) filter (where g.espessura > 0) / nullif(sum(g.area) filter (where g.espessura > 0), 0) * 100, 2) er,
               (count(*) filter (where g.espessura > 0 and g.esp_proj_cm > 0))::int n,
               (count(*) filter (where g.espessura > 0 and g.esp_proj_cm > 0 and abs(g.espessura * 100 - g.esp_proj_cm) <= coalesce(g.tol_cm, g.esp_proj_cm * 0.05)))::int nok
        from g where g.area > 0 group by 1),
  c as (select x.servico, jsonb_agg(jsonb_build_object('insumo', x.insumo, 'unidade', x.unidade, 'aplicado', x.aplicado, 'previsto', round(x.producao * x.taxa_plano, 3), 'taxa_campo', x.taxa_campo,
                                                     'taxa_plano', x.taxa_plano, 'diferenca', x.diferenca_qtd) order by x.insumo) j
        from consumo_materiais(p_obra, (select ini from m), (select fim from m)) x group by 1),
  k as (select servico from v union select servico from e union select servico from c)
  select k.servico, sv.nome, v.unidade, v.previsto, v.realizado, v.dias, round(e.area, 1), e.ep, e.er, e.n, e.nok, coalesce(c.j, '[]'::jsonb)
  from k left join v on v.servico = k.servico left join e on e.servico = k.servico and coalesce(v.rn, 1) = 1 left join c on c.servico = k.servico and coalesce(v.rn, 1) = 1 left join servicos sv on sv.codigo = k.servico
  where rel_pode(p_obra)
  order by coalesce(sv.ordem, 999), k.servico, v.unidade
$$;

-- 8. Custo direto por serviço no período, com custo unitário e meta do planejamento
create or replace function rel_custo_servico(p_obra uuid, p_ini date, p_fim date)
returns table(servico text, nome text, origens jsonb, total numeric, producao numeric, unidade text, custo_unit numeric, meta_unit numeric)
language sql stable security definer set search_path = public as $$
  with c as (select v.servico, v.origem, sum(v.valor) val from v_custos v where v.obra_id = p_obra and v.data between p_ini and p_fim and v.servico is not null group by 1, 2),
  t as (select c.servico, jsonb_object_agg(c.origem, round(c.val, 2)) j, sum(c.val) tot from c group by 1),
  p as (select x.servico, x.unidade, x.q from (select pr.servico, min(pr.unidade) unidade, sum(pr.quantidade) q, row_number() over (partition by pr.servico order by sum(pr.quantidade) desc) rn
        from producao pr where pr.obra_id = p_obra and pr.data between p_ini and p_fim group by pr.servico, un_norm(pr.unidade)) x where x.rn = 1),
  pl as (select ps.servico, un_norm(ps.unidade) un, sum(ps.custo_total) ct, sum(ps.quantidade) q from v_plan_servicos ps
         where ps.obra_id = p_obra and ps.status = 'aprovado' and ps.ano = extract(year from p_fim)::int
           and ps.plan_id = (select pp.id from planejamentos pp where pp.obra_id = p_obra and pp.status = 'aprovado' and pp.ano = extract(year from p_fim)::int order by pp.versao desc limit 1) group by 1, 2)
  select t.servico, sv.nome, t.j, round(t.tot, 2), p.q, p.unidade, round(t.tot / nullif(p.q, 0), 2), round(pl.ct / nullif(pl.q, 0), 2)
  from t left join p on p.servico = t.servico left join pl on pl.servico = t.servico and pl.un = un_norm(p.unidade) left join servicos sv on sv.codigo = t.servico
  where rel_pode(p_obra)
  order by coalesce(sv.ordem, 999), t.servico
$$;

-- 9. Indicadores e pendências do período
create or replace function rel_painel(p_obra uuid, p_ini date, p_fim date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare j jsonb; o obras; v_dias jsonb; v_frota jsonb; v_cargas jsonb; v_ens jsonb; v_folga jsonb; v_pend jsonb; v_cons int;
begin
  if not rel_pode(p_obra) then return null; end if;
  if p_ini is null or p_fim is null or p_fim < p_ini then raise exception 'Informe o período: o fim não pode ser anterior ao início.'; end if;
  select * into o from obras where id = p_obra;
  select jsonb_build_object('corridos', p_fim - p_ini + 1, 'com_diario', count(*), 'programados', count(*) filter (where d.programado),
           'trabalhados', count(*) filter (where d.condicao = 'trabalhado'), 'parciais', count(*) filter (where d.condicao = 'parcial'),
           'impraticaveis', count(*) filter (where d.condicao = 'impraticavel'), 'folgas', count(*) filter (where d.condicao = 'folga'), 'chuva_mm', coalesce(sum(d.chuva_mm), 0))
    into v_dias from obra_diario d where d.obra_id = p_obra and d.data between p_ini and p_fim;
  select jsonb_build_object('equipamentos', count(*), 'horas_trab', coalesce(sum(e.horas_trab), 0), 'parada_mecanica', coalesce(sum(e.parada_mecanica), 0), 'litros', coalesce(sum(e.litros), 0),
           'disponibilidade', round(sum(e.horas_trab + e.horas_disp + e.horas_paradas) / nullif(sum(e.horas_trab + e.horas_disp + e.horas_paradas + e.parada_mecanica), 0) * 100, 1),
           'utilizacao', round(sum(e.horas_trab) / nullif(sum(e.horas_trab + e.horas_disp + e.horas_paradas), 0) * 100, 1)),
         (count(*) filter (where e.consumo_padrao > 0 and e.consumo > e.consumo_padrao * (1 + coalesce(o.consumo_desvio_pct, 10) / 100)))::int
    into v_frota, v_cons from rel_equipamentos(p_obra, p_ini, p_fim) e;
  select jsonb_build_object('total', count(*), 'ok', count(*) filter (where abs(s.espessura * 100 - s.esp_proj_cm) <= coalesce(s.tol_cm, s.esp_proj_cm * 0.05)))
    into v_cargas from rel_segmentos_mat(p_obra, p_fim) s where s.data >= p_ini and s.area > 0 and s.espessura > 0 and s.esp_proj_cm > 0;
  select jsonb_build_object('total', count(*), 'ok', count(*) filter (where e.situacao = 'ok')) into v_ens from ensaios e where e.obra_id = p_obra and e.data between p_ini and p_fim;
  select jsonb_build_object('ini', f.ini, 'fim', f.fim, 'descricao', f.descricao, 'dias', f.ini - hoje_br()) into v_folga
    from obra_folgas f where f.obra_id = p_obra and f.fim >= hoje_br() order by f.ini limit 1;
  v_pend := jsonb_build_object(
    'cargas_fora', (v_cargas->>'total')::int - (v_cargas->>'ok')::int,
    'ensaios_fora', (v_ens->>'total')::int - (v_ens->>'ok')::int,
    'consumo_acima', coalesce(v_cons, 0),
    'fichas_abertas', (select count(*) from fichas f where f.obra_id = p_obra and f.data between p_ini and p_fim and not f.conferida),
    'producao_sem_conferir', (select count(*) from producao p where p.obra_id = p_obra and p.data between p_ini and p_fim and not coalesce(p.conferido, false)),
    'estoque_negativo', (select count(*) from v_estoque_saldo s where s.obra_id = p_obra and s.saldo < 0),
    'dias_sem_diario', greatest(0, (least(p_fim, hoje_br()) - p_ini + 1) - (select count(*) from obra_diario d where d.obra_id = p_obra and d.data between p_ini and least(p_fim, hoje_br()))));
  return jsonb_build_object('dias', v_dias, 'frota', v_frota, 'cargas', v_cargas, 'ensaios', v_ens, 'folga', v_folga, 'pendencias', v_pend);
end $$;

-- 10. Permissões: funções de apoio só rodam por dentro das demais; nada disso é aberto a quem não entrou
revoke all on function rel_num(text), rel_fracao(numeric, numeric, numeric, numeric), rel_segmentos(uuid, date), rel_segmentos_mat(uuid, date), rel_pode(uuid), fn_ensaio() from public, anon, authenticated;
revoke all on function rel_producao(uuid, date, date, text, uuid), rel_producao_dias(uuid, date, date, text, uuid), rel_equipamentos(uuid, date, date, text), rel_caminhoes(uuid, date, date),
  rel_avanco_estacas(uuid, date, text), rel_fechamento_servico(uuid, date), rel_custo_servico(uuid, date, date), rel_painel(uuid, date, date) from public, anon;
grant execute on function rel_producao(uuid, date, date, text, uuid), rel_producao_dias(uuid, date, date, text, uuid), rel_equipamentos(uuid, date, date, text), rel_caminhoes(uuid, date, date),
  rel_avanco_estacas(uuid, date, text), rel_fechamento_servico(uuid, date), rel_custo_servico(uuid, date, date), rel_painel(uuid, date, date) to authenticated;
