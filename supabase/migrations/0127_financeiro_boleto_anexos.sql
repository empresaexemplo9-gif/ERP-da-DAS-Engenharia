-- Funcionalidades necessárias, seção 10: financeiro.
-- Fornecedor, dados bancários, item, mês de referência, centro de custo e observação na mesma tela; nota, boleto e fotos a um clique do lançamento;
-- conferência do valor do boleto com a soma das ordens de compra vinculadas; conciliação de um débito do extrato com vários títulos.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- ───────────── 10.3 nota, boleto e fotos do título ─────────────
create table fin_anexos (
  id uuid primary key default gen_random_uuid(),
  origem text not null, origem_id text not null check (position('#' in origem_id) = 0),
  obra_id uuid references obras(id) on delete cascade,
  tipo text not null check (tipo in ('nota','boleto','comprovante','foto','outro')),
  descricao text not null check (trim(descricao) <> ''), path text not null,
  por text default meu_nome(), em timestamptz not null default now()
);
create index ix_fin_anexos_titulo on fin_anexos (origem, origem_id);
create index ix_fin_anexos_obra_id_fkey on fin_anexos (obra_id);
revoke all on fin_anexos from anon, authenticated; grant select, insert, delete on fin_anexos to authenticated;
alter table fin_anexos enable row level security;
create policy sel on fin_anexos for select to authenticated using (eh('financeiro','diretor'));
create policy ins on fin_anexos for insert to authenticated with check (
  eh('financeiro','diretor') and path like coalesce(obra_id::text, '00000000-0000-0000-0000-000000000000') || '/financeiro/%');
create policy del on fin_anexos for delete to authenticated using (eh('financeiro','diretor'));
create function fn_fin_anexo() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then new.por := meu_nome(); new.em := now(); end if;   -- quem anexou e quando nunca vêm de fora
  return new;
end $$;
create trigger trg_0quem before insert on fin_anexos for each row execute function fn_fin_anexo();
create trigger trg_excl_motivo before delete on fin_anexos for each row execute function fn_exclusao_motivo();   -- remover anexo pede motivo, como no resto do sistema
create trigger trg_audit after insert or update or delete on fin_anexos for each row execute function fn_audit();

-- observação do financeiro no título (a observação da compra, da medição ou do fechamento continua vindo da origem)
create table fin_obs (
  origem text not null, origem_id text not null, obs text not null, por text, em timestamptz not null default now(),
  primary key (origem, origem_id)
);
revoke all on fin_obs from anon, authenticated; grant select on fin_obs to authenticated;
alter table fin_obs enable row level security;
create policy sel on fin_obs for select to authenticated using (eh('financeiro','diretor'));
create trigger trg_audit after insert or update or delete on fin_obs for each row execute function fn_audit();

create function fin_obs_gravar(p_origem text, p_id text, p_obs text) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor anota no título.'; end if;
  if position('#' in p_id) > 0 then raise exception 'Anote no título, não na baixa parcial.'; end if;
  if not exists (select 1 from fin_titulos(null) t where t.origem = p_origem and t.origem_id = p_id) then raise exception 'Título não encontrado.'; end if;
  if coalesce(trim(p_obs), '') = '' then delete from fin_obs where origem = p_origem and origem_id = p_id;
  else insert into fin_obs (origem, origem_id, obs, por) values (p_origem, p_id, trim(p_obs), meu_nome())
       on conflict (origem, origem_id) do update set obs = excluded.obs, por = meu_nome(), em = now();
  end if;
end $$;
revoke all on function fin_obs_gravar(text, text, text) from public, anon; grant execute on function fin_obs_gravar(text, text, text) to authenticated;

-- ───────────── 10.2 fornecedor, dados bancários, mês de referência, centro de custo, itens e ordens de compra de cada título ─────────────
create function fin_banco_txt(p_pix_tipo text, p_pix_chave text, p_doc text, p_banco text, p_agencia text, p_conta text, p_dv text) returns text
language sql immutable set search_path = public as $$
  select nullif(concat_ws(' · ',
    case when p_pix_tipo is not null then 'PIX ' || case p_pix_tipo when 'cpf_cnpj' then 'CPF/CNPJ' when 'telefone' then 'telefone' when 'email' then 'e-mail' else 'chave aleatória' end
         || ': ' || coalesce(nullif(trim(p_pix_chave), ''), p_doc, '—') end,
    case when p_banco is not null and coalesce(p_agencia, '') <> '' and coalesce(p_conta, '') <> ''
         then 'Banco ' || p_banco || ' · ag. ' || p_agencia || ' · conta ' || p_conta || coalesce('-' || nullif(p_dv, ''), '') end), '') $$;
revoke all on function fin_banco_txt(text, text, text, text, text, text, text) from public, anon, authenticated;

create function fin_titulos_info(p_obra uuid default null)
returns table (origem text, origem_id text, doc text, banco text, referencia date, periodo text, cc text, servico text, obs text, grupo text, itens jsonb, ordens jsonb, docs jsonb)
language sql stable security definer set search_path = public as $$
  with fb as (select f.id, f.cnpj, fin_banco_txt(f.pix_tipo, f.pix_chave, f.cnpj, f.banco_codigo, f.agencia, f.conta, f.conta_dv) banco from fornecedores f),
  rq as (select q.id, q.fechamento_id, q.medicao_id, q.equip_medicao_id, q.efeito, q.servico, q.cc, q.numero,
                jsonb_build_object('tipo', 'requisicao', 'numero', 'R-' || lpad(q.numero::text, 4, '0'), 'data', q.data, 'descricao', q.descricao, 'valor', q.valor, 'efeito', q.efeito) j,
                (select jsonb_agg(jsonb_build_object('tipo', 'foto', 'rotulo', 'R-' || lpad(q.numero::text, 4, '0') || ' · ' || a.descricao, 'bucket', 'anexos', 'path', a.path) order by a.em)
                 from anexos_doc a where a.tipo = 'requisicao' and a.ref_id = q.id) d
         from requisicoes q where q.status in ('aprovada','atendida')),
  x as (
    -- parcela de compra: a nota é a ordem de compra
    select 'compra'::text origem, p.id::text origem_id, c.obra_id, fb.cnpj doc, fb.banco, coalesce(c.competencia, date_trunc('month', c.data_emissao)::date) referencia, null::text periodo,
           (select string_agg(distinct i.cc, ', ') from compra_itens i where i.compra_id = c.id) cc, (select string_agg(distinct i.servico, ', ') from compra_itens i where i.compra_id = c.id) servico,
           nullif(trim(c.obs), '') obs, 'compra:' || c.id grupo,
           (select jsonb_agg(jsonb_build_object('descricao', i.descricao, 'quantidade', i.quantidade, 'unidade', i.unidade, 'valor', i.valor_total, 'servico', i.servico, 'cc', i.cc) order by i.descricao, i.id)
            from compra_itens i where i.compra_id = c.id) itens,
           jsonb_build_array(jsonb_build_object('tipo', 'compra', 'numero', c.tipo_doc || ' ' || c.numero, 'data', c.data_emissao,
             'descricao', 'parcela ' || p.numero || ' de ' || (select count(*) from compra_parcelas z where z.compra_id = c.id), 'valor', p.valor)) ordens,
           case when c.anexo_path is not null then jsonb_build_array(jsonb_build_object('tipo', 'nota', 'rotulo', c.tipo_doc || ' ' || c.numero, 'bucket', 'anexos', 'path', c.anexo_path)) end docs
    from compra_parcelas p join compras c on c.id = p.compra_id join fb on fb.id = c.fornecedor_id
    where c.status not in ('rascunho','cancelada')
    union all
    -- medição de terceiro aprovada
    select 'terc_med', m.id::text, m.obra_id, fb.cnpj, fb.banco, m.competencia, to_char(m.ini, 'DD/MM/YYYY') || ' a ' || to_char(m.fim, 'DD/MM/YYYY'),
           (select string_agg(distinct i.cc, ', ') from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = m.id),
           (select string_agg(distinct i.servico, ', ') from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = m.id),
           case when m.aceite_em is not null then 'Assinada pelo terceiro: ' || m.aceite_nome || ' em ' || to_char(m.aceite_em at time zone 'America/Sao_Paulo', 'DD/MM/YYYY') end, 'terc_med:' || m.id,
           (select jsonb_agg(jsonb_build_object('descricao', i.descricao, 'quantidade', mi.quantidade, 'unidade', i.unidade, 'valor', round(mi.quantidade * i.preco, 2), 'servico', i.servico, 'cc', i.cc) order by i.descricao, i.id)
            from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = m.id),
           (select jsonb_agg(rq.j order by rq.numero) from rq where rq.medicao_id = m.id),
           coalesce(case when m.anexo_path is not null then jsonb_build_array(jsonb_build_object('tipo', 'nota', 'rotulo', 'Documento do terceiro', 'bucket', 'anexos', 'path', m.anexo_path)) end, '[]')
             || coalesce((select jsonb_agg(jsonb_build_object('tipo', 'outro', 'rotulo', a.descricao, 'bucket', 'anexos', 'path', a.path) order by a.em) from anexos_doc a where a.tipo = 'terc_medicao' and a.ref_id = m.id), '[]')
    from terc_medicoes m join terc_contratos c on c.id = m.contrato_id join fb on fb.id = c.fornecedor_id where m.status = 'aprovada'
    union all
    -- custo de terceiro lançado direto ou pelo fechamento de requisições do fornecedor (um título por serviço e centro de custo)
    select 'terceiro', l.id::text, l.obra_id, fb.cnpj, fb.banco, coalesce(rf.competencia, date_trunc('month', l.data)::date), null, l.cc, l.servico, nullif(trim(rf.obs), ''),
           case when rf.id is not null then 'fech:' || rf.id end,
           jsonb_build_array(jsonb_build_object('descricao', l.descricao, 'quantidade', l.quantidade, 'valor', l.valor, 'servico', l.servico, 'cc', l.cc)),
           (select jsonb_agg(rq.j order by rq.numero) from rq where rq.fechamento_id = rf.id and rq.efeito = 'nenhum' and rq.servico is not distinct from l.servico and rq.cc is not distinct from l.cc),
           coalesce(case when l.anexo_path is not null then jsonb_build_array(jsonb_build_object('tipo', 'nota', 'rotulo', 'Comprovante do lançamento', 'bucket', 'anexos', 'path', l.anexo_path)) end, '[]')
             || coalesce((select jsonb_agg(e.v) from rq, jsonb_array_elements(rq.d) e(v)
                          where rq.fechamento_id = rf.id and rq.efeito = 'nenhum' and rq.servico is not distinct from l.servico and rq.cc is not distinct from l.cc), '[]')
    from lancamentos_custo l left join fb on fb.id = l.fornecedor_id left join req_fechamentos rf on rf.id = l.req_fechamento_id
    where l.origem = 'terceiro' and not l.cancelado and l.terc_medicao_id is null
    union all
    -- título avulso: guia, reposição de caixa e requisições por conta de terceiros (fechamento do fornecedor)
    select 'avulso', a.id::text, a.obra_id, fb.cnpj, fb.banco, coalesce(rf.competencia, date_trunc('month', a.vencimento)::date), null,
           (select string_agg(distinct rq.cc, ', ') from rq where rq.fechamento_id = rf.id and rq.efeito = 'desconta'), (select string_agg(distinct rq.servico, ', ') from rq where rq.fechamento_id = rf.id and rq.efeito = 'desconta'),
           nullif(trim(rf.obs), ''), case when rf.id is not null then 'fech:' || rf.id end,
           jsonb_build_array(jsonb_build_object('descricao', a.descricao, 'valor', a.valor)),
           (select jsonb_agg(rq.j order by rq.numero) from rq where rq.fechamento_id = rf.id and rq.efeito = 'desconta'),
           (select jsonb_agg(e.v) from rq, jsonb_array_elements(rq.d) e(v) where rq.fechamento_id = rf.id and rq.efeito = 'desconta')
    from fin_avulsos a left join req_fechamentos rf on rf.id = a.req_fechamento_id left join fb on fb.id = rf.fornecedor_id where not a.cancelado
    union all
    -- locação: os custos do mês do equipamento alugado com medição de locação aprovada
    select 'locacao', l.obra_id || ':' || l.data || ':' || e.codigo, l.obra_id, max(fb.cnpj), max(fb.banco), date_trunc('month', l.data)::date, to_char(em.ini, 'DD/MM/YYYY') || ' a ' || to_char(em.fim, 'DD/MM/YYYY'),
           string_agg(distinct l.cc, ', '), string_agg(distinct l.servico, ', '), nullif(trim(em.obs), ''), 'loc:' || em.id,
           jsonb_agg(jsonb_build_object('descricao', l.descricao, 'valor', l.valor, 'servico', l.servico, 'cc', l.cc) order by l.valor desc, l.id),
           (select jsonb_agg(rq.j order by rq.numero) from rq where rq.equip_medicao_id = em.id),
           case when em.anexo_path is not null then jsonb_build_array(jsonb_build_object('tipo', 'nota', 'rotulo', 'Fatura do locador', 'bucket', 'equip', 'path', em.anexo_path)) end
    from lancamentos_custo l join equipamentos e on e.codigo = split_part(l.descricao, ' · ', 1) and e.propriedade = 'alugado'
    join equip_medicoes em on em.obra_id = l.obra_id and em.equipamento_id = e.id and em.competencia = date_trunc('month', l.data)::date and em.status = 'aprovada'
    left join fb on fb.id = e.locador_id
    where l.origem = 'equipamento' and not l.cancelado and l.ref like 'MED-EQ %'
    group by l.obra_id, l.data, e.id, e.codigo, em.id, em.ini, em.fim, em.obs, em.anexo_path
    union all
    -- férias, 13º, rescisão e DGP: dados bancários do colaborador (a folha mensal fica em um título só, sem dados individuais)
    select 'evento', e.id::text, e.obra_id, pv.cpf, fin_banco_txt(pv.pix_tipo, pv.pix_chave, pv.cpf, pv.banco_codigo, pv.agencia, pv.conta, pv.conta_dv), date_trunc('month', coalesce(e.competencia, e.data_ref))::date,
           null, null, null, null, null, null, null, null
    from folha_eventos e left join colaborador_privado pv on pv.colaborador_id = e.colaborador_id where e.status in ('aprovado','pago') and e.liquido > 0
    union all
    select 'dgp', d.id::text, d.obra_id, pv.cpf, fin_banco_txt(pv.pix_tipo, pv.pix_chave, pv.cpf, pv.banco_codigo, pv.agencia, pv.conta, pv.conta_dv), date_trunc('month', coalesce(d.competencia_ref, d.aberto_em::date))::date,
           null, d.cc, null, nullif(trim(d.motivo), ''), null, null, null, null
    from dgp d left join colaborador_privado pv on pv.colaborador_id = d.colaborador_id where d.status in ('programado','pago') and d.valor_calculado > 0 and d.folha_competencia is null
    union all
    select 'folha', pp.obra_id || ':' || pp.competencia, pp.obra_id, null, null, pp.competencia, null, null, null, null, null, null, null, null
    from ponto_periodos pp where pp.status = 'folha_fechada'
    union all
    -- medição do cliente (a receber): anexos da medição
    select 'medicao', m.id::text, m.obra_id, null, null, m.competencia, null, null, null, null, null, null, null,
           (select jsonb_agg(jsonb_build_object('tipo', 'outro', 'rotulo', a.descricao, 'bucket', 'anexos', 'path', a.path) order by a.em) from anexos_doc a where a.tipo = 'medicao' and a.ref_id = m.id)
    from medicoes m
  )
  select x.origem, x.origem_id, x.doc, x.banco, x.referencia, x.periodo, x.cc, x.servico, x.obs, x.grupo, coalesce(x.itens, '[]'), coalesce(x.ordens, '[]'), coalesce(x.docs, '[]')
  from x where meu_perfil() in ('financeiro','diretor') and (p_obra is null or x.obra_id = p_obra)
$$;
revoke all on function fin_titulos_info(uuid) from public, anon; grant execute on function fin_titulos_info(uuid) to authenticated;

-- ───────────── 10.4 boleto × soma das ordens de compra vinculadas ─────────────
create table fin_boletos (
  id uuid primary key default gen_random_uuid(),
  favorecido text, numero text, valor numeric not null check (valor > 0), vencimento date not null,
  linha_digitavel text, path text, obs text,
  aceite_justificativa text, aceite_dif numeric, aceite_por text, aceite_em timestamptz,
  cancelado boolean not null default false, cancelado_motivo text, cancelado_por text, cancelado_em timestamptz,
  criado_por text default meu_nome(), criado_em timestamptz not null default now()
);
create table fin_boleto_titulos (
  boleto_id uuid not null references fin_boletos(id) on delete cascade,
  origem text not null, origem_id text not null check (position('#' in origem_id) = 0),
  primary key (boleto_id, origem, origem_id)
);
create index ix_fin_boleto_titulos_titulo on fin_boleto_titulos (origem, origem_id);
revoke all on fin_boletos, fin_boleto_titulos from anon, authenticated; grant select on fin_boletos, fin_boleto_titulos to authenticated;
alter table fin_boletos enable row level security;
alter table fin_boleto_titulos enable row level security;
create policy sel on fin_boletos for select to authenticated using (eh('financeiro','diretor'));
create policy sel on fin_boleto_titulos for select to authenticated using (eh('financeiro','diretor'));
create trigger trg_audit after insert or update or delete on fin_boletos for each row execute function fn_audit();
create trigger trg_audit after insert or update or delete on fin_boleto_titulos for each row execute function fn_audit();

-- valor embutido na linha digitável (boleto de 47 dígitos; conta de consumo ou guia de 48) ou no código de barras (44); null quando não traz valor
create function boleto_linha_valor(p text) returns numeric language plpgsql immutable set search_path = public as $$
declare d text := regexp_replace(coalesce(p, ''), '\D', '', 'g'); b text; v numeric;
begin
  if length(d) = 47 then v := substr(d, 38, 10)::numeric / 100;
  elsif length(d) = 48 then
    b := substr(d, 1, 11) || substr(d, 13, 11) || substr(d, 25, 11) || substr(d, 37, 11);
    if substr(b, 3, 1) in ('6','8') then v := substr(b, 5, 11)::numeric / 100; end if;
  elsif length(d) = 44 then
    if left(d, 1) = '8' then if substr(d, 3, 1) in ('6','8') then v := substr(d, 5, 11)::numeric / 100; end if;
    else v := substr(d, 10, 10)::numeric / 100; end if;
  end if;
  return nullif(v, 0);
end $$;
revoke all on function boleto_linha_valor(text) from public, anon, authenticated;

-- soma dos títulos vinculados pelo valor original (o saldo em aberto mais as baixas parciais)
create function fin_boleto_soma(p_boleto uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(t.valor), 0) from fin_boleto_titulos bt join fin_titulos(null) t on t.origem = bt.origem and split_part(t.origem_id, '#', 1) = bt.origem_id where bt.boleto_id = p_boleto $$;
revoke all on function fin_boleto_soma(uuid) from public, anon, authenticated;

create function fin_boleto_tolerancia() returns numeric language sql stable security definer set search_path = public as $$
  select greatest(coalesce((regra('boleto_tolerancia', null) #>> '{}')::numeric, 0), 0) $$;
revoke all on function fin_boleto_tolerancia() from public, anon, authenticated;

create function fin_boletos_lista()
returns table (id uuid, favorecido text, numero text, valor numeric, vencimento date, linha_digitavel text, path text, obs text, soma numeric, dif numeric, situacao text,
               aceite_justificativa text, aceite_por text, aceite_em timestamptz, criado_por text, criado_em timestamptz, titulos jsonb)
language sql stable security definer set search_path = public as $$
  with t as (select * from fin_titulos(null)),
  s as (select bt.boleto_id, coalesce(sum(t.valor), 0) soma,
               jsonb_agg(distinct jsonb_build_object('origem', bt.origem, 'origem_id', bt.origem_id, 'existe', t.origem is not null)) titulos
        from fin_boleto_titulos bt left join t on t.origem = bt.origem and split_part(t.origem_id, '#', 1) = bt.origem_id group by bt.boleto_id)
  select b.id, b.favorecido, b.numero, b.valor, b.vencimento, b.linha_digitavel, b.path, b.obs, coalesce(s.soma, 0), b.valor - coalesce(s.soma, 0),
         case when coalesce(s.soma, 0) = 0 then 'sem_titulo' when abs(b.valor - s.soma) <= fin_boleto_tolerancia() then 'confere'
              when b.aceite_em is not null and b.aceite_dif = b.valor - s.soma then 'aceito' when b.valor > s.soma then 'maior' else 'menor' end,
         b.aceite_justificativa, b.aceite_por, b.aceite_em, b.criado_por, b.criado_em, coalesce(s.titulos, '[]')
  from fin_boletos b left join s on s.boleto_id = b.id
  where not b.cancelado and meu_perfil() in ('financeiro','diretor')
$$;
revoke all on function fin_boletos_lista() from public, anon; grant execute on function fin_boletos_lista() to authenticated;

create function fin_boleto_gravar(p_id uuid, p_titulos jsonb, p_valor numeric, p_vencimento date, p_numero text default null, p_linha text default null, p_path text default null, p_obs text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; x jsonb; t record; v_fav text; v_linha text := nullif(regexp_replace(coalesce(p_linha, ''), '\D', '', 'g'), ''); v_emb numeric; n int := 0; b fin_boletos;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor registra boleto.'; end if;
  if coalesce(p_valor, 0) <= 0 or p_vencimento is null then raise exception 'Informe o valor e o vencimento do boleto.'; end if;
  if jsonb_typeof(p_titulos) <> 'array' or jsonb_array_length(p_titulos) = 0 then raise exception 'Vincule ao menos um título ao boleto.'; end if;
  if v_linha is not null then
    if length(v_linha) not in (44, 47, 48) then raise exception 'A linha digitável tem 47 dígitos (boleto) ou 48 (conta de consumo ou guia); o código de barras tem 44. Foram informados %.', length(v_linha); end if;
    v_emb := boleto_linha_valor(v_linha);
    if v_emb is not null and abs(v_emb - p_valor) > 0.005 then
      raise exception 'O valor informado (%) é diferente do valor que está na linha digitável (%). Confira o boleto.', translate(to_char(p_valor, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(v_emb, 'FM999,999,990.00'), ',.', '.,'); end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('fin_boleto'));
  if v_linha is not null and exists (select 1 from fin_boletos z where z.linha_digitavel = v_linha and not z.cancelado and z.id is distinct from p_id) then
    raise exception 'Este boleto já está registrado (mesma linha digitável). Abra o registro existente para não pagar duas vezes.'; end if;
  if p_id is not null then
    select * into b from fin_boletos where id = p_id and not cancelado for update;
    if not found then raise exception 'Boleto não encontrado.'; end if;
  end if;
  for x in select * from jsonb_array_elements(p_titulos) loop
    select * into t from fin_titulos(null) f where f.origem = x->>'origem' and f.origem_id = x->>'origem_id';
    if not found or position('#' in x->>'origem_id') > 0 or t.tipo <> 'pagar' or t.situacao not in ('aberto','programado','pendente_aprovacao','pago') then
      raise exception 'Título não encontrado em contas a pagar (previsões e projeções não recebem boleto).'; end if;
    if exists (select 1 from fin_boleto_titulos bt join fin_boletos z on z.id = bt.boleto_id where bt.origem = t.origem and bt.origem_id = t.origem_id and not z.cancelado and z.id is distinct from p_id) then
      raise exception 'O título “%” já está vinculado a outro boleto.', coalesce(t.documento, t.descricao); end if;
    if v_fav is null then v_fav := t.favorecido;
    elsif v_fav is distinct from t.favorecido then raise exception 'Os títulos de um boleto precisam ser do mesmo favorecido (% e %).', v_fav, coalesce(t.favorecido, '—'); end if;
    n := n + 1;
  end loop;
  if p_id is null then
    insert into fin_boletos (favorecido, numero, valor, vencimento, linha_digitavel, path, obs, criado_por)
    values (v_fav, nullif(trim(p_numero), ''), round(p_valor, 2), p_vencimento, v_linha, nullif(trim(p_path), ''), nullif(trim(p_obs), ''), meu_nome()) returning id into v_id;
  else
    update fin_boletos set favorecido = v_fav, numero = nullif(trim(p_numero), ''), valor = round(p_valor, 2), vencimento = p_vencimento, linha_digitavel = v_linha,
      path = coalesce(nullif(trim(p_path), ''), path), obs = nullif(trim(p_obs), '') where id = p_id;
    delete from fin_boleto_titulos where boleto_id = p_id;
  end if;
  insert into fin_boleto_titulos (boleto_id, origem, origem_id) select distinct v_id, y->>'origem', y->>'origem_id' from jsonb_array_elements(p_titulos) y;
  return v_id;
end $$;
revoke all on function fin_boleto_gravar(uuid, jsonb, numeric, date, text, text, text, text) from public, anon;
grant execute on function fin_boleto_gravar(uuid, jsonb, numeric, date, text, text, text, text) to authenticated;

-- diferença entre o boleto e as ordens aceita com justificativa (juros de atraso, frete, arredondamento): vale só para aquela diferença
create function fin_boleto_aceitar(p_id uuid, p_justificativa text) returns void language plpgsql security definer set search_path = public as $$
declare b fin_boletos; v_dif numeric; v_obra uuid;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor aceita a diferença do boleto.'; end if;
  select * into b from fin_boletos where id = p_id and not cancelado for update;
  if not found then raise exception 'Boleto não encontrado.'; end if;
  if length(trim(coalesce(p_justificativa, ''))) < 5 then raise exception 'Explique por que o boleto difere das ordens de compra.'; end if;
  v_dif := b.valor - fin_boleto_soma(p_id);
  if abs(v_dif) <= fin_boleto_tolerancia() then raise exception 'O boleto já confere com as ordens de compra vinculadas.'; end if;
  select t.obra_id into v_obra from fin_boleto_titulos bt join fin_titulos(null) t on t.origem = bt.origem and t.origem_id = bt.origem_id where bt.boleto_id = p_id and t.obra_id is not null limit 1;
  if regra_b('boleto_divergente_bloqueia', false, v_obra) and meu_perfil() <> 'diretor' then
    raise exception 'Com o bloqueio de boleto divergente ligado, só o diretor aceita a diferença.'; end if;
  update fin_boletos set aceite_justificativa = trim(p_justificativa), aceite_dif = v_dif, aceite_por = meu_nome(), aceite_em = now() where id = p_id;
end $$;
revoke all on function fin_boleto_aceitar(uuid, text) from public, anon; grant execute on function fin_boleto_aceitar(uuid, text) to authenticated;

create function fin_boleto_cancelar(p_id uuid, p_motivo text) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor cancela o registro do boleto.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  update fin_boletos set cancelado = true, cancelado_motivo = trim(p_motivo), cancelado_por = meu_nome(), cancelado_em = now() where id = p_id and not cancelado;
  if not found then raise exception 'Boleto não encontrado.'; end if;
end $$;
revoke all on function fin_boleto_cancelar(uuid, text) from public, anon; grant execute on function fin_boleto_cancelar(uuid, text) to authenticated;

-- com a regra ligada, o título de boleto divergente não é programado nem pago antes de a diferença ser aceita
create function fin_boleto_trava(p_origem text, p_id text, p_obra uuid) returns void language plpgsql stable security definer set search_path = public as $$
declare b fin_boletos; v_soma numeric;
begin
  if not regra_b('boleto_divergente_bloqueia', false, p_obra) then return; end if;
  select z.* into b from fin_boletos z join fin_boleto_titulos bt on bt.boleto_id = z.id where bt.origem = p_origem and bt.origem_id = split_part(p_id, '#', 1) and not z.cancelado limit 1;
  if not found then return; end if;
  v_soma := fin_boleto_soma(b.id);
  if abs(b.valor - v_soma) > fin_boleto_tolerancia() and (b.aceite_em is null or b.aceite_dif is distinct from b.valor - v_soma) then
    raise exception 'O boleto deste título (%) não fecha com a soma das ordens de compra vinculadas (%). Corrija o boleto ou os títulos vinculados, ou peça ao diretor para aceitar a diferença com justificativa.',
      translate(to_char(b.valor, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(v_soma, 'FM999,999,990.00'), ',.', '.,'); end if;
end $$;
revoke all on function fin_boleto_trava(text, text, uuid) from public, anon, authenticated;

select pg_temp._troca('fin_baixar(text, text, date, uuid, numeric, numeric, numeric, numeric, text)'::regprocedure,
  $a$  if least(coalesce(p_juros, 0), coalesce(p_multa, 0), coalesce(p_desconto, 0)) < 0 then$a$,
  $b$  if t.tipo = 'pagar' then perform fin_boleto_trava(p_origem, p_id, t.obra_id); end if;
  if least(coalesce(p_juros, 0), coalesce(p_multa, 0), coalesce(p_desconto, 0)) < 0 then$b$);
select pg_temp._troca('fin_parcial(text, text, date, uuid, numeric, text)'::regprocedure,
  $a$  if p_valor >= t.valor then raise exception 'A baixa parcial$a$,
  $b$  if t.tipo = 'pagar' then perform fin_boleto_trava(p_origem, p_id, t.obra_id); end if;
  if p_valor >= t.valor then raise exception 'A baixa parcial$b$);
select pg_temp._troca('fin_programar(jsonb, date, uuid, text)'::regprocedure,
  $a$    insert into fin_estado (origem, origem_id, obra_id, programado_para, conta_id, forma, por, em)$a$,
  $b$    perform fin_boleto_trava(t.origem, t.origem_id, t.obra_id);
    insert into fin_estado (origem, origem_id, obra_id, programado_para, conta_id, forma, por, em)$b$);

-- ───────────── 10.5 conciliação: um débito do extrato contra vários títulos ─────────────
alter table fin_extrato add column refs jsonb check (refs is null or jsonb_typeof(refs) = 'array');

create function fin_conciliar(p_extrato uuid, p_refs jsonb) returns void language plpgsql security definer set search_path = public as $$
declare e fin_extrato; k text; t record; v_soma numeric := 0; n int := 0;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor concilia o extrato.'; end if;
  select * into e from fin_extrato where id = p_extrato for update;
  if not found then raise exception 'Lançamento do extrato não encontrado.'; end if;
  if e.conciliado then raise exception 'Este lançamento já está conciliado. Desfaça antes de conciliar de novo.'; end if;
  if jsonb_typeof(p_refs) <> 'array' or jsonb_array_length(p_refs) = 0 then raise exception 'Marque ao menos um título.'; end if;
  if (select count(distinct y) from jsonb_array_elements_text(p_refs) y) <> jsonb_array_length(p_refs) then raise exception 'Há título repetido na seleção.'; end if;
  for k in select * from jsonb_array_elements_text(p_refs) loop
    select * into t from fin_titulos(null) f where f.origem || ':' || f.origem_id = k;
    if not found or t.situacao <> 'pago' or t.conta_id is distinct from e.conta_id then
      raise exception 'Só entram títulos já baixados nesta conta bancária. Dê a baixa antes de conciliar.'; end if;
    if exists (select 1 from fin_extrato z where z.id <> e.id and z.conciliado and ((z.ref_tipo = 'titulo' and z.ref_id = k) or z.refs ? k)) then
      raise exception 'O título “%” já está conciliado com outro lançamento do extrato.', coalesce(t.documento, t.descricao); end if;
    v_soma := v_soma + (case when t.tipo = 'receber' then 1 else -1 end) * t.valor_pago; n := n + 1;
  end loop;
  if abs(v_soma - e.valor) > 0.005 then
    raise exception 'A soma dos títulos marcados (%) não fecha com o lançamento do extrato (%).', translate(to_char(v_soma, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(e.valor, 'FM999,999,990.00'), ',.', '.,'); end if;
  if n = 1 then update fin_extrato set conciliado = true, ref_tipo = 'titulo', ref_id = p_refs ->> 0, refs = null, conciliado_por = meu_nome() where id = e.id;
  else update fin_extrato set conciliado = true, ref_tipo = 'titulos', ref_id = null, refs = p_refs, conciliado_por = meu_nome() where id = e.id; end if;
end $$;
revoke all on function fin_conciliar(uuid, jsonb) from public, anon; grant execute on function fin_conciliar(uuid, jsonb) to authenticated;

-- estorno: a baixa conciliada em grupo também precisa ter a conciliação desfeita antes
select pg_temp._troca('fin_estornar(text, text, text)'::regprocedure,
  $a$if exists (select 1 from fin_extrato where ref_tipo = 'titulo' and ref_id = p_origem || ':' || p_id) then$a$,
  $b$if exists (select 1 from fin_extrato where conciliado and ((ref_tipo = 'titulo' and ref_id = p_origem || ':' || p_id) or refs ? (p_origem || ':' || p_id))) then$b$);
