-- EAR · Subempreiteiros e carreteiros (seção 9.3): contrato com itens e retenções, medição mensal com aprovação
-- engenheiro → diretor, custo por serviço e centro de custo, conta a pagar pelo líquido e saldo do contrato

create table terc_contratos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid not null references fornecedores(id),
  objeto text not null check (length(trim(objeto)) > 0),
  inicio date not null default current_date, fim date,
  ret_iss_pct numeric not null default 0 check (ret_iss_pct between 0 and 100),
  ret_inss_pct numeric not null default 0 check (ret_inss_pct between 0 and 100),
  caucao_pct numeric not null default 0 check (caucao_pct between 0 and 100),
  status text not null default 'rascunho' check (status in ('rascunho','aprovado','encerrado')),
  aprovado_por text, aprovado_em timestamptz,
  criado_por text default meu_nome(), criado_em timestamptz not null default now(),
  check (fim is null or fim >= inicio)
);
create table terc_itens (
  id uuid primary key default gen_random_uuid(),
  contrato_id uuid not null references terc_contratos(id) on delete cascade,
  descricao text not null, unidade text not null default 'un',
  quantidade numeric not null default 0 check (quantidade >= 0),
  preco numeric not null default 0 check (preco >= 0),
  servico text not null references servicos(codigo),
  cc text not null references centros_custo(codigo)
);
create table terc_medicoes (
  id uuid primary key default gen_random_uuid(),
  contrato_id uuid not null references terc_contratos(id),
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  documento text, anexo_path text, vencimento date,
  status text not null default 'rascunho' check (status in ('rascunho','aguardando_engenheiro','aguardando_diretor','aprovada','devolvida','cancelada')),
  motivo text,
  bruto numeric not null default 0, retencoes numeric not null default 0, liquido numeric not null default 0,
  criado_por text default meu_nome(), criado_em timestamptz not null default now(),
  aprovado_por text, aprovado_em timestamptz
);
create table terc_medicao_itens (
  medicao_id uuid not null references terc_medicoes(id) on delete cascade,
  item_id uuid not null references terc_itens(id),
  quantidade numeric not null check (quantidade > 0),
  primary key (medicao_id, item_id)
);
alter table lancamentos_custo add column terc_medicao_id uuid references terc_medicoes(id);

-- contrato aprovado não muda mais; medição só muda de situação pelas funções
create function fn_terc_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare st text; r record;
begin
  r := coalesce(new, old);
  if auth.uid() is null or em_rpc() then return r; end if;
  if tg_table_name = 'terc_contratos' then
    if tg_op = 'INSERT' then if new.status <> 'rascunho' then raise exception 'O contrato nasce como rascunho.'; end if; return new; end if;
    if old.status <> 'rascunho' then raise exception 'Contrato aprovado não pode ser alterado. Para mudar preços ou itens, encerre e faça um novo contrato.'; end if;
    if tg_op = 'UPDATE' and new.status <> 'rascunho' then raise exception 'A aprovação do contrato é feita pelo diretor, no botão próprio.'; end if;
  elsif tg_table_name = 'terc_itens' then
    select status into st from terc_contratos where id = r.contrato_id;
    if st <> 'rascunho' then raise exception 'Contrato aprovado: os itens não podem ser alterados.'; end if;
  elsif tg_table_name = 'terc_medicoes' then
    if tg_op = 'INSERT' then if new.status <> 'rascunho' then raise exception 'A medição nasce como rascunho.'; end if; return new; end if;
    if old.status not in ('rascunho','devolvida') then raise exception 'Medição enviada não pode ser alterada.'; end if;
    if tg_op = 'UPDATE' and new.status is distinct from old.status then raise exception 'Use os botões de envio e aprovação.'; end if;
  else
    select status into st from terc_medicoes where id = r.medicao_id;
    if st not in ('rascunho','devolvida') then raise exception 'Medição enviada não pode ser alterada.'; end if;
  end if;
  return r;
end $$;
do $$ declare t text; begin
  foreach t in array array['terc_contratos','terc_itens','terc_medicoes','terc_medicao_itens'] loop
    execute format('create trigger trg_guard before insert or update or delete on %I for each row execute function fn_terc_guard()', t);
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
  end loop;
end $$;
create policy sel on terc_contratos for select to authenticated using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create policy esc on terc_contratos for all to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy sel on terc_itens for select to authenticated using (exists (select 1 from terc_contratos c where c.id = contrato_id));
create policy esc on terc_itens for all to authenticated using (eh('diretor','engenheiro','controller') and exists (select 1 from terc_contratos c where c.id = contrato_id))
  with check (eh('diretor','engenheiro','controller') and exists (select 1 from terc_contratos c where c.id = contrato_id));
create policy sel on terc_medicoes for select to authenticated using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create policy esc on terc_medicoes for all to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy sel on terc_medicao_itens for select to authenticated using (exists (select 1 from terc_medicoes m where m.id = medicao_id));
create policy esc on terc_medicao_itens for all to authenticated using (eh('diretor','engenheiro','controller') and exists (select 1 from terc_medicoes m where m.id = medicao_id))
  with check (eh('diretor','engenheiro','controller') and exists (select 1 from terc_medicoes m where m.id = medicao_id));

-- saldo do contrato por item: contratado − medido em medições aprovadas (as enviadas aparecem à parte)
create function terc_saldos(p_contrato uuid) returns table (item_id uuid, descricao text, unidade text, preco numeric, contratado numeric, medido numeric, em_aprovacao numeric, saldo numeric)
language sql stable security definer set search_path = public as $$
  select i.id, i.descricao, i.unidade, i.preco, i.quantidade,
         coalesce(sum(mi.quantidade) filter (where m.status = 'aprovada'), 0), coalesce(sum(mi.quantidade) filter (where m.status in ('aguardando_engenheiro','aguardando_diretor')), 0),
         i.quantidade - coalesce(sum(mi.quantidade) filter (where m.status = 'aprovada'), 0)
  from terc_itens i join terc_contratos c on c.id = i.contrato_id
  left join terc_medicao_itens mi on mi.item_id = i.id left join terc_medicoes m on m.id = mi.medicao_id
  where i.contrato_id = p_contrato and acesso_obra(c.obra_id) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  group by i.id
$$;

create function terc_contrato_acao(p_id uuid, p_acao text) returns text
language plpgsql security definer set search_path = public as $$
declare c terc_contratos;
begin
  select * into c from terc_contratos where id = p_id for update;
  if not found or not acesso_obra(c.obra_id) then raise exception 'Contrato não encontrado.'; end if;
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor aprova ou encerra contrato de terceiro.'; end if;
  perform set_config('app.rpc', '1', true);
  if p_acao = 'aprovar' and c.status = 'rascunho' then
    if not exists (select 1 from terc_itens where contrato_id = p_id) then raise exception 'Inclua ao menos um item com unidade e preço.'; end if;
    update terc_contratos set status = 'aprovado', aprovado_por = meu_nome(), aprovado_em = now() where id = p_id;
  elsif p_acao = 'encerrar' and c.status = 'aprovado' then
    if exists (select 1 from terc_medicoes where contrato_id = p_id and status in ('aguardando_engenheiro','aguardando_diretor')) then raise exception 'Há medição deste contrato em aprovação.'; end if;
    update terc_contratos set status = 'encerrado' where id = p_id;
  else raise exception 'Ação "%" não permitida nesta situação (%).', p_acao, c.status; end if;
  perform set_config('app.rpc', '', true);
  return (select status from terc_contratos where id = p_id);
end $$;

create function terc_medicao_transicao(p_id uuid, p_acao text, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; c terc_contratos; p perfil_t := meu_perfil(); v_bruto numeric; v_ret numeric; fim date; x record; novo text;
begin
  select * into m from terc_medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) then raise exception 'Medição não encontrada.'; end if;
  select * into c from terc_contratos where id = m.contrato_id;
  if p_acao in ('devolver','cancelar') and coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  fim := (m.competencia + interval '1 month - 1 day')::date;
  select coalesce(sum(round(mi.quantidade * i.preco, 2)), 0) into v_bruto from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = p_id;
  v_ret := round(v_bruto * (c.ret_iss_pct + c.ret_inss_pct + c.caucao_pct) / 100, 2);

  if p_acao = 'enviar' and m.status in ('rascunho','devolvida') and p in ('controller','engenheiro','diretor') then
    if c.status <> 'aprovado' then raise exception 'O contrato precisa estar aprovado pelo diretor (e não encerrado).'; end if;
    if v_bruto <= 0 then raise exception 'Informe a quantidade medida de ao menos um item.'; end if;
    if m.competencia < date_trunc('month', c.inicio) or (c.fim is not null and m.competencia > c.fim) then raise exception 'A competência está fora da vigência do contrato.'; end if;
    if m.anexo_path is null then raise exception 'Anexe o documento do terceiro (medição assinada, NF ou recibo) antes de enviar.'; end if;
    for x in select s.descricao, s.saldo, s.em_aprovacao, mi.quantidade from terc_saldos(m.contrato_id) s join terc_medicao_itens mi on mi.item_id = s.item_id and mi.medicao_id = p_id loop
      if x.quantidade > x.saldo - x.em_aprovacao then
        raise exception 'A quantidade de "%" (%) passa do saldo do contrato (% , já descontado o que está em aprovação).', x.descricao, x.quantidade, x.saldo - x.em_aprovacao; end if;
    end loop;
    novo := 'aguardando_engenheiro';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := 'aguardando_diretor';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_diretor' and p = 'diretor' then
    if mes_fechado(m.obra_id, fim) then raise exception 'O mês desta medição já está fechado; reabra o mês para lançar o custo.'; end if;
    novo := 'aprovada';
  elsif p_acao = 'devolver' and ((m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor')) or (m.status = 'aguardando_diretor' and p = 'diretor')) then novo := 'devolvida';
  elsif p_acao = 'cancelar' and m.status in ('rascunho','devolvida') and p in ('controller','engenheiro','diretor') then novo := 'cancelada';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, m.status; end if;

  perform set_config('app.rpc', '1', true);
  update terc_medicoes set status = novo, motivo = case when p_acao in ('devolver','cancelar') then p_motivo else motivo end, bruto = v_bruto, retencoes = v_ret, liquido = v_bruto - v_ret,
    aprovado_por = case when novo = 'aprovada' then meu_nome() else aprovado_por end, aprovado_em = case when novo = 'aprovada' then now() else aprovado_em end where id = p_id;
  if novo = 'aprovada' then   -- custo pelo bruto, por serviço e centro de custo, na competência da medição
    insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref, fornecedor_id, terc_medicao_id)
    select m.obra_id, fim, i.servico, i.cc, 'terceiro', (select razao from fornecedores where id = c.fornecedor_id) || ' · ' || string_agg(i.descricao, ', '),
           sum(round(mi.quantidade * i.preco, 2)), coalesce(m.documento, 'Medição de terceiro ' || to_char(m.competencia, 'MM/YYYY')), c.fornecedor_id, p_id
    from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = p_id group by i.servico, i.cc;
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

-- contas a pagar: uma conta por medição aprovada, pelo líquido das retenções; os lançamentos de custo da medição não viram título à parte
alter table fin_estado drop constraint fin_estado_origem_check;
alter table fin_estado add constraint fin_estado_origem_check check (origem in ('compra','folha','evento','dgp','avulso','medicao','guia_folha','terceiro','locacao','terc_med'));
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('fin_titulos(uuid)', 'where l.origem = ''terceiro'' and not l.cancelado', 'where l.origem = ''terceiro'' and not l.cancelado and l.terc_medicao_id is null');
select pg_temp._troca('fin_titulos(uuid)', '    select ''avulso'', a.id::text, a.tipo,',
$t$    select 'terc_med', m.id::text, 'pagar', m.obra_id, 'Medição de terceiro de ' || to_char(m.competencia, 'MM/YYYY') || ' · ' || c.objeto, f.razao, coalesce(m.documento, 'Medição de terceiro'),
           coalesce(m.vencimento, (m.competencia + interval '1 month - 1 day')::date + coalesce(f.prazo_dias, 30)), m.liquido, 'aberto', null
    from terc_medicoes m join terc_contratos c on c.id = m.contrato_id join fornecedores f on f.id = c.fornecedor_id where m.status = 'aprovada'
    union all
    select 'avulso', a.id::text, a.tipo,$t$);
select pg_temp._troca('ctb_lancamentos(date, date, uuid)', 'when ''terceiro'' then ctb_p(''fornecedores'') when ''locacao''', 'when ''terceiro'' then ctb_p(''fornecedores'') when ''terc_med'' then ctb_p(''fornecedores'') when ''locacao''');
select pg_temp._troca('ctb_lancamentos(date, date, uuid)', '             when ''locacao'' then',
$t$             when 'terc_med' then (select 'Medição de terceiro · ' || f.razao from terc_medicoes m join terc_contratos c on c.id = m.contrato_id join fornecedores f on f.id = c.fornecedor_id where m.id::text = pg.origem_id)
             when 'locacao' then$t$);
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 't.origem in (''avulso'',''guia_folha'',''terceiro'',''locacao'')', 't.origem in (''avulso'',''guia_folha'',''terceiro'',''locacao'',''terc_med'')');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'when t.origem in (''terceiro'',''locacao'') then', 'when t.origem in (''terceiro'',''locacao'',''terc_med'') then');

revoke execute on function fn_terc_guard(), terc_saldos(uuid), terc_contrato_acao(uuid, text), terc_medicao_transicao(uuid, text, text) from public, anon;
grant execute on function terc_saldos(uuid), terc_contrato_acao(uuid, text), terc_medicao_transicao(uuid, text, text) to authenticated;
