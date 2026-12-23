-- Funcionalidades necessárias, seção 4: produção diária.
-- A ficha conferida passa a gravar na produção o trecho de cada linha (estacas, lado, largura, espessura, ticket),
-- a usina de origem e, na aplicação de CBUQ, a pintura de ligação lançada junto (área × taxa do laboratório).

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

alter table producao add column ficha_id uuid references fichas(id) on delete set null, add column usina_id uuid references depositos(id);
create index on producao (ficha_id) where ficha_id is not null;

-- trechos de um lançamento de produção: um por linha da ficha (a mesma viagem pode ter mais de um ponto de aplicação)
create table producao_trechos (
  id uuid primary key default gen_random_uuid(),
  producao_id uuid not null references producao(id) on delete cascade,
  ordem int not null default 1,
  lado text, estaca_ini numeric, estaca_fim numeric,
  largura numeric, espessura numeric,          -- metros
  quantidade numeric,                           -- na unidade do lançamento
  ticket text, placa text
);
create index on producao_trechos (producao_id);
revoke all on producao_trechos from anon, authenticated; grant select on producao_trechos to authenticated;
alter table producao_trechos enable row level security;
create policy sel on producao_trechos for select to authenticated using (exists (select 1 from producao p where p.id = producao_trechos.producao_id));
create trigger trg_audit after insert or update or delete on producao_trechos for each row execute function fn_audit();

-- lançamento que veio de ficha (o principal e o da pintura de ligação) só muda reabrindo a ficha
create or replace function fn_producao_ficha_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if (old.ficha_id is not null or exists (select 1 from fichas f where f.producao_id = old.id))
     and (tg_op = 'DELETE' or new.quantidade is distinct from old.quantidade or new.unidade is distinct from old.unidade or new.item_id is distinct from old.item_id
          or new.servico is distinct from old.servico or new.data is distinct from old.data or new.obra_id is distinct from old.obra_id) then
    raise exception 'Este lançamento veio de uma ficha do apontador conferida. Reabra a conferência da ficha para corrigir.'; end if;
  return coalesce(new, old);
end $$;

create or replace function ficha_conferir_ext(p_id uuid, p_qtd numeric, p_unidade text, p_obs text, p_extra jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare pid uuid; pid2 uuid; f fichas; x record; v_un text; v_q numeric := p_qtd; v_u text := p_unidade; pint jsonb := p_extra->'pintura';
begin
  select * into f from fichas where id = p_id;
  -- caminhão de terceiro desativado não recebe viagem
  if f.tipo = 'viagens' and exists (select 1 from veiculos_terceiros vt where not vt.ativo
       and (vt.id::text = f.cabecalho->>'veiculo_id' or vt.placa = upper(trim(coalesce(f.cabecalho->>'placa', ''))))) then
    raise exception 'O veículo desta ficha está inativo no cadastro de veículos de terceiros.'; end if;
  if f.tipo = 'viagens' and f.item_id is not null and coalesce((p_extra->>'momento')::numeric, 0) > 0 then
    select unidade into v_un from contrato_itens where id = f.item_id;
    if un_norm(v_un) in ('m3km', 'tkm') then v_q := (p_extra->>'momento')::numeric; v_u := v_un; end if;
  end if;
  if nullif(p_extra->>'usina_id', '') is not null and not exists (select 1 from depositos d where d.id = (p_extra->>'usina_id')::uuid and d.obra_id = f.obra_id) then raise exception 'Usina de outra obra.'; end if;
  pid := ficha_conferir(p_id, v_q, v_u, p_obs);
  if pid is not null then
    perform set_config('app.rpc', '1', true);
    update producao set ficha_id = p_id, momento = coalesce((p_extra->>'momento')::numeric, momento), usina_id = nullif(p_extra->>'usina_id', '')::uuid where id = pid;
    -- trecho de cada linha da ficha
    insert into producao_trechos (producao_id, ordem, lado, estaca_ini, estaca_fim, largura, espessura, quantidade, ticket, placa)
    select pid, e.ord, nullif(trim(e.v->>'lado'), ''), (e.v->>'estaca_ini')::numeric, (e.v->>'estaca_fim')::numeric, (e.v->>'largura')::numeric, (e.v->>'espessura')::numeric, (e.v->>'quantidade')::numeric,
           nullif(trim(e.v->>'ticket'), ''), nullif(trim(e.v->>'placa'), '')
    from jsonb_array_elements(coalesce(p_extra->'trechos', '[]')) with ordinality e(v, ord)
    where (e.v->>'estaca_ini') is not null or (e.v->>'estaca_fim') is not null;
    update producao p set estaca_ini = s.e1, estaca_fim = s.e2, lado = coalesce(s.lado, p.lado), largura = coalesce(s.larg, p.largura), espessura = coalesce(s.esp, p.espessura)
    from (select min(least(t.estaca_ini, t.estaca_fim)) e1, max(greatest(t.estaca_ini, t.estaca_fim)) e2, case when count(distinct t.lado) = 1 and count(t.lado) = count(*) then min(t.lado) end lado,
                 case when count(distinct t.largura) = 1 then min(t.largura) end larg, case when count(distinct t.espessura) = 1 then min(t.espessura) end esp
          from producao_trechos t where t.producao_id = pid) s
    where p.id = pid and s.e1 is not null;
    perform set_config('app.rpc', '', true);
  end if;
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
  -- pintura de ligação lançada junto com o asfalto: área aplicada no serviço da pintura e ligante = área × taxa do laboratório
  if pid is not null and pint is not null and nullif(pint->>'servico', '') is not null and coalesce((pint->>'area')::numeric, 0) > 0 then
    if nullif(pint->>'item_id', '') is not null then
      select unidade into v_un from contrato_itens where id = (pint->>'item_id')::uuid and obra_id = f.obra_id;
      if v_un is null or un_norm(v_un) <> 'm2' then raise exception 'O item do contrato da pintura de ligação precisa ser desta obra e medido em m².'; end if;
    end if;
    insert into producao (obra_id, data, servico, item_id, frente, quantidade, unidade, conferido, obs, ficha_id)
    values (f.obra_id, f.data, pint->>'servico', nullif(pint->>'item_id', '')::uuid, f.frente, round((pint->>'area')::numeric, 4), 'm²', meu_perfil() in ('engenheiro','diretor'),
            'Pintura de ligação lançada com a aplicação de CBUQ' || coalesce(' · taxa ' || nullif(pint->>'taxa', '') || ' L/m²', ''), p_id)
    returning id into pid2;
    perform set_config('app.rpc', '1', true);
    insert into producao_trechos (producao_id, ordem, lado, estaca_ini, estaca_fim, largura, quantidade)
    select pid2, e.ord, nullif(trim(e.v->>'lado'), ''), (e.v->>'estaca_ini')::numeric, (e.v->>'estaca_fim')::numeric, (e.v->>'largura')::numeric, (e.v->>'area')::numeric
    from jsonb_array_elements(coalesce(pint->'trechos', '[]')) with ordinality e(v, ord)
    where (e.v->>'estaca_ini') is not null or (e.v->>'estaca_fim') is not null;
    update producao p set estaca_ini = s.e1, estaca_fim = s.e2, lado = s.lado, largura = s.larg
    from (select min(least(t.estaca_ini, t.estaca_fim)) e1, max(greatest(t.estaca_ini, t.estaca_fim)) e2, case when count(distinct t.lado) = 1 and count(t.lado) = count(*) then min(t.lado) end lado,
                 case when count(distinct t.largura) = 1 then min(t.largura) end larg from producao_trechos t where t.producao_id = pid2) s
    where p.id = pid2 and s.e1 is not null;
    perform set_config('app.rpc', '', true);
    if nullif(pint->>'insumo_id', '') is not null and coalesce((pint->>'litros')::numeric, 0) > 0 then
      if nullif(pint->>'deposito_id', '') is not null and not exists (select 1 from depositos d where d.id = (pint->>'deposito_id')::uuid and d.obra_id = f.obra_id) then raise exception 'Depósito de outra obra.'; end if;
      insert into producao_materiais (producao_id, insumo_id, quantidade, deposito_id)
      values (pid2, (pint->>'insumo_id')::uuid, round((pint->>'litros')::numeric, 4), nullif(pint->>'deposito_id', '')::uuid);
    end if;
  end if;
  if f.tipo = 'topografia' then
    insert into frente_liberacoes (obra_id, servico, frente, estaca_ini, estaca_fim, data, obs, ficha_id)
    select f.obra_id, f.servico, f.frente, nullif(replace(l.dados->>'estaca_ini', ',', '.'), '')::numeric, nullif(replace(l.dados->>'estaca_fim', ',', '.'), '')::numeric, f.data,
           'Ficha de topografia: ' || trim(l.dados->>'liberado'), p_id
    from ficha_linhas l where l.ficha_id = p_id and coalesce(trim(l.dados->>'liberado'), '') <> '' order by l.ordem;
  end if;
  return pid;
end $$;

-- reabrir a ficha tira também o lançamento da pintura de ligação
select pg_temp._troca('ficha_reabrir(uuid)'::regprocedure,
  $a$if f.producao_id is not null then delete from producao where id = f.producao_id; end if;$a$,
  $a$if f.producao_id is not null then delete from producao where id = f.producao_id; end if;
  delete from producao where ficha_id = p_id;$a$);

-- tickets da usina no dia, para conferir se a soma aplicada de cada viagem fecha com a pesagem
create function usina_tickets_dia(p_obra uuid, p_data date)
returns table (ticket text, placa text, liquido numeric, faixa text, ficha_id uuid)
language sql stable security definer set search_path = public as $$
  select trim(l.dados->>'ticket'), upper(trim(coalesce(l.dados->>'placa', ''))),
         coalesce(nullif(replace(l.dados->>'bruto', ',', '.'), '')::numeric, 0) - coalesce(nullif(replace(l.dados->>'tara', ',', '.'), '')::numeric, 0),
         coalesce(nullif(trim(l.dados->>'faixa'), ''), f.cabecalho->>'faixa'), f.id
  from fichas f join ficha_linhas l on l.ficha_id = f.id
  where f.obra_id = p_obra and f.tipo = 'usina' and f.data = p_data and coalesce(trim(l.dados->>'ticket'), '') <> ''
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
$$;
revoke all on function usina_tickets_dia(uuid, date) from public, anon; grant execute on function usina_tickets_dia(uuid, date) to authenticated;
