-- "Funcionalidades necessárias" (seções 1, 3, 4 e 5) e fichas em papel do cliente:
--  · a ficha de controle de pesagem gera as entradas por ticket ao conferir (e reabrir desfaz);
--  · a distância de cada carga de CBUQ (usina → ponto de aplicação) paga o transporte da massa do ticket;
--  · obra localizada por quilômetro: a liberação de frente da topografia é gravada em estaca.

-- 1. entrada por ticket com a ficha como origem
alter table entradas_material add column ficha_id uuid references fichas(id);
create index ix_entradas_material_ficha_id_fkey on entradas_material (ficha_id) where ficha_id is not null;

-- 2. distância da carga de um ticket: média, ponderada pelo peso, dos pontos de aplicação lançados na ficha de aplicação do dia
create function cbuq_dist_ticket(p_obra uuid, p_data date, p_ticket text) returns numeric
language sql stable set search_path = public as $$
  select case when sum(x.w) > 0 then round(sum(x.w * x.d) / sum(x.w), 3) end
  from (select coalesce(nullif(replace(a.dados->>'peso', ',', '.'), '')::numeric, 0) w, nullif(a.dados->>'dist_km', '')::numeric d
        from fichas fa join ficha_linhas a on a.ficha_id = fa.id
        where fa.obra_id = p_obra and fa.tipo = 'aplicacao' and fa.conferida and fa.data = p_data
          and coalesce(trim(p_ticket), '') <> '' and trim(a.dados->>'ticket') = trim(p_ticket) and nullif(a.dados->>'dist_km', '') is not null) x
$$;
revoke execute on function cbuq_dist_ticket(uuid, date, text) from public, anon, authenticated;

do $m$
declare d text; a text; b text;
begin
  -- ficha_conferir_ext: fator km → estaca e entradas por ticket da pesagem
  d := pg_get_functiondef('ficha_conferir_ext(uuid,numeric,text,text,jsonb)'::regprocedure);
  a := 'pint jsonb := p_extra->''pintura'';';
  if position(a in d) = 0 then raise exception 'ficha_conferir_ext: declaração não encontrada'; end if;
  d := replace(d, a, a || ' v_fk numeric := 1;');
  a := '  select * into f from fichas where id = p_id;';
  if position(a in d) = 0 then raise exception 'ficha_conferir_ext: leitura da ficha não encontrada'; end if;
  d := replace(d, a, a || E'\n  select case when o.localiza_por = ''km'' then 1000 / coalesce(nullif(o.estaca_m, 0), 20) else 1 end into v_fk from obras o where o.id = f.obra_id;');
  a := 'nullif(replace(l.dados->>''estaca_ini'', '','', ''.''), '''')::numeric, nullif(replace(l.dados->>''estaca_fim'', '','', ''.''), '''')::numeric, f.data,';
  if position(a in d) = 0 then raise exception 'ficha_conferir_ext: liberação da topografia não encontrada'; end if;
  d := replace(d, a, 'round(nullif(replace(l.dados->>''estaca_ini'', '','', ''.''), '''')::numeric * v_fk, 4), round(nullif(replace(l.dados->>''estaca_fim'', '','', ''.''), '''')::numeric * v_fk, 4), f.data,');
  a := E'  return pid;\nend';
  if position(a in d) = 0 then raise exception 'ficha_conferir_ext: fim da função não encontrado'; end if;
  b := $x$  -- controle de pesagem: cada pesagem vira uma entrada por ticket (fornecedor, material e depósito escolhidos na ficha)
  if jsonb_array_length(coalesce(p_extra->'tickets', '[]')) > 0 then
    if f.tipo <> 'pesagem' then raise exception 'Só a ficha de controle de pesagem gera entradas por ticket.'; end if;
    if nullif(p_extra->'ticket_cab'->>'fornecedor_id', '') is null or nullif(p_extra->'ticket_cab'->>'insumo_id', '') is null or nullif(p_extra->'ticket_cab'->>'deposito_id', '') is null then
      raise exception 'Para gerar as entradas por ticket, informe o fornecedor, o material e o depósito.'; end if;
    if not exists (select 1 from insumos i where i.id = (p_extra->'ticket_cab'->>'insumo_id')::uuid and i.estoque) then raise exception 'O material escolhido não é controlado em estoque (Cadastros → Insumos).'; end if;
    select string_agg(distinct trim(e.v->>'ticket'), ', ') into v_un from jsonb_array_elements(p_extra->'tickets') e(v)
      where exists (select 1 from entradas_material em where em.obra_id = f.obra_id and em.fornecedor_id = (p_extra->'ticket_cab'->>'fornecedor_id')::uuid and em.ticket = trim(e.v->>'ticket'));
    if v_un is not null then raise exception 'Já existe entrada deste fornecedor com o ticket %: confira o número na ficha.', v_un; end if;
    insert into entradas_material (obra_id, data, ticket, fornecedor_id, insumo_id, quantidade, deposito_id, servico, placa, motorista, obs, ficha_id)
    select f.obra_id, f.data, trim(e.v->>'ticket'), (p_extra->'ticket_cab'->>'fornecedor_id')::uuid, (p_extra->'ticket_cab'->>'insumo_id')::uuid, round((e.v->>'quantidade')::numeric, 4),
           (p_extra->'ticket_cab'->>'deposito_id')::uuid, f.servico, nullif(trim(e.v->>'placa'), ''), nullif(trim(e.v->>'motorista'), ''),
           'Ficha de controle de pesagem' || coalesce(' · ' || nullif(trim(e.v->>'obs'), ''), ''), p_id
    from jsonb_array_elements(p_extra->'tickets') e(v);
  end if;
$x$;
  execute replace(d, a, b || a);

  -- ficha_reabrir: desfaz as entradas por ticket (se ainda não foram juntadas a uma nota)
  d := pg_get_functiondef('ficha_reabrir(uuid)'::regprocedure);
  a := '  perform set_config(''app.rpc'', ''1'', true);';
  if position(a in d) = 0 then raise exception 'ficha_reabrir: ponto de inserção não encontrado'; end if;
  d := replace(d, a, E'  if exists (select 1 from entradas_material em where em.ficha_id = p_id and em.compra_id is not null) then\n    raise exception ''Os tickets desta ficha já foram juntados a uma nota fiscal: solte os tickets da nota antes de reabrir a conferência.''; end if;\n' || a);
  a := 'delete from est_mov where ficha_id = p_id;';
  if position(a in d) = 0 then raise exception 'ficha_reabrir: limpeza não encontrada'; end if;
  execute replace(d, a, a || ' delete from entradas_material where ficha_id = p_id;');

  -- transporte da massa: a distância de cada ticket é a da carga aplicada; sem ela, a distância única da ficha da usina
  d := pg_get_functiondef('carreteiros_resumo(uuid,date,date)'::regprocedure);
  a := 'sum(coalesce(nullif(l.dados->>''bruto'', '''')::numeric, 0) - coalesce(nullif(l.dados->>''tara'', '''')::numeric, 0)) * coalesce(nullif(f.cabecalho->>''dmt'', '''')::numeric, 0),';
  if position(a in d) = 0 then raise exception 'carreteiros_resumo: momento da massa não encontrado'; end if;
  execute replace(d, a, 'sum((coalesce(nullif(l.dados->>''bruto'', '''')::numeric, 0) - coalesce(nullif(l.dados->>''tara'', '''')::numeric, 0)) * coalesce(cbuq_dist_ticket(f.obra_id, f.data, l.dados->>''ticket''), nullif(f.cabecalho->>''dmt'', '''')::numeric, 0)),');

  d := pg_get_functiondef('viagens_relatorio(uuid,date,date)'::regprocedure);
  a := 'coalesce(nullif(f.cabecalho->>''dmt'', '''')::numeric, 0) dmt';
  if position(a in d) = 0 then raise exception 'viagens_relatorio: distância da massa não encontrada'; end if;
  d := replace(d, a, 'sum((coalesce(nullif(l.dados->>''bruto'', '''')::numeric, 0) - coalesce(nullif(l.dados->>''tara'', '''')::numeric, 0)) * coalesce(cbuq_dist_ticket(f.obra_id, f.data, l.dados->>''ticket''), nullif(f.cabecalho->>''dmt'', '''')::numeric, 0)) mom');
  a := 'x.n, x.t, x.t * x.dmt, 0';
  if position(a in d) = 0 then raise exception 'viagens_relatorio: momento da massa não encontrado'; end if;
  execute replace(d, a, 'x.n, x.t, x.mom, 0');
end $m$;
