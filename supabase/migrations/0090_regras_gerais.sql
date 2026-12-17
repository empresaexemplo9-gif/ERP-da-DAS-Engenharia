-- Regras gerais: o diretor lança, altera ou exclui em mês fechado com justificativa (sem reabrir o mês),
-- e a exclusão com motivo passa a valer para mais tabelas. Retenções por NF para a contabilidade.

-- 1. diretor em mês fechado: produção, apontamento de equipamento e lançamento de custo, sempre com justificativa na auditoria
create function diretor_mes_fechado(p_tabela text, p_op text, p_id uuid, p_dados jsonb, p_motivo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare cols text; v_id uuid; n int; proib text[] := array['id','created_by','criado_por_nome','created_at','cancelado_por','cancelado_em','aprovacao','aprovado_por','aprovado_em'];
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor altera mês fechado.'; end if;
  if p_tabela not in ('producao','equip_apontamentos','lancamentos_custo') then raise exception 'Tabela não permitida.'; end if;
  if p_op not in ('incluir','alterar','excluir') then raise exception 'Operação inválida.'; end if;
  if length(coalesce(trim(p_motivo), '')) < 10 then raise exception 'Escreva a justificativa da alteração em mês fechado (ao menos 10 caracteres).'; end if;
  select string_agg(quote_ident(c.column_name), ', ') into cols from information_schema.columns c
   where c.table_schema = 'public' and c.table_name = p_tabela and c.is_generated = 'NEVER' and p_dados ? c.column_name and c.column_name <> all(proib);
  if p_op <> 'excluir' and cols is null then raise exception 'Nenhum campo informado.'; end if;
  perform set_config('app.rpc', '1', true);
  perform set_config('app.motivo', 'Mês fechado, pelo diretor: ' || trim(p_motivo), true);
  if p_op = 'incluir' then
    execute format('insert into %I (%s) select %s from jsonb_populate_record(null::%I, $1) returning id', p_tabela, cols, cols, p_tabela) using p_dados into v_id;
  elsif p_op = 'alterar' then
    execute format('update %I t set (%s) = (select %s from jsonb_populate_record(t, $1)) where t.id = $2', p_tabela, cols, cols) using p_dados, p_id;
    get diagnostics n = row_count; v_id := p_id;
    if n = 0 then raise exception 'Registro não encontrado.'; end if;
  else
    execute format('delete from %I where id = $1', p_tabela) using p_id;
    get diagnostics n = row_count; v_id := p_id;
    if n = 0 then raise exception 'Registro não encontrado.'; end if;
  end if;
  perform set_config('app.rpc', '', true);
  perform set_config('app.motivo', '', true);
  return v_id;
end $$;
revoke execute on function diretor_mes_fechado(text, text, uuid, jsonb, text) from public, anon;
grant execute on function diretor_mes_fechado(text, text, uuid, jsonb, text) to authenticated;

-- 2. exclusão com motivo em mais tabelas
create trigger trg_excl_motivo before delete on contrato_itens for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on alojamentos for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on caixa_reposicoes for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on fin_movimentos for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on comb_cartao for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on terc_contratos for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on alim_taxas for each row execute function fn_exclusao_motivo();
create or replace function excluir_com_motivo(p_tabela text, p_id uuid, p_motivo text) returns void
language plpgsql set search_path = public as $$
declare n int;
begin
  if p_tabela not in ('producao','equip_apontamentos','contrato_itens','alojamentos','caixa_reposicoes','fin_movimentos','comb_cartao','terc_contratos','alim_taxas') then raise exception 'Tabela não permitida.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da exclusão.'; end if;
  perform set_config('app.motivo', 'Exclusão: ' || trim(p_motivo), true);
  execute format('delete from %I where id = $1', p_tabela) using p_id;
  get diagnostics n = row_count;
  perform set_config('app.motivo', '', true);
  if n = 0 then raise exception 'Registro não encontrado ou sem permissão para excluir.'; end if;
end $$;

-- 3. retenções por NF de medição, para a contabilidade
create function retencoes_nf(p_ini date, p_fim date, p_obra uuid default null) returns table (obra text, cliente text, competencia date, nf_numero text, nf_data date, valor_nf numeric,
  iss_ret numeric, inss_ret numeric, ir_ret numeric, pcc_ret numeric, glosa numeric, liquido numeric, vencimento date)
language sql stable security definer set search_path = public as $$
  select o.codigo, o.cliente, m.competencia, m.nf_numero, m.nf_data, f.valor, coalesce(n.iss_ret, 0), coalesce(n.inss_ret, 0), coalesce(n.ir_ret, 0), coalesce(n.pcc_ret, 0), coalesce(n.glosa, 0),
         f.valor - coalesce(n.iss_ret, 0) - coalesce(n.inss_ret, 0) - coalesce(n.ir_ret, 0) - coalesce(n.pcc_ret, 0) - coalesce(n.glosa, 0), n.vencimento
  from medicoes m join obras o on o.id = m.obra_id join v_faturamento f on f.medicao_id = m.id left join medicao_nf n on n.medicao_id = m.id
  where m.status = 'aprovada' and m.nf_data between p_ini and p_fim and (p_obra is null or m.obra_id = p_obra)
    and meu_perfil() in ('financeiro','diretor')
  order by m.nf_data, o.codigo
$$;
revoke execute on function retencoes_nf(date, date, uuid) from public, anon;
grant execute on function retencoes_nf(date, date, uuid) to authenticated;
