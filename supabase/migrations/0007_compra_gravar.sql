-- Grava cabeçalho, itens e parcelas da compra numa única transação (ou grava tudo, ou nada)
-- e recusa nota fiscal em duplicidade. SECURITY INVOKER: RLS e bloqueios valem para quem chama.
create function compra_gravar(p_id uuid, p_obra uuid, p_cab jsonb, p_itens jsonb, p_parcelas jsonb) returns uuid
language plpgsql set search_path = public as $$
declare v uuid := p_id;
begin
  if jsonb_array_length(coalesce(p_itens, '[]')) = 0 then raise exception 'Inclua ao menos um item.'; end if;
  if jsonb_array_length(coalesce(p_parcelas, '[]')) = 0 then raise exception 'Informe as parcelas e vencimentos.'; end if;
  if exists (select 1 from jsonb_array_elements(p_itens) x where (x->>'quantidade')::numeric <= 0 or (x->>'valor_unit')::numeric < 0) then
    raise exception 'Quantidade deve ser maior que zero e valor unitário não pode ser negativo.'; end if;
  if exists (select 1 from compras c where c.obra_id = p_obra and c.fornecedor_id = (p_cab->>'fornecedor_id')::uuid
             and c.tipo_doc = p_cab->>'tipo_doc' and c.numero = p_cab->>'numero'
             and coalesce(c.serie, '') = coalesce(p_cab->>'serie', '') and c.status <> 'cancelada' and c.id is distinct from v) then
    raise exception 'Já existe compra lançada com este documento (% %) para este fornecedor nesta obra.', p_cab->>'tipo_doc', p_cab->>'numero'; end if;
  if v is null then
    insert into compras (obra_id, fornecedor_id, tipo_doc, numero, serie, data_emissao, obs)
    values (p_obra, (p_cab->>'fornecedor_id')::uuid, p_cab->>'tipo_doc', p_cab->>'numero', nullif(p_cab->>'serie', ''),
            (p_cab->>'data_emissao')::date, p_cab->>'obs') returning id into v;
  else
    update compras set fornecedor_id = (p_cab->>'fornecedor_id')::uuid, tipo_doc = p_cab->>'tipo_doc', numero = p_cab->>'numero',
           serie = nullif(p_cab->>'serie', ''), data_emissao = (p_cab->>'data_emissao')::date, obs = p_cab->>'obs' where id = v;
    if not found then raise exception 'Compra não encontrada ou sem permissão.'; end if;
    delete from compra_itens where compra_id = v;
    delete from compra_parcelas where compra_id = v;
  end if;
  insert into compra_itens (compra_id, insumo_id, descricao, quantidade, unidade, valor_unit, servico, cc)
  select v, nullif(x->>'insumo_id', '')::uuid, x->>'descricao', (x->>'quantidade')::numeric, coalesce(nullif(x->>'unidade', ''), 'un'),
         (x->>'valor_unit')::numeric, x->>'servico', x->>'cc' from jsonb_array_elements(p_itens) x;
  insert into compra_parcelas (compra_id, numero, vencimento, valor)
  select v, n, (x->>'vencimento')::date, (x->>'valor')::numeric from jsonb_array_elements(p_parcelas) with ordinality t(x, n);
  return v;
end $$;
revoke execute on function compra_gravar(uuid, uuid, jsonb, jsonb, jsonb) from public, anon;
grant execute on function compra_gravar(uuid, uuid, jsonb, jsonb, jsonb) to authenticated;
