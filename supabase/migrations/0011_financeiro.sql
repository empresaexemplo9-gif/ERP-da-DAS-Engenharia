-- ERP DAS Engenharia · M10 Financeiro
-- O financeiro não tem lançamento próprio de despesa: tudo o que ele paga nasce de compra, folha, recibo ou DGP
-- já aprovado. Os títulos são calculados a partir dessas origens; aqui ficam só a programação, a baixa e os bancos.

alter table obras add column prazo_recebimento_dias int not null default 30;
alter table obras add column caixa_fundo numeric not null default 0;

create table fin_contas (
  id uuid primary key default gen_random_uuid(),
  nome text not null unique,
  banco text, agencia text, conta text,
  saldo_inicial numeric not null default 0,
  data_saldo date not null default current_date,
  ativo boolean not null default true
);

-- títulos que não nascem de outra tela: guias de imposto, reposição do caixa da obra, outros
create table fin_avulsos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid references obras(id),
  tipo text not null default 'pagar' check (tipo in ('pagar','receber')),
  categoria text not null default 'guia' check (categoria in ('guia','reposicao_caixa','outro')),
  descricao text not null,
  favorecido text, documento text,
  vencimento date not null,
  valor numeric not null check (valor > 0),
  cancelado boolean not null default false,
  criado_por text default meu_nome(), criado_em timestamptz not null default now()
);

-- retenções e vencimento da NF de serviço da medição
create table medicao_nf (
  medicao_id uuid primary key references medicoes(id) on delete cascade,
  iss_ret numeric not null default 0, inss_ret numeric not null default 0, ir_ret numeric not null default 0,
  pcc_ret numeric not null default 0, glosa numeric not null default 0,
  vencimento date, obs text
);

-- estado financeiro de cada título: programação e baixa
create table fin_estado (
  origem text not null check (origem in ('compra','folha','evento','dgp','avulso','medicao')),
  origem_id text not null,
  obra_id uuid,
  programado_para date, conta_id uuid references fin_contas(id), forma text,
  pago_em date, valor_pago numeric, juros numeric not null default 0, multa numeric not null default 0, desconto numeric not null default 0,
  por text, em timestamptz,
  primary key (origem, origem_id)
);

create table fin_movimentos (
  id uuid primary key default gen_random_uuid(),
  conta_id uuid not null references fin_contas(id),
  data date not null,
  valor numeric not null check (valor <> 0),      -- positivo entra, negativo sai
  tipo text not null default 'outro' check (tipo in ('tarifa','transferencia','aporte','rendimento','outro')),
  descricao text not null,
  criado_por text default meu_nome()
);

create table fin_extrato (
  id uuid primary key default gen_random_uuid(),
  conta_id uuid not null references fin_contas(id) on delete cascade,
  data date not null, valor numeric not null, memo text, fitid text not null,
  conciliado boolean not null default false,
  ref_tipo text, ref_id text, conciliado_por text,
  unique (conta_id, fitid)
);

do $$ declare t text; begin
  foreach t in array array['fin_contas','fin_avulsos','medicao_nf','fin_estado','fin_movimentos','fin_extrato'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    if t <> 'fin_extrato' then execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t); end if;
  end loop;
end $$;
create policy sel on fin_contas for select to authenticated using (eh('financeiro','diretor'));
create policy esc on fin_contas for all to authenticated using (eh('financeiro','diretor')) with check (eh('financeiro','diretor'));
create policy sel on fin_avulsos for select to authenticated using (eh('financeiro','diretor'));
create policy ins on fin_avulsos for insert to authenticated with check (eh('financeiro','diretor'));
create policy upd on fin_avulsos for update to authenticated using (eh('financeiro','diretor')) with check (eh('financeiro','diretor'));
create policy sel on medicao_nf for select to authenticated using (eh('financeiro','diretor','engenheiro') and exists (select 1 from medicoes m where m.id = medicao_id));
create policy esc on medicao_nf for all to authenticated using (eh('financeiro','diretor')) with check (eh('financeiro','diretor'));
create policy sel on fin_estado for select to authenticated using (eh('financeiro','diretor'));     -- gravação só pelas RPCs
create policy sel on fin_movimentos for select to authenticated using (eh('financeiro','diretor'));
create policy ins on fin_movimentos for insert to authenticated with check (eh('financeiro','diretor'));
create policy del on fin_movimentos for delete to authenticated using (eh('financeiro','diretor'));
create policy sel on fin_extrato for select to authenticated using (eh('financeiro','diretor'));
create policy esc on fin_extrato for all to authenticated using (eh('financeiro','diretor')) with check (eh('financeiro','diretor'));

-- ---------------------------------------------------------------- títulos a pagar e a receber, de todas as origens
create function fin_titulos(p_obra uuid default null) returns table (
  origem text, origem_id text, tipo text, obra_id uuid, descricao text, favorecido text, documento text,
  vencimento date, valor numeric, situacao text, programado_para date, conta_id uuid, forma text,
  pago_em date, valor_pago numeric, juros numeric, multa numeric, desconto numeric)
language sql stable security definer set search_path = public as $$
  with base as (
    -- parcelas de compras: pendentes de aprovação (linha separada no fluxo) e aprovadas
    select 'compra'::text origem, p.id::text origem_id, 'pagar'::text tipo, c.obra_id,
           coalesce((select string_agg(i.descricao, ', ') from compra_itens i where i.compra_id = c.id), 'Compra') descricao,
           f.razao favorecido, c.tipo_doc || ' ' || c.numero || ' · parcela ' || p.numero documento, p.vencimento, p.valor,
           case when c.status in ('aguardando_engenheiro','aguardando_diretor','devolvida') then 'pendente_aprovacao' else 'aberto' end base_sit, p.pago_em legado
    from compra_parcelas p join compras c on c.id = p.compra_id join fornecedores f on f.id = c.fornecedor_id
    where c.status not in ('rascunho','cancelada')
    union all
    -- folha fechada: um título por obra e mês, com o total líquido (sem valores individuais)
    select 'folha', pp.obra_id || ':' || pp.competencia, 'pagar', pp.obra_id, 'Folha de ' || to_char(pp.competencia, 'MM/YYYY') || ' · salários líquidos',
           'Colaboradores', 'FOLHA ' || to_char(pp.competencia, 'MM/YYYY'), (pp.competencia + interval '1 month' + interval '4 days')::date,
           (select coalesce(sum(liquido), 0) from folha_itens fi where fi.obra_id = pp.obra_id and fi.competencia = pp.competencia), 'aberto', null
    from ponto_periodos pp where pp.status = 'folha_fechada'
    union all
    select 'evento', e.id::text, 'pagar', e.obra_id,
           case e.tipo when 'ferias' then 'Férias' when 'decimo1' then '13º · 1ª parcela' when 'decimo2' then '13º · 2ª parcela' else 'Rescisão' end, co.nome, co.chapa,
           case e.tipo when 'ferias' then e.data_ref - 2 when 'rescisao' then e.data_ref + 10 else e.data_ref end, e.liquido, 'aberto', e.pago_em
    from folha_eventos e join colaboradores co on co.id = e.colaborador_id where e.status in ('aprovado','pago') and e.liquido > 0
    union all
    select 'dgp', d.id::text, 'pagar', d.obra_id, 'DGP · ' || d.motivo, co.nome, co.chapa, d.aberto_em::date, d.valor_calculado, 'aberto', d.pago_em
    from dgp d join colaboradores co on co.id = d.colaborador_id where d.status in ('programado','pago') and d.valor_calculado > 0
    union all
    select 'avulso', a.id::text, a.tipo, a.obra_id, a.descricao, a.favorecido, a.documento, a.vencimento, a.valor, 'aberto', null
    from fin_avulsos a where not a.cancelado
    union all
    -- medição do cliente: prévia entra como previsão; NF emitida vira título pelo líquido das retenções
    select 'medicao', m.id::text, 'receber', m.obra_id, 'Medição de ' || to_char(m.competencia, 'MM/YYYY'), o.cliente,
           coalesce('NF ' || m.nf_numero, 'prévia'),
           case when m.status = 'aprovada' then coalesce(n.vencimento, m.nf_data + o.prazo_recebimento_dias)
                else (m.competencia + interval '1 month' + interval '14 days')::date + o.prazo_recebimento_dias end,
           vf.valor - coalesce(n.iss_ret + n.inss_ret + n.ir_ret + n.pcc_ret + n.glosa, 0),
           case when m.status = 'aprovada' then 'aberto' else 'previsto' end, null
    from medicoes m join obras o on o.id = m.obra_id join v_faturamento vf on vf.medicao_id = m.id left join medicao_nf n on n.medicao_id = m.id
  )
  select b.origem, b.origem_id, b.tipo, b.obra_id, b.descricao, b.favorecido, b.documento, b.vencimento, b.valor,
         case when coalesce(e.pago_em, b.legado) is not null then 'pago'
              when b.base_sit in ('pendente_aprovacao','previsto') then b.base_sit
              when e.programado_para is not null then 'programado' else 'aberto' end,
         e.programado_para, e.conta_id, e.forma, coalesce(e.pago_em, b.legado), coalesce(e.valor_pago, case when b.legado is not null then b.valor end),
         coalesce(e.juros, 0), coalesce(e.multa, 0), coalesce(e.desconto, 0)
  from base b left join fin_estado e on e.origem = b.origem and e.origem_id = b.origem_id
  where meu_perfil() in ('financeiro','diretor') and b.valor > 0 and (p_obra is null or b.obra_id = p_obra)
$$;

create function fin_programar(p_itens jsonb, p_data date, p_conta uuid, p_forma text) returns int
language plpgsql security definer set search_path = public as $$
declare x jsonb; t record; n int := 0;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor programa pagamentos.'; end if;
  if p_data is null or p_conta is null then raise exception 'Informe a data e a conta do pagamento.'; end if;
  perform set_config('app.rpc', '1', true);
  for x in select * from jsonb_array_elements(p_itens) loop
    select * into t from fin_titulos(null) f where f.origem = x->>'origem' and f.origem_id = x->>'origem_id';
    if not found or t.tipo <> 'pagar' or t.situacao not in ('aberto','programado') then
      raise exception 'Título não está disponível para programação (só entra o que já foi aprovado e ainda não foi pago).'; end if;
    insert into fin_estado (origem, origem_id, obra_id, programado_para, conta_id, forma, por, em)
    values (t.origem, t.origem_id, t.obra_id, p_data, p_conta, p_forma, meu_nome(), now())
    on conflict (origem, origem_id) do update set programado_para = p_data, conta_id = p_conta, forma = p_forma, por = meu_nome(), em = now();
    if t.origem = 'compra' then
      update compras set status = 'programada' where id = (select compra_id from compra_parcelas where id = t.origem_id::uuid) and status = 'aprovada';
    end if;
    n := n + 1;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

create function fin_baixar(p_origem text, p_id text, p_data date, p_conta uuid, p_valor numeric,
                           p_juros numeric default 0, p_multa numeric default 0, p_desconto numeric default 0, p_forma text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t record; cid uuid;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor registra pagamentos e recebimentos.'; end if;
  if p_data is null or p_conta is null or coalesce(p_valor, 0) <= 0 then raise exception 'Informe data, conta e valor.'; end if;
  if p_data > current_date then raise exception 'A data da baixa não pode ser futura.'; end if;
  select * into t from fin_titulos(null) f where f.origem = p_origem and f.origem_id = p_id;
  if not found or t.situacao not in ('aberto','programado') then
    raise exception 'Título não está disponível para baixa: precisa estar aprovado (ou com NF emitida) e ainda em aberto.'; end if;
  perform set_config('app.rpc', '1', true);
  insert into fin_estado (origem, origem_id, obra_id, conta_id, forma, pago_em, valor_pago, juros, multa, desconto, por, em)
  values (p_origem, p_id, t.obra_id, p_conta, p_forma, p_data, p_valor, coalesce(p_juros, 0), coalesce(p_multa, 0), coalesce(p_desconto, 0), meu_nome(), now())
  on conflict (origem, origem_id) do update set conta_id = p_conta, forma = coalesce(p_forma, fin_estado.forma), pago_em = p_data, valor_pago = p_valor,
    juros = coalesce(p_juros, 0), multa = coalesce(p_multa, 0), desconto = coalesce(p_desconto, 0), por = meu_nome(), em = now();
  if p_origem = 'compra' then
    update compra_parcelas set pago_em = p_data, banco = (select nome from fin_contas where id = p_conta) where id = p_id::uuid returning compra_id into cid;
    if not exists (select 1 from compra_parcelas where compra_id = cid and pago_em is null) then
      update compras set status = 'paga' where id = cid;
      insert into compra_eventos (compra_id, de, para, usuario, usuario_nome) values (cid, 'programada', 'paga', auth.uid(), meu_nome());
    end if;
  elsif p_origem = 'evento' then update folha_eventos set status = 'pago', pago_em = p_data where id = p_id::uuid;
  elsif p_origem = 'dgp' then update dgp set status = 'pago', pago_em = p_data where id = p_id::uuid;
  end if;
  perform set_config('app.rpc', '', true);
end $$;

create function fin_estornar(p_origem text, p_id text, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor estorna.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo do estorno.'; end if;
  if exists (select 1 from fin_extrato where ref_tipo = 'titulo' and ref_id = p_origem || ':' || p_id) then
    raise exception 'Esta baixa já está conciliada com o extrato. Desfaça a conciliação antes de estornar.'; end if;
  perform set_config('app.rpc', '1', true);
  perform set_config('app.motivo', 'Estorno: ' || p_motivo, true);
  update fin_estado set pago_em = null, valor_pago = null, juros = 0, multa = 0, desconto = 0, por = meu_nome(), em = now()
  where origem = p_origem and origem_id = p_id and pago_em is not null;
  if not found then raise exception 'Não há baixa a estornar neste título.'; end if;
  if p_origem = 'compra' then
    update compra_parcelas set pago_em = null, banco = null where id = p_id::uuid returning compra_id into cid;
    update compras set status = 'programada' where id = cid and status = 'paga';
  elsif p_origem = 'evento' then update folha_eventos set status = 'aprovado', pago_em = null where id = p_id::uuid;
  elsif p_origem = 'dgp' then update dgp set status = 'programado', pago_em = null where id = p_id::uuid;
  end if;
  perform set_config('app.rpc', '', true);
  perform set_config('app.motivo', '', true);
end $$;

-- despesas do caixa da obra ainda não repostas
create function caixa_a_repor(p_obra uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select case when meu_perfil() in ('financeiro','diretor') then
    coalesce((select sum(valor) from lancamentos_custo where obra_id = p_obra and origem = 'caixa' and not cancelado), 0)
    - coalesce((select sum(valor) from fin_avulsos where obra_id = p_obra and categoria = 'reposicao_caixa' and not cancelado), 0) end
$$;

revoke execute on all functions in schema public from public, anon;
grant execute on function fin_titulos(uuid), fin_programar(jsonb, date, uuid, text), fin_baixar(text, text, date, uuid, numeric, numeric, numeric, numeric, text),
  fin_estornar(text, text, text), caixa_a_repor(uuid) to authenticated;
