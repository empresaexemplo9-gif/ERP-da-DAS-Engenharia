-- EAR · Contábil, apoio ao fechamento: contas a pagar e a receber em aberto numa data (posição do fim do mês), com a data de origem
-- de cada título (emissão do documento, competência da folha, data da nota), para conferência com o razão de fornecedores e clientes

create function fin_titulo_emissao(p_origem text, p_id text) returns date
language sql stable security definer set search_path = public as $$
  select case p_origem
    when 'compra' then (select c.data_emissao from compra_parcelas p join compras c on c.id = p.compra_id where p.id::text = p_id)
    when 'folha' then (split_part(p_id, ':', 2)::date + interval '1 month - 1 day')::date
    when 'guia_folha' then (split_part(p_id, ':', 2)::date + interval '1 month - 1 day')::date
    when 'evento' then (select coalesce(e.aprovado_em::date, e.criado_em::date) from folha_eventos e where e.id::text = p_id)
    when 'dgp' then (select d.aberto_em::date from dgp d where d.id::text = p_id)
    when 'terceiro' then (select l.data from lancamentos_custo l where l.id::text = p_id)
    when 'locacao' then split_part(p_id, ':', 2)::date
    when 'terc_med' then (select (m.competencia + interval '1 month - 1 day')::date from terc_medicoes m where m.id::text = p_id)
    when 'avulso' then (select a.criado_em::date from fin_avulsos a where a.id::text = p_id)
    when 'medicao' then (select coalesce(m.nf_data, (m.competencia + interval '1 month - 1 day')::date) from medicoes m where m.id::text = p_id)
  end
$$;

create function ctb_apoio(p_data date, p_obra uuid default null) returns table (
  tipo text, origem text, obra_id uuid, descricao text, favorecido text, documento text, emissao date, vencimento date, valor numeric, vencido boolean)
language sql stable security definer set search_path = public as $$
  select t.tipo, t.origem, t.obra_id, t.descricao, t.favorecido, t.documento, e.d, t.vencimento, t.valor, t.vencimento < p_data
  from fin_titulos(p_obra) t
  cross join lateral (select fin_titulo_emissao(t.origem, split_part(t.origem_id, '#', 1)) d) e
  where t.situacao <> 'projetado' and t.origem not in ('projetado','custo_proj') and e.d <= p_data and (t.pago_em is null or t.pago_em > p_data)
    and meu_perfil() in ('financeiro','diretor')
  order by 1, 7, 5
$$;
revoke execute on function fin_titulo_emissao(text, text), ctb_apoio(date, uuid) from public, anon;
revoke execute on function fin_titulo_emissao(text, text) from authenticated;
grant execute on function ctb_apoio(date, uuid) to authenticated;
