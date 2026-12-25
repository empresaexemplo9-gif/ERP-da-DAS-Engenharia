-- Fichas de controle que movimentam o estoque. As fichas "Saídas de óleo de queima" e "Retirada de areia (areal)" eram só de
-- controle: o que elas registravam tinha de ser lançado de novo em Materiais e estoque. Agora, ao conferir, o controller escolhe
-- o insumo e o depósito e a quantidade sai (óleo de queima) ou entra (areia) no estoque, com a ficha como origem. Reabrir a
-- conferência desfaz o movimento. Sem insumo e depósito escolhidos, a ficha continua só de controle, como antes.
alter table est_mov add column ficha_id uuid references fichas(id) on delete cascade;
create index ix_est_mov_ficha_id_fkey on est_mov (ficha_id) where ficha_id is not null;
alter table est_mov drop constraint est_mov_tipo_check;
alter table est_mov add constraint est_mov_tipo_check check (tipo = any (array['requisicao', 'transferencia', 'inventario', 'abastecimento', 'ficha']));

CREATE OR REPLACE FUNCTION public.ficha_conferir_ext(p_id uuid, p_qtd numeric, p_unidade text, p_obs text, p_extra jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    update producao set ficha_id = p_id, momento = coalesce((p_extra->>'momento')::numeric, momento), usina_id = nullif(p_extra->>'usina_id', '')::uuid,
      equipamento_id = coalesce((select e.id from equipamentos e where e.id = nullif(p_extra->>'equipamento_id', '')::uuid and e.obra_id = f.obra_id), equipamento_id) where id = pid;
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
  -- ficha de controle que movimenta o estoque: saída de óleo de queima (quantidade negativa) e retirada de areia (entrada)
  for x in select * from jsonb_to_recordset(coalesce(p_extra->'estoque', '[]')) a(insumo_id uuid, quantidade numeric, deposito_id uuid) loop
    if x.insumo_id is null or x.deposito_id is null or coalesce(x.quantidade, 0) = 0 then continue; end if;
    if f.tipo not in ('oleo_queima', 'areia') then raise exception 'Este tipo de ficha não movimenta o estoque direto: informe o consumo em “Materiais consumidos”.'; end if;
    if (f.tipo = 'oleo_queima' and x.quantidade > 0) or (f.tipo = 'areia' and x.quantidade < 0) then raise exception 'Sentido do movimento não confere com o tipo da ficha.'; end if;
    if not exists (select 1 from depositos d where d.id = x.deposito_id and d.obra_id = f.obra_id) then raise exception 'Depósito de outra obra.'; end if;
    if not exists (select 1 from insumos i where i.id = x.insumo_id and i.estoque) then raise exception 'O insumo escolhido não é controlado em estoque (Cadastros → Insumos).'; end if;
    insert into est_mov (obra_id, deposito_id, insumo_id, data, tipo, quantidade, obs, ficha_id)
    values (f.obra_id, x.deposito_id, x.insumo_id, f.data, 'ficha', round(x.quantidade, 4),
            case f.tipo when 'oleo_queima' then 'Ficha de saídas de óleo de queima' else 'Ficha de retirada de areia' end || coalesce(' · ' || nullif(trim(f.frente), ''), ''), p_id);
  end loop;
  if f.tipo = 'topografia' then
    insert into frente_liberacoes (obra_id, servico, frente, estaca_ini, estaca_fim, data, obs, ficha_id)
    select f.obra_id, f.servico, f.frente, nullif(replace(l.dados->>'estaca_ini', ',', '.'), '')::numeric, nullif(replace(l.dados->>'estaca_fim', ',', '.'), '')::numeric, f.data,
           'Ficha de topografia: ' || trim(l.dados->>'liberado'), p_id
    from ficha_linhas l where l.ficha_id = p_id and coalesce(trim(l.dados->>'liberado'), '') <> '' order by l.ordem;
  end if;
  return pid;
end $function$;

CREATE OR REPLACE FUNCTION public.ficha_reabrir(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f fichas;
begin
  select * into f from fichas where id = p_id for update;
  if not found or not acesso_obra(f.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Ficha não encontrada.'; end if;
  if not f.conferida then raise exception 'A ficha não está conferida.'; end if;
  if mes_fechado(f.obra_id, f.data) then raise exception 'Mês fechado: a conferência não pode ser reaberta.'; end if;
  if f.producao_id is not null and exists (select 1 from medicao_itens mi join medicoes m on m.id = mi.medicao_id where mi.item_id = f.item_id and m.status = 'aprovada' and m.competencia >= date_trunc('month', f.data)) then
    raise exception 'Já existe medição aprovada deste item a partir deste mês; corrija pela produção diária.'; end if;
  perform set_config('app.rpc', '1', true);
  delete from equip_apontamentos where ficha_id = p_id; delete from frente_liberacoes where ficha_id = p_id; delete from est_mov where ficha_id = p_id;
  update fichas set conferida = false, conferida_por = null, conferida_em = null, producao_id = null where id = p_id;
  if f.producao_id is not null then delete from producao where id = f.producao_id; end if;
  delete from producao where ficha_id = p_id;
  perform set_config('app.rpc', '', true);
end $function$;
