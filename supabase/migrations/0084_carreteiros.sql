-- Carreteiros: cadastro de veículos de terceiros (placa, prefixo, volume, modalidade de pagamento), resumo por viagem,
-- momento, diária ou hora, relatórios por cascalheira e por escavadeira, e medição do terceiro sugerida pelas viagens e pela produção.

create table veiculos_terceiros (
  id uuid primary key default gen_random_uuid(),
  fornecedor_id uuid not null references fornecedores(id),
  placa text not null unique check (placa = upper(trim(placa)) and length(placa) >= 3),
  prefixo text, descricao text,
  cubagem_m3 numeric check (cubagem_m3 is null or cubagem_m3 > 0),
  modalidade text not null default 'momento' check (modalidade in ('momento','viagem','diaria','hora')),
  preco numeric not null default 0 check (preco >= 0),
  ativo boolean not null default true
);
grant select, insert, update, delete on veiculos_terceiros to authenticated;
alter table veiculos_terceiros enable row level security;
create policy sel on veiculos_terceiros for select to authenticated using (not eh('pendente'));
create policy esc on veiculos_terceiros for all to authenticated using (eh('diretor','engenheiro','controller','adm_equip')) with check (eh('diretor','engenheiro','controller','adm_equip'));
create trigger trg_audit after insert or update or delete on veiculos_terceiros for each row execute function fn_audit();

drop function carreteiros_resumo(uuid, date, date);
create function carreteiros_resumo(p_obra uuid, p_ini date, p_fim date) returns table (
  contratada text, placa text, fornecedor_id uuid, viagens integer, volume numeric, momento numeric, preco_km numeric, unidade text, valor numeric,
  veiculo_id uuid, modalidade text, dias integer, horas numeric)
language sql stable security definer set search_path = public as $$
  with fx as (
    select f.id, f.data, f.cabecalho, p.momento,
           (select vt.id from veiculos_terceiros vt where vt.id::text = f.cabecalho->>'veiculo_id' or vt.placa = upper(trim(coalesce(f.cabecalho->>'placa', ''))) order by (vt.id::text = f.cabecalho->>'veiculo_id') desc limit 1) vid
    from fichas f left join producao p on p.id = f.producao_id
    where f.obra_id = p_obra and f.tipo = 'viagens' and f.conferida and f.data between p_ini and p_fim),
  v as (
    select fx.data, vt.id vid, coalesce(fo.razao, nullif(trim(fx.cabecalho->>'contratada'), ''), 'Sem contratada') contratada,
           coalesce(vt.placa, upper(coalesce(nullif(trim(fx.cabecalho->>'placa'), ''), '—'))) placa,
           (select count(*) from ficha_linhas l where l.ficha_id = fx.id)::int n,
           (select count(*) from ficha_linhas l where l.ficha_id = fx.id) * coalesce(nullif(fx.cabecalho->>'capacidade', '')::numeric, vt.cubagem_m3, 0) vol,
           coalesce(fx.momento, 0) mom, coalesce(nullif(fx.cabecalho->>'h_trab', '')::numeric, 0) h,
           coalesce(vt.fornecedor_id, (select f2.id from fornecedores f2 where lower(f2.razao) = lower(trim(fx.cabecalho->>'contratada')) limit 1)) forn,
           coalesce(vt.modalidade, 'momento') modal, vt.preco vpreco
    from fx left join veiculos_terceiros vt on vt.id = fx.vid left join fornecedores fo on fo.id = vt.fornecedor_id),
  g as (
    select v.contratada, v.placa, v.forn, v.vid, v.modal, sum(v.n)::int n, sum(v.vol) vol, sum(v.mom) mom, count(distinct v.data)::int dias, sum(v.h) h,
           case when v.modal = 'momento' then coalesce(nullif(max(v.vpreco), 0), (select f3.preco_km from fornecedores f3 where f3.id = v.forn)) else coalesce(max(v.vpreco), 0) end preco,
           (select f3.preco_km_unidade from fornecedores f3 where f3.id = v.forn) un
    from v group by v.contratada, v.placa, v.forn, v.vid, v.modal)
  select g.contratada, g.placa, g.forn, g.n, g.vol, g.mom, g.preco,
         case g.modal when 'viagem' then 'viagem' when 'diaria' then 'diária' when 'hora' then 'hora' else coalesce(g.un, 'm³·km') end,
         round(case g.modal when 'viagem' then g.n when 'diaria' then g.dias when 'hora' then g.h else g.mom end * g.preco, 2),
         g.vid, g.modal, g.dias, g.h
  from g where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  order by 1, 2
$$;

-- volume e momento por cascalheira / jazida (destino) e produção por equipamento de carga (escavadeira)
create function viagens_relatorio(p_obra uuid, p_ini date, p_fim date) returns table (grupo text, nome text, material text, fichas integer, viagens integer, volume numeric, momento numeric, horas_carga numeric, m3_hora numeric)
language sql stable security definer set search_path = public as $$
  with fx as (
    select f.cabecalho c, (select count(*) from ficha_linhas l where l.ficha_id = f.id)::int n, coalesce(p.momento, 0) mom
    from fichas f left join producao p on p.id = f.producao_id
    where f.obra_id = p_obra and f.tipo = 'viagens' and f.conferida and f.data between p_ini and p_fim),
  b as (select fx.*, fx.n * coalesce(nullif(fx.c->>'capacidade', '')::numeric, 0) vol, coalesce(nullif(fx.c->>'h_carga', '')::numeric, 0) hc from fx),
  u as (
    select 'destino'::text grupo, coalesce(nullif(trim(b.c->>'destino'), ''), 'Sem destino informado') nome, nullif(trim(b.c->>'material'), '') material, b.n, b.vol, b.mom, 0::numeric hc from b
    union all
    select 'carga', coalesce(nullif(upper(trim(b.c->>'carga')), ''), 'Sem equipamento de carga informado'), null, b.n, b.vol, b.mom, b.hc from b)
  select u.grupo, u.nome, string_agg(distinct u.material, ', '), count(*)::int, sum(u.n)::int, sum(u.vol), sum(u.mom), sum(u.hc), round(sum(u.vol) / nullif(sum(u.hc), 0), 2)
  from u where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by u.grupo, u.nome order by 1, 2
$$;

-- item do contrato de terceiro diz de onde vem a quantidade da medição
alter table terc_itens add column base text check (base in ('viagens','momento','volume','diarias','horas','producao'));
create function terc_sugestao(p_medicao uuid) returns table (item_id uuid, quantidade numeric, origem text)
language sql stable security definer set search_path = public as $$
  with m as (select tm.*, c.fornecedor_id from terc_medicoes tm join terc_contratos c on c.id = tm.contrato_id where tm.id = p_medicao),
  car as (select coalesce(sum(r.viagens), 0) viagens, coalesce(sum(r.momento), 0) momento, coalesce(sum(r.volume), 0) volume, coalesce(sum(r.dias), 0) dias, coalesce(sum(r.horas), 0) horas
          from m, carreteiros_resumo(m.obra_id, m.competencia, (m.competencia + interval '1 month - 1 day')::date) r where r.fornecedor_id = m.fornecedor_id)
  select i.id,
         round(case i.base when 'viagens' then car.viagens when 'momento' then car.momento when 'volume' then car.volume when 'diarias' then car.dias when 'horas' then car.horas
               else (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = m.obra_id and p.servico = i.servico and lower(coalesce(p.unidade, '')) = lower(coalesce(i.unidade, ''))
                     and p.data between m.competencia and (m.competencia + interval '1 month - 1 day')::date) end, 4),
         case i.base when 'producao' then 'produção do mês no serviço ' || i.servico else 'fichas de viagens conferidas do mês' end
  from m join terc_itens i on i.contrato_id = m.contrato_id cross join car
  where i.base is not null and acesso_obra(m.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

revoke execute on function carreteiros_resumo(uuid, date, date), viagens_relatorio(uuid, date, date), terc_sugestao(uuid) from public, anon;
grant execute on function carreteiros_resumo(uuid, date, date), viagens_relatorio(uuid, date, date), terc_sugestao(uuid) to authenticated;
