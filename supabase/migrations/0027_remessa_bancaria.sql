-- ERP DAS Engenharia · Arquivo de pagamento ao banco (remessa CNAB 240, padrão FEBRABAN)
-- O banco monta o arquivo com os pagamentos programados para uma data e uma conta. Entram os créditos em conta:
-- parcelas de compras (fornecedor), recibos de férias/13º/rescisão, DGP e, só para o diretor, a folha por colaborador.
-- Guias e boletos não entram (são pagos por código de barras). A baixa continua sendo feita no financeiro.

alter table fin_contas
  add column banco_codigo text check (banco_codigo ~ '^\d{3}$'),
  add column agencia_dv text, add column conta_dv text,
  add column convenio text,                       -- código do convênio de pagamentos, dado pelo banco
  add column titular_nome text, add column titular_cnpj text;
alter table fornecedores
  add column banco_codigo text check (banco_codigo ~ '^\d{3}$'),
  add column agencia text, add column conta text, add column conta_dv text;
alter table colaborador_privado
  add column banco_codigo text check (banco_codigo ~ '^\d{3}$'),
  add column agencia text, add column conta text, add column conta_dv text;

create table fin_remessas (
  id uuid primary key default gen_random_uuid(),
  conta_id uuid not null references fin_contas(id),
  data_pagamento date not null,
  sequencial int not null,                        -- número sequencial do arquivo (NSA), por conta
  qtd int not null, total numeric not null,
  itens jsonb not null,                           -- títulos incluídos (origem e identificador), sem dados bancários
  gerado_por text default meu_nome(), gerado_em timestamptz not null default now(),
  unique (conta_id, sequencial)
);
alter table fin_remessas enable row level security;
revoke all on fin_remessas from anon;
grant select on fin_remessas to authenticated;
create policy sel on fin_remessas for select to authenticated using (eh('financeiro','diretor'));   -- gravação só pela função

create function fin_remessa_gerar(p_conta uuid, p_data date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c fin_contas; v_seq int; v_linhas jsonb; v_fora jsonb; dig text;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor gera o arquivo de pagamento.'; end if;
  select * into c from fin_contas where id = p_conta;
  if not found then raise exception 'Conta não encontrada.'; end if;
  dig := regexp_replace(coalesce(c.titular_cnpj, ''), '\D', '', 'g');
  if c.banco_codigo is null or coalesce(c.agencia, '') = '' or coalesce(c.conta, '') = '' or coalesce(c.titular_nome, '') = '' or length(dig) <> 14 then
    raise exception 'Complete o cadastro da conta "%": código do banco, agência, conta, nome e CNPJ do titular (e o convênio, se o banco exigir).', c.nome; end if;

  with t as (select * from fin_titulos(null) f where f.tipo = 'pagar' and f.situacao = 'programado' and f.programado_para = p_data and f.conta_id = p_conta),
  det as (
    select t.origem, t.origem_id, '20' servico, fo.razao nome, fo.cnpj doc, fo.banco_codigo, fo.agencia, fo.conta, fo.conta_dv, t.valor, t.documento ref
    from t join compra_parcelas p on t.origem = 'compra' and p.id::text = t.origem_id
    join compras co on co.id = p.compra_id join fornecedores fo on fo.id = co.fornecedor_id
    union all
    select t.origem, t.origem_id, '30', col.nome, pv.cpf, pv.banco_codigo, pv.agencia, pv.conta, pv.conta_dv, t.valor, t.descricao
    from t join folha_eventos e on t.origem = 'evento' and e.id::text = t.origem_id
    join colaboradores col on col.id = e.colaborador_id left join colaborador_privado pv on pv.colaborador_id = col.id
    union all
    select t.origem, t.origem_id, '30', col.nome, pv.cpf, pv.banco_codigo, pv.agencia, pv.conta, pv.conta_dv, t.valor, 'DGP'
    from t join dgp d on t.origem = 'dgp' and d.id::text = t.origem_id
    join colaboradores col on col.id = d.colaborador_id left join colaborador_privado pv on pv.colaborador_id = col.id
    union all   -- folha: uma linha por colaborador, só quando quem gera é o diretor (o financeiro não vê salário individual)
    select t.origem, t.origem_id || ':' || col.id, '30', col.nome, pv.cpf, pv.banco_codigo, pv.agencia, pv.conta, pv.conta_dv, fi.liquido, 'SALARIO ' || to_char(fi.competencia, 'MM/YYYY')
    from t join folha_itens fi on t.origem = 'folha' and fi.obra_id || ':' || fi.competencia = t.origem_id and fi.liquido > 0
    join colaboradores col on col.id = fi.colaborador_id left join colaborador_privado pv on pv.colaborador_id = col.id
    where meu_perfil() = 'diretor'),
  cls as (select d.*, regexp_replace(coalesce(d.doc, ''), '\D', '', 'g') docn,
                 d.banco_codigo is not null and coalesce(d.agencia, '') <> '' and coalesce(d.conta, '') <> '' and length(regexp_replace(coalesce(d.doc, ''), '\D', '', 'g')) in (11, 14) ok from det d)
  select coalesce((select jsonb_agg(jsonb_build_object('origem', origem, 'origem_id', origem_id, 'servico', servico, 'nome', nome, 'doc', docn, 'banco', banco_codigo,
                     'agencia', agencia, 'conta', conta, 'conta_dv', conta_dv, 'valor', valor, 'ref', ref) order by servico, nome, origem_id) from cls where ok), '[]'),
         coalesce((select jsonb_agg(x) from (
           select jsonb_build_object('descricao', nome || ' · ' || ref, 'valor', valor, 'motivo', 'Favorecido sem banco, agência, conta ou CPF/CNPJ no cadastro') x from cls where not ok
           union all
           select jsonb_build_object('descricao', t.descricao, 'valor', t.valor, 'motivo',
                    case when t.origem = 'folha' then 'Folha: o arquivo dos salários é gerado pelo diretor' else 'Guia ou boleto: pagar pelo código de barras no banco' end)
           from t where t.origem in ('avulso','guia_folha') or (t.origem = 'folha' and meu_perfil() <> 'diretor')) y), '[]')
    into v_linhas, v_fora;

  if jsonb_array_length(v_linhas) > 0 then
    perform 1 from fin_contas where id = p_conta for update;
    select coalesce(max(sequencial), 0) + 1 into v_seq from fin_remessas where conta_id = p_conta;
    insert into fin_remessas (conta_id, data_pagamento, sequencial, qtd, total, itens)
    select p_conta, p_data, v_seq, count(*), sum((x->>'valor')::numeric), jsonb_agg(jsonb_build_object('origem', x->>'origem', 'origem_id', x->>'origem_id', 'valor', x->'valor'))
    from jsonb_array_elements(v_linhas) x;
  end if;
  return jsonb_build_object('sequencial', v_seq, 'data', p_data, 'linhas', v_linhas, 'fora', v_fora,
    'conta', jsonb_build_object('nome', c.nome, 'banco', c.banco_codigo, 'banco_nome', c.banco, 'agencia', c.agencia, 'agencia_dv', c.agencia_dv, 'conta', c.conta, 'conta_dv', c.conta_dv,
                                'convenio', c.convenio, 'titular', c.titular_nome, 'cnpj', dig));
end $$;
revoke execute on function fin_remessa_gerar(uuid, date) from public, anon;
grant execute on function fin_remessa_gerar(uuid, date) to authenticated;
