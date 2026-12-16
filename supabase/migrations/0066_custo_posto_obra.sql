-- EAR · Custo do material posto na obra: o item de frete da compra aponta para o material que ele transportou, e o relatório
-- soma o material e o frete para dar o custo por unidade entregue na obra

alter table compra_itens add column frete_insumo_id uuid references insumos(id);

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)', 'servico, cc, deposito_id, equipamento_id, ocorrencia_id)', 'servico, cc, deposito_id, equipamento_id, ocorrencia_id, frete_insumo_id)');
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)', 'nullif(x->>''ocorrencia_id'', '''')::uuid from jsonb_array_elements(p_itens) x;', 'nullif(x->>''ocorrencia_id'', '''')::uuid, nullif(x->>''frete_insumo_id'', '''')::uuid from jsonb_array_elements(p_itens) x;');

create function insumo_custo_posto(p_obra uuid, p_ini date, p_fim date) returns table (
  insumo_id uuid, insumo text, unidade text, quantidade numeric, valor_material numeric, valor_frete numeric, preco_unit numeric, frete_unit numeric, custo_posto numeric, frete_pct numeric)
language sql stable security definer set search_path = public as $$
  with m as (select ci.insumo_id, sum(ci.quantidade * coalesce(i.fator_conversao, 1)) q, sum(ci.valor_total) v
             from compra_itens ci join compras c on c.id = ci.compra_id join insumos i on i.id = ci.insumo_id
             where c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim and ci.insumo_id is not null and ci.frete_insumo_id is null group by 1),
       f as (select ci.frete_insumo_id insumo_id, sum(ci.valor_total) v from compra_itens ci join compras c on c.id = ci.compra_id
             where c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim and ci.frete_insumo_id is not null group by 1)
  select i.id, i.codigo || ' · ' || i.descricao, coalesce(i.unidade_consumo, i.unidade), coalesce(m.q, 0), coalesce(m.v, 0), coalesce(f.v, 0),
         round(m.v / nullif(m.q, 0), 4), round(coalesce(f.v, 0) / nullif(m.q, 0), 4), round((coalesce(m.v, 0) + coalesce(f.v, 0)) / nullif(m.q, 0), 4), round(100 * coalesce(f.v, 0) / nullif(m.v, 0), 1)
  from insumos i left join m on m.insumo_id = i.id left join f on f.insumo_id = i.id
  where (m.insumo_id is not null or f.insumo_id is not null) and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  order by 2
$$;
revoke execute on function insumo_custo_posto(uuid, date, date) from public, anon;
grant execute on function insumo_custo_posto(uuid, date, date) to authenticated;
