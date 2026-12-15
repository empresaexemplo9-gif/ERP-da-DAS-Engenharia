-- EAR · Produção e fichas do apontador (seção 5): campos que faltavam, Diário EH alimentando os equipamentos,
-- resumo de carreteiros, produção × horas extras por equipe e consumo de materiais (taxa de projeto × taxa de campo)

alter table fichas add column obs text, add column anexo_path text;          -- observação e foto do papel
alter table producao
  add column km_ini numeric, add column km_fim numeric, add column comprimento numeric,
  add column equipamento_id uuid references equipamentos(id),
  add column momento numeric;                                                 -- momento de transporte (m³·km ou t·km) da ficha de viagens
alter table equip_apontamentos add column ficha_id uuid references fichas(id) on delete set null;

-- conferência com dados extras da ficha: momento de transporte (viagens) e horas por equipamento (Diário EH).
-- O apontamento gerado passa pelas mesmas travas do lançamento manual (checklist de entrada, leitura do medidor, mês fechado).
create function ficha_conferir_ext(p_id uuid, p_qtd numeric, p_unidade text, p_obs text, p_extra jsonb) returns uuid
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
  return pid;
end $$;
do $$ declare d text := pg_get_functiondef('ficha_reabrir(uuid)'::regprocedure);
begin
  if position('  update fichas set conferida = false' in d) = 0 then raise exception 'Trecho não encontrado em ficha_reabrir.'; end if;
  execute replace(d, '  update fichas set conferida = false', '  delete from equip_apontamentos where ficha_id = p_id;' || chr(10) || '  update fichas set conferida = false');
end $$;

-- a foto do papel pode ser anexada a qualquer momento, inclusive depois da conferência
create function ficha_anexar(p_id uuid, p_path text) returns void
language plpgsql security definer set search_path = public as $$
declare f fichas;
begin
  select * into f from fichas where id = p_id;
  if not found or not acesso_obra(f.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Ficha não encontrada.'; end if;
  perform set_config('app.rpc', '1', true);
  update fichas set anexo_path = p_path where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;
revoke execute on function ficha_anexar(uuid, text) from public, anon;
grant execute on function ficha_anexar(uuid, text) to authenticated;

-- resumo de carreteiros para pagamento: viagens, volume e momento por contratada e placa, com o valor pelo preço do cadastro
create function carreteiros_resumo(p_obra uuid, p_ini date, p_fim date) returns table (
  contratada text, placa text, fornecedor_id uuid, viagens int, volume numeric, momento numeric, preco_km numeric, unidade text, valor numeric)
language sql stable security definer set search_path = public as $$
  with v as (
    select coalesce(nullif(trim(f.cabecalho->>'contratada'), ''), 'Sem contratada') contratada, upper(coalesce(nullif(trim(f.cabecalho->>'placa'), ''), '—')) placa,
           (select count(*) from ficha_linhas l where l.ficha_id = f.id)::int n,
           (select count(*) from ficha_linhas l where l.ficha_id = f.id) * coalesce(nullif(f.cabecalho->>'capacidade', '')::numeric, 0) vol,
           coalesce(p.momento, 0) mom
    from fichas f left join producao p on p.id = f.producao_id
    where f.obra_id = p_obra and f.tipo = 'viagens' and f.conferida and f.data between p_ini and p_fim)
  select v.contratada, v.placa, fo.id, sum(v.n)::int, sum(v.vol), sum(v.mom), fo.preco_km, fo.preco_km_unidade, round(sum(v.mom) * fo.preco_km, 2)
  from v left join lateral (select f2.id, f2.preco_km, f2.preco_km_unidade from fornecedores f2 where lower(f2.razao) = lower(v.contratada) limit 1) fo on true
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  group by v.contratada, v.placa, fo.id, fo.preco_km, fo.preco_km_unidade
$$;

-- produção do dia × horas extras da equipe (só totais: nenhum dado individual de ponto sai daqui)
create function prod_he(p_obra uuid, p_ini date, p_fim date) returns table (data date, equipe text, pessoas int, he_total numeric, he_media numeric, producao numeric, unidades text)
language sql stable security definer set search_path = public as $$
  select pd.data, e.nome, count(*)::int, sum(pd.he50 + pd.he100), round(sum(pd.he50 + pd.he100) / count(*), 2),
         (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = p_obra and p.data = pd.data and lower(p.frente) = lower(e.nome)),
         (select string_agg(distinct p.unidade, ', ') from producao p where p.obra_id = p_obra and p.data = pd.data and lower(p.frente) = lower(e.nome))
  from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id join equipes e on e.id = c.equipe_id
  where pd.obra_id = p_obra and pd.data between p_ini and p_fim and pd.tipo in ('T','DT')
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by pd.data, e.nome
$$;

-- consumo de materiais: taxa do planejamento (recurso por unidade, vinculado ao insumo) × taxa de campo (material aplicado ÷ produção)
create function consumo_materiais(p_obra uuid, p_ini date, p_fim date) returns table (
  servico text, insumo_id uuid, insumo text, unidade text, producao numeric, aplicado numeric, taxa_campo numeric, taxa_plano numeric, preco numeric, diferenca_qtd numeric, diferenca_valor numeric)
language sql stable security definer set search_path = public as $$
  with ap as (select p.servico, p.insumo_id, sum(p.quantidade) prod, sum(p.material_qtd) mat from producao p
              where p.obra_id = p_obra and p.data between p_ini and p_fim and p.insumo_id is not null and coalesce(p.material_qtd, 0) > 0 group by 1, 2),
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

revoke execute on function ficha_conferir_ext(uuid, numeric, text, text, jsonb), carreteiros_resumo(uuid, date, date), prod_he(uuid, date, date), consumo_materiais(uuid, date, date) from public, anon;
grant execute on function ficha_conferir_ext(uuid, numeric, text, text, jsonb), carreteiros_resumo(uuid, date, date), prod_he(uuid, date, date), consumo_materiais(uuid, date, date) to authenticated;
