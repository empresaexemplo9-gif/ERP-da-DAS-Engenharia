-- Funcionalidades necessárias, seção 8: requisições de compra.
-- Solicitação, aprovação e autorização de compra com valor exato para fornecedores locais; classificação em adiantamento, fornecimento sem desconto,
-- manutenção preventiva ou crédito; vínculo com o terceiro, o contrato e o equipamento, entrando sozinha na medição do terceiro; fechamento mensal por fornecedor.
-- Modelo: aba "Requisições" da planilha de apontamentos e indicadores.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- ───────────── 8.4 fechamento mensal por fornecedor ─────────────
create table req_fechamentos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid not null references fornecedores(id),
  competencia date not null check (extract(day from competencia) = 1),
  documento text, vencimento date not null, obs text,
  n int not null default 0, total numeric not null default 0, adiantamentos numeric not null default 0, custo numeric not null default 0,
  cancelado boolean not null default false, cancelado_motivo text, cancelado_por text, cancelado_em timestamptz,
  fechado_por text default meu_nome(), fechado_em timestamptz not null default now()
);
create index ix_req_fechamentos_obra on req_fechamentos (obra_id, competencia);
create index ix_req_fechamentos_fornecedor_id_fkey on req_fechamentos (fornecedor_id);
revoke all on req_fechamentos from anon, authenticated; grant select on req_fechamentos to authenticated;
alter table req_fechamentos enable row level security;
create policy sel on req_fechamentos for select to authenticated using (eh('diretor','engenheiro','controller','adm','adm_equip','financeiro') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on req_fechamentos for each row execute function fn_audit();
alter table lancamentos_custo add column req_fechamento_id uuid references req_fechamentos(id);
alter table fin_avulsos add column req_fechamento_id uuid references req_fechamentos(id);
-- o custo e o título que nascem do fechamento só mudam pelo próprio fechamento
create function fn_req_fech_trava() returns trigger language plpgsql as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'INSERT' then new.req_fechamento_id := null; return new; end if;
  if old.req_fechamento_id is not null or new.req_fechamento_id is not null then
    raise exception 'Este lançamento veio do fechamento de requisições do fornecedor: para corrigir, cancele o fechamento em “Requisições de compra” e feche de novo.'; end if;
  return new;
end $$;
create trigger trg_0req_fech before insert or update on lancamentos_custo for each row execute function fn_req_fech_trava();
create trigger trg_0req_fech before insert or update on fin_avulsos for each row execute function fn_req_fech_trava();
create index ix_lancamentos_custo_req_fechamento_id_fkey on lancamentos_custo (req_fechamento_id) where req_fechamento_id is not null;
create index ix_fin_avulsos_req_fechamento_id_fkey on fin_avulsos (req_fechamento_id) where req_fechamento_id is not null;

-- ───────────── 8.1 a 8.3 a requisição ─────────────
create table requisicoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  numero int not null,
  data date not null default hoje_br(),
  tipo text not null check (tipo in ('adiantamento','fornecimento','manutencao','credito')),
  fornecedor_id uuid references fornecedores(id),          -- fornecedor local que entrega e recebe no fechamento do mês (crédito não tem)
  terceiro_id uuid references fornecedores(id),            -- terceiro que tem o valor descontado ou creditado na medição
  contrato_id uuid references terc_contratos(id),
  equipamento_id uuid references equipamentos(id),
  descricao text not null check (length(trim(descricao)) > 0),
  valor numeric not null check (valor > 0),
  servico text references servicos(codigo), cc text references centros_custo(codigo),
  validade date,
  status text not null default 'solicitada' check (status in ('solicitada','aprovada','atendida','recusada','cancelada')),
  efeito text check (efeito in ('desconta','soma','nenhum')),   -- efeito na medição do terceiro, fixado na aprovação
  motivo text,
  solicitado_por text default meu_nome(), solicitado_em timestamptz not null default now(), created_by uuid default auth.uid(),
  aprovado_por text, aprovado_em timestamptz,
  doc_fornecedor text, atendida_em date, atendida_por text,
  medicao_id uuid references terc_medicoes(id) on delete set null,
  equip_medicao_id uuid references equip_medicoes(id) on delete set null,   -- equipamento alugado sem contrato de terceiro: o desconto entra na medição de locação
  medir_apos date,                                           -- deixada para a medição seguinte: só entra em competência posterior a esta data
  fechamento_id uuid references req_fechamentos(id) on delete set null,
  unique (obra_id, numero)
);
create index ix_requisicoes_obra_data on requisicoes (obra_id, data);
create index ix_requisicoes_fornecedor_id_fkey on requisicoes (fornecedor_id);
create index ix_requisicoes_terceiro_id_fkey on requisicoes (terceiro_id);
create index ix_requisicoes_contrato_id_fkey on requisicoes (contrato_id);
create index ix_requisicoes_equipamento_id_fkey on requisicoes (equipamento_id);
create index ix_requisicoes_medicao_id_fkey on requisicoes (medicao_id);
create index ix_requisicoes_equip_medicao_id_fkey on requisicoes (equip_medicao_id);
create index ix_requisicoes_fechamento_id_fkey on requisicoes (fechamento_id);
create index ix_requisicoes_servico_fkey on requisicoes (servico);
create index ix_requisicoes_cc_fkey on requisicoes (cc);
revoke all on requisicoes from anon, authenticated; grant select, insert, update on requisicoes to authenticated;
alter table requisicoes enable row level security;
create policy sel on requisicoes for select to authenticated using (eh('diretor','engenheiro','controller','adm','adm_equip','financeiro') and acesso_obra(obra_id));
create policy ins on requisicoes for insert to authenticated with check (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id));
create policy upd on requisicoes for update to authenticated using (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id))
  with check (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id));

create function fn_requisicao() returns trigger language plpgsql security definer set search_path = public as $$
declare c terc_contratos; e equipamentos;
begin
  if tg_op = 'UPDATE' and (auth.uid() is null or em_rpc()) then return new; end if;
  -- medição apagada: o próprio banco solta o vínculo, e a requisição volta a ficar disponível
  if tg_op = 'UPDATE' and to_jsonb(new) - 'medicao_id' - 'equip_medicao_id' = to_jsonb(old) - 'medicao_id' - 'equip_medicao_id'
     and (new.medicao_id is null or new.medicao_id = old.medicao_id) and (new.equip_medicao_id is null or new.equip_medicao_id = old.equip_medicao_id)
     and not exists (select 1 from terc_medicoes m where m.id = old.medicao_id) and not exists (select 1 from equip_medicoes m where m.id = old.equip_medicao_id) then return new; end if;
  if tg_op = 'INSERT' then
    if auth.uid() is not null and not em_rpc() then
      new.status := 'solicitada'; new.efeito := null; new.aprovado_por := null; new.aprovado_em := null; new.medicao_id := null; new.equip_medicao_id := null; new.fechamento_id := null; new.medir_apos := null;
      new.doc_fornecedor := null; new.atendida_em := null; new.atendida_por := null; new.motivo := null; new.created_by := auth.uid(); new.solicitado_por := meu_nome(); new.solicitado_em := now();
    end if;
    perform pg_advisory_xact_lock(hashtext('requisicao:' || new.obra_id::text));
    select coalesce(max(q.numero), 0) + 1 into new.numero from requisicoes q where q.obra_id = new.obra_id;
  else
    if old.status <> 'solicitada' then raise exception 'Requisição % não pode mais ser alterada. Use os botões de aprovação, atendimento ou cancelamento.',
      case old.status when 'aprovada' then 'aprovada' when 'atendida' then 'atendida' when 'recusada' then 'recusada' else 'cancelada' end; end if;
    if new.status is distinct from old.status or new.numero <> old.numero or new.obra_id <> old.obra_id or new.efeito is distinct from old.efeito or new.aprovado_por is distinct from old.aprovado_por
       or new.medicao_id is distinct from old.medicao_id or new.equip_medicao_id is distinct from old.equip_medicao_id or new.fechamento_id is distinct from old.fechamento_id or new.created_by is distinct from old.created_by then
      raise exception 'A situação da requisição muda pelos botões de aprovação, atendimento e cancelamento.'; end if;
  end if;
  if new.data > hoje_br() then raise exception 'A data da requisição não pode ser futura.'; end if;
  new.valor := round(new.valor, 2);
  -- equipamento com um único contrato de terceiro aprovado na obra: o vínculo com o contrato vem sozinho
  if new.contrato_id is null and new.equipamento_id is not null and new.tipo <> 'fornecimento'
     and (select count(*) from terc_contratos k where k.obra_id = new.obra_id and k.equipamento_id = new.equipamento_id and k.status = 'aprovado') = 1 then
    select k.id into new.contrato_id from terc_contratos k where k.obra_id = new.obra_id and k.equipamento_id = new.equipamento_id and k.status = 'aprovado';
  end if;
  if new.contrato_id is not null then
    select * into c from terc_contratos where id = new.contrato_id;
    if c.obra_id <> new.obra_id then raise exception 'O contrato escolhido é de outra obra.'; end if;
    new.terceiro_id := c.fornecedor_id; new.equipamento_id := coalesce(new.equipamento_id, c.equipamento_id);
  end if;
  if new.equipamento_id is not null then
    select * into e from equipamentos where id = new.equipamento_id;
    new.terceiro_id := coalesce(new.terceiro_id, e.locador_id); new.servico := coalesce(new.servico, e.servico); new.cc := coalesce(new.cc, e.cc);
  end if;
  if new.tipo = 'credito' then new.fornecedor_id := null; new.validade := null;
  elsif new.fornecedor_id is null then raise exception 'Informe o fornecedor local que vai atender a requisição.'; end if;
  if new.tipo in ('adiantamento','credito') and new.terceiro_id is null then
    raise exception 'Adiantamento e crédito precisam do terceiro (pelo contrato, pelo equipamento alugado ou escolhido na requisição): é na medição dele que o valor entra.'; end if;
  if new.tipo <> 'credito' and new.fornecedor_id = new.terceiro_id and new.tipo = 'adiantamento' then
    raise exception 'No adiantamento, o fornecedor que entrega e o terceiro que tem o desconto são empresas diferentes. Para pagar o próprio terceiro, use a medição dele.'; end if;
  return new;
end $$;
create trigger trg_0guard before insert or update on requisicoes for each row execute function fn_requisicao();
create trigger trg_audit after insert or update or delete on requisicoes for each row execute function fn_audit();

create function fn_requisicao_aviso() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'solicitada' then
    perform notificar(case when coalesce(regra('req_aprova', new.obra_id) #>> '{}', 'engenheiro') = 'diretor' then 'diretor' else 'engenheiro' end::perfil_t, null, new.obra_id,
      'Requisição R-' || lpad(new.numero::text, 4, '0') || ' aguardando aprovação', new.descricao || ' · R$ ' || to_char(new.valor, 'FM999G999G990D00') || ' · pedida por ' || coalesce(new.solicitado_por, '—'), 'requisicoes');
  end if;
  return new;
end $$;
create trigger trg_aviso after insert on requisicoes for each row execute function fn_requisicao_aviso();

-- ───────────── 8.3 a requisição entra sozinha na medição do terceiro ─────────────
-- Adiantamento abate e crédito soma. Entram as requisições aprovadas do contrato (ou do terceiro, quando a requisição não cita contrato) com data até o fim da competência.
create function req_sincronizar_medicao(p_medicao uuid) returns int language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; c terc_contratos; fim date; n int := 0; r record; v_rpc text := current_setting('app.rpc', true);
begin
  select * into m from terc_medicoes where id = p_medicao;
  if not found or m.status not in ('rascunho','devolvida') then return 0; end if;
  if auth.uid() is not null and (not acesso_obra(m.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller')) then return 0; end if;
  select * into c from terc_contratos where id = m.contrato_id;
  fim := (m.competencia + interval '1 month - 1 day')::date;
  perform set_config('app.rpc', '1', true);
  for r in select q.*, f.razao from requisicoes q left join fornecedores f on f.id = q.fornecedor_id
           where q.obra_id = m.obra_id and q.status in ('aprovada','atendida') and q.efeito in ('desconta','soma') and q.data <= fim
             and (q.contrato_id = m.contrato_id or (q.contrato_id is null and q.terceiro_id = c.fornecedor_id))
             and (q.medir_apos is null or fim > q.medir_apos) and q.equip_medicao_id is null
             and (q.medicao_id is null or exists (select 1 from terc_medicoes x where x.id = q.medicao_id and x.status = 'cancelada'))
           order by q.data, q.numero for update of q
  loop
    insert into terc_medicao_ajustes (medicao_id, tipo, descricao, valor, data, origem, ref_id, por)
    values (p_medicao, case r.efeito when 'soma' then 'credito' else 'adiantamento' end,
            'Requisição R-' || lpad(r.numero::text, 4, '0') || ' · ' || r.descricao || coalesce(' · ' || r.razao, ''), r.valor, r.data, 'requisicao', r.id, coalesce(r.aprovado_por, r.solicitado_por));
    update requisicoes set medicao_id = p_medicao where id = r.id;
    n := n + 1;
  end loop;
  perform set_config('app.rpc', coalesce(v_rpc, ''), true);
  return n;
end $$;
revoke all on function req_sincronizar_medicao(uuid) from public, anon; grant execute on function req_sincronizar_medicao(uuid) to authenticated;

create function fn_terc_medicao_req() returns trigger language plpgsql security definer set search_path = public as $$
begin perform req_sincronizar_medicao(new.id); return new; end $$;
create trigger trg_requisicoes after insert on terc_medicoes for each row execute function fn_terc_medicao_req();

-- Equipamento alugado sem contrato de terceiro: o desconto entra em "outros descontos" da medição de locação do equipamento, com a explicação na observação.
create function req_linha_locacao(r requisicoes) returns text language sql immutable as $$
  select 'Requisição R-' || lpad(r.numero::text, 4, '0') || ': ' || r.descricao || ' (R$ ' || translate(to_char(r.valor, 'FM999,999,990.00'), ',.', '.,') || ')'
$$;
revoke all on function req_linha_locacao(requisicoes) from public, anon, authenticated;

create function req_sincronizar_locacao(p_medicao uuid) returns int language plpgsql security definer set search_path = public as $$
declare m equip_medicoes; n int := 0; r requisicoes; v_rpc text := current_setting('app.rpc', true); v_livre numeric;
begin
  select * into m from equip_medicoes where id = p_medicao for update;
  if not found or m.status not in ('rascunho','devolvida') then return 0; end if;
  v_livre := m.bruto - m.desc_proporcional - m.desc_paradas - m.desc_outros;
  perform set_config('app.rpc', '1', true);
  for r in select q.* from requisicoes q
           where q.obra_id = m.obra_id and q.equipamento_id = m.equipamento_id and q.contrato_id is null and q.status in ('aprovada','atendida') and q.efeito = 'desconta'
             and q.medicao_id is null and q.data <= (m.competencia + interval '1 month - 1 day')::date
             and (q.equip_medicao_id is null or exists (select 1 from equip_medicoes x where x.id = q.equip_medicao_id and x.status = 'cancelada'))
           order by q.data, q.numero for update
  loop
    continue when r.valor > v_livre;   -- não cabe no valor desta medição: fica para a seguinte
    update equip_medicoes set desc_outros = desc_outros + r.valor, obs = concat_ws(E'\n', nullif(trim(obs), ''), req_linha_locacao(r)) where id = p_medicao;
    update requisicoes set equip_medicao_id = p_medicao where id = r.id;
    v_livre := v_livre - r.valor; n := n + 1;
  end loop;
  perform set_config('app.rpc', coalesce(v_rpc, ''), true);
  return n;
end $$;
revoke all on function req_sincronizar_locacao(uuid) from public, anon, authenticated;

create function fn_equip_medicao_req() returns trigger language plpgsql security definer set search_path = public as $$
begin perform req_sincronizar_locacao(new.id); return new; end $$;
create trigger trg_requisicoes after insert on equip_medicoes for each row execute function fn_equip_medicao_req();

select pg_temp._troca('equip_medicao_transicao(uuid, text, text)'::regprocedure,
  E'  fim := (m.competencia + interval ''1 month - 1 day'')::date;\n',
  E'  fim := (m.competencia + interval ''1 month - 1 day'')::date;\n  if p_acao = ''enviar'' and m.status in (''rascunho'',''devolvida'') then perform req_sincronizar_locacao(p_id); end if;\n');

-- acerto que veio de requisição: não é editado na medição; retirado da medição, a requisição fica para a competência seguinte
create function fn_ajuste_req() returns trigger language plpgsql security definer set search_path = public as $$
declare v_rpc text := current_setting('app.rpc', true);
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null and not em_rpc() then new.origem := 'manual'; new.ref_id := null; end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if old.origem = 'requisicao' and auth.uid() is not null and not em_rpc() then raise exception 'Este acerto veio de uma requisição: corrija ou cancele a requisição, ou retire-o daqui para deixá-lo para a próxima medição.'; end if;
    return new;
  end if;
  if old.origem = 'requisicao' and old.ref_id is not null then
    perform set_config('app.rpc', '1', true);
    update requisicoes q set medicao_id = null, medir_apos = (select (m.competencia + interval '1 month - 1 day')::date from terc_medicoes m where m.id = old.medicao_id)
      where q.id = old.ref_id and q.medicao_id = old.medicao_id;
    perform set_config('app.rpc', coalesce(v_rpc, ''), true);
  end if;
  return old;
end $$;
create trigger trg_0req before insert or update on terc_medicao_ajustes for each row execute function fn_ajuste_req();
create trigger trg_req_saida after delete on terc_medicao_ajustes for each row execute function fn_ajuste_req();

-- ao enviar a medição, confere se ficou requisição aprovada de fora
select pg_temp._troca('terc_medicao_transicao(uuid, text, text)'::regprocedure,
  E'  fim := (m.competencia + interval ''1 month - 1 day'')::date;\n',
  E'  fim := (m.competencia + interval ''1 month - 1 day'')::date;\n  if p_acao = ''enviar'' and m.status in (''rascunho'',''devolvida'') then perform req_sincronizar_medicao(p_id); end if;\n');

-- ───────────── aprovação, atendimento e cancelamento ─────────────
create function requisicao_transicao(p_id uuid, p_acao text, p_motivo text default null, p_dados jsonb default '{}'::jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare r requisicoes; p perfil_t := meu_perfil(); novo text; lim numeric; quem text; v_ef text; mm uuid; st text; num text; me uuid;
begin
  select * into r from requisicoes where id = p_id for update;
  if not found or not acesso_obra(r.obra_id) then raise exception 'Requisição não encontrada.'; end if;
  num := 'R-' || lpad(r.numero::text, 4, '0');
  if p_acao in ('recusar','cancelar') and coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  quem := coalesce(regra('req_aprova', r.obra_id) #>> '{}', 'engenheiro');
  lim := nullif(regra('req_limite_engenheiro', r.obra_id) #>> '{}', '')::numeric;
  perform set_config('app.rpc', '1', true);

  if p_acao in ('aprovar','recusar') and r.status = 'solicitada' then
    if p not in ('engenheiro','diretor') or (quem = 'diretor' and p <> 'diretor') then
      raise exception 'A requisição é aprovada %.', case when quem = 'diretor' then 'pelo diretor (regra da empresa)' else 'pelo engenheiro ou pelo diretor' end; end if;
    if p_acao = 'recusar' then
      update requisicoes set status = 'recusada', motivo = p_motivo, aprovado_por = meu_nome(), aprovado_em = now() where id = p_id; novo := 'recusada';
    else
      if lim is not null and r.valor > lim and p <> 'diretor' then raise exception 'Requisição acima de R$ %: a aprovação é do diretor (regra da empresa).', to_char(lim, 'FM999G999G990D00'); end if;
      if r.contrato_id is not null and (select c.status from terc_contratos c where c.id = r.contrato_id) <> 'aprovado' then raise exception 'O contrato do terceiro precisa estar aprovado (e não encerrado).'; end if;
      v_ef := case when r.tipo = 'adiantamento' then 'desconta' when r.tipo = 'credito' then 'soma'
                   when r.tipo = 'manutencao' and r.terceiro_id is not null and coalesce(regra('req_manutencao_efeito', r.obra_id) #>> '{}', 'nada') = 'desconta' then 'desconta' else 'nenhum' end;
      if v_ef = 'nenhum' and (r.servico is null or r.cc is null) then raise exception 'Informe o serviço e o centro de custo: fornecimento e manutenção sem desconto são custo da obra.'; end if;
      -- a autorização vale pelo prazo da regra a partir da aprovação, quando o solicitante não informou outra data
      update requisicoes set status = 'aprovada', efeito = v_ef, aprovado_por = meu_nome(), aprovado_em = now(),
        validade = case when r.tipo <> 'credito' then coalesce(r.validade, hoje_br() + coalesce(nullif(regra('req_validade_dias', r.obra_id) #>> '{}', '')::numeric::int, 7)) end where id = p_id;
      novo := 'aprovada';
      if v_ef <> 'nenhum' then   -- medição em aberto do terceiro: o acerto entra na hora
        select m.id into mm from terc_medicoes m join terc_contratos c on c.id = m.contrato_id
          where m.obra_id = r.obra_id and m.status in ('rascunho','devolvida') and (m.contrato_id = r.contrato_id or (r.contrato_id is null and c.fornecedor_id = r.terceiro_id))
            and (m.competencia + interval '1 month - 1 day')::date >= r.data order by m.competencia limit 1;
        if mm is not null then perform req_sincronizar_medicao(mm); perform set_config('app.rpc', '1', true); end if;
        if mm is null and v_ef = 'desconta' and r.contrato_id is null and r.equipamento_id is not null then   -- ou medição de locação em aberto do equipamento
          select m.id into me from equip_medicoes m where m.obra_id = r.obra_id and m.equipamento_id = r.equipamento_id and m.status in ('rascunho','devolvida')
            and (m.competencia + interval '1 month - 1 day')::date >= r.data order by m.competencia limit 1;
          if me is not null then perform req_sincronizar_locacao(me); perform set_config('app.rpc', '1', true); end if;
        end if;
      end if;
    end if;
    perform notificar(null, r.created_by, r.obra_id, 'Requisição ' || num || case when novo = 'aprovada' then ' aprovada' else ' recusada' end,
      r.descricao || ' · R$ ' || to_char(r.valor, 'FM999G999G990D00') || case when novo = 'recusada' then ' · motivo: ' || p_motivo else ' · a autorização de compra já pode ser impressa.' end, 'requisicoes')
      where r.created_by is not null and r.created_by <> auth.uid();
  elsif p_acao = 'reincluir' and r.status in ('aprovada','atendida') and r.efeito in ('desconta','soma') and r.medicao_id is null and r.medir_apos is not null and p in ('controller','engenheiro','diretor') then
    -- foi deixada para a medição seguinte e o usuário voltou atrás: entra de novo na medição em aberto do terceiro
    update requisicoes set medir_apos = null where id = p_id; novo := r.status;
    select m.id into mm from terc_medicoes m join terc_contratos c on c.id = m.contrato_id
      where m.obra_id = r.obra_id and m.status in ('rascunho','devolvida') and (m.contrato_id = r.contrato_id or (r.contrato_id is null and c.fornecedor_id = r.terceiro_id))
        and (m.competencia + interval '1 month - 1 day')::date >= r.data order by m.competencia limit 1;
    if mm is not null then perform req_sincronizar_medicao(mm); perform set_config('app.rpc', '1', true); end if;
  elsif p_acao = 'atender' and r.status = 'aprovada' and r.tipo <> 'credito' and p in ('adm','adm_equip','controller','engenheiro','diretor') then
    update requisicoes set status = 'atendida', doc_fornecedor = nullif(trim(coalesce(p_dados->>'documento', '')), ''), atendida_em = coalesce(nullif(p_dados->>'data', '')::date, hoje_br()), atendida_por = meu_nome() where id = p_id;
    novo := 'atendida';
  elsif p_acao = 'cancelar' and r.status = 'solicitada' and (r.created_by = auth.uid() or p in ('controller','engenheiro','diretor')) then
    update requisicoes set status = 'cancelada', motivo = p_motivo where id = p_id; novo := 'cancelada';
  elsif p_acao = 'cancelar' and r.status in ('aprovada','atendida') and p in ('engenheiro','diretor') then
    if r.fechamento_id is not null then raise exception 'Esta requisição já entrou no fechamento do fornecedor. Cancele o fechamento antes.'; end if;
    if r.medicao_id is not null then
      select m.status into st from terc_medicoes m where m.id = r.medicao_id;
      if st in ('rascunho','devolvida') then delete from terc_medicao_ajustes a where a.origem = 'requisicao' and a.ref_id = r.id and a.medicao_id = r.medicao_id; perform set_config('app.rpc', '1', true);
      elsif st <> 'cancelada' then raise exception 'Esta requisição já entrou na medição enviada do terceiro. Para compensar, lance uma requisição de crédito ou um desconto na próxima medição.'; end if;
    end if;
    if r.equip_medicao_id is not null then
      select m.status into st from equip_medicoes m where m.id = r.equip_medicao_id;
      if st in ('rascunho','devolvida') then
        update equip_medicoes set desc_outros = greatest(desc_outros - r.valor, 0), obs = nullif(trim(both E'\n' from replace(replace(coalesce(obs, ''), req_linha_locacao(r), ''), E'\n\n', E'\n')), '') where id = r.equip_medicao_id;
      elsif st <> 'cancelada' then raise exception 'Esta requisição já entrou na medição de locação enviada. Para compensar, lance o acerto na próxima medição.'; end if;
    end if;
    update requisicoes set status = 'cancelada', motivo = p_motivo, medicao_id = null, equip_medicao_id = null where id = p_id; novo := 'cancelada';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, r.status; end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;
revoke all on function requisicao_transicao(uuid, text, text, jsonb) from public, anon; grant execute on function requisicao_transicao(uuid, text, text, jsonb) to authenticated;

-- lista para a tela: a requisição com fornecedor, terceiro, contrato, equipamento, medição e fechamento
create function requisicoes_lista(p_obra uuid, p_ini date, p_fim date)
returns table (id uuid, numero int, data date, tipo text, status text, efeito text, descricao text, valor numeric, validade date, fornecedor_id uuid, fornecedor text, fornecedor_cnpj text,
  terceiro_id uuid, terceiro text, contrato_id uuid, contrato text, equipamento_id uuid, equipamento text, equip_desc text, servico text, cc text, solicitado_por text, solicitado_em timestamptz,
  aprovado_por text, aprovado_em timestamptz, doc_fornecedor text, atendida_em date, motivo text, medicao_id uuid, medicao_tipo text, medicao_comp date, medicao_status text, medir_apos date,
  fechamento_id uuid, fechamento_comp date, minha boolean, anexos int)
language sql stable security definer set search_path = public as $$
  select q.id, q.numero, q.data, q.tipo, q.status, q.efeito, q.descricao, q.valor, q.validade, q.fornecedor_id, f.razao, f.cnpj, q.terceiro_id, t.razao, q.contrato_id,
         case when c.id is not null then coalesce(c.numero || ' · ', '') || c.objeto end, q.equipamento_id, e.codigo || coalesce(' · ' || nullif(e.placa, ''), ''), e.descricao, q.servico, q.cc,
         q.solicitado_por, q.solicitado_em, q.aprovado_por, q.aprovado_em, q.doc_fornecedor, q.atendida_em, q.motivo, coalesce(q.medicao_id, q.equip_medicao_id), case when q.medicao_id is not null then 'terceiro' when q.equip_medicao_id is not null then 'locacao' end,
         coalesce(m.competencia, em.competencia), coalesce(m.status, em.status), q.medir_apos, q.fechamento_id, fe.competencia,
         q.created_by = auth.uid(), (select count(*)::int from anexos_doc x where x.tipo = 'requisicao' and x.ref_id = q.id)
  from requisicoes q left join fornecedores f on f.id = q.fornecedor_id left join fornecedores t on t.id = q.terceiro_id left join terc_contratos c on c.id = q.contrato_id
  left join equipamentos e on e.id = q.equipamento_id left join terc_medicoes m on m.id = q.medicao_id left join equip_medicoes em on em.id = q.equip_medicao_id left join req_fechamentos fe on fe.id = q.fechamento_id
  where q.obra_id = p_obra and meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip','financeiro') and acesso_obra(p_obra)
    and (q.data between p_ini and p_fim                                                                    -- as do período
         or (q.data < p_ini and (q.status in ('solicitada','aprovada')                                     -- e as que ainda pedem alguma ação
             or (q.status = 'atendida' and q.tipo <> 'credito' and q.fechamento_id is null)
             or (q.status in ('aprovada','atendida') and q.efeito in ('desconta','soma') and ((q.medicao_id is null and q.equip_medicao_id is null) or coalesce(m.status, em.status) in ('rascunho','devolvida','cancelada'))))))
  order by q.numero desc
$$;
revoke all on function requisicoes_lista(uuid, date, date) from public, anon; grant execute on function requisicoes_lista(uuid, date, date) to authenticated;

-- o custo que nasce do fechamento já está aprovado: cada requisição foi aprovada no valor exato antes da compra
select pg_temp._troca('fn_terceiro_aprovacao()'::regprocedure,
  E'new.aprovacao := case meu_perfil() when ''diretor'' then ''aprovada'' when ''engenheiro'' then ''aguardando_diretor'' else ''aguardando_engenheiro'' end;',
  E'new.aprovacao := case when new.req_fechamento_id is not null and em_rpc() then ''aprovada'' else case meu_perfil() when ''diretor'' then ''aprovada'' when ''engenheiro'' then ''aguardando_diretor'' else ''aguardando_engenheiro'' end end;');

-- ───────────── 8.4 fechar o mês do fornecedor: confere as requisições e gera as contas a pagar ─────────────
-- Fornecimento e manutenção sem desconto viram custo da obra (lançamento de terceiro, com a aprovação do fluxo já existente).
-- Adiantamento não é custo: a obra paga o fornecedor por conta do terceiro e abate na medição dele; vira título avulso de adiantamento.
create function req_fechar(p_obra uuid, p_fornecedor uuid, p_comp date, p_ids uuid[], p_documento text, p_vencimento date, p_obs text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare c_ini date := date_trunc('month', p_comp)::date; c_fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date; v_data date; v_razao text; v_id uuid; n int;
        v_tot numeric; v_adi numeric; v_custo numeric; v_ref text; v_nums text;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('controller','engenheiro','diretor') then raise exception 'O fechamento do fornecedor é feito pelo controller, pelo engenheiro ou pelo diretor.'; end if;
  if p_vencimento is null then raise exception 'Informe o vencimento do pagamento ao fornecedor.'; end if;
  if coalesce(array_length(p_ids, 1), 0) = 0 then raise exception 'Marque ao menos uma requisição para fechar.'; end if;
  select razao into v_razao from fornecedores where id = p_fornecedor;
  if v_razao is null then raise exception 'Fornecedor não encontrado.'; end if;
  select count(*), coalesce(sum(q.valor), 0), coalesce(sum(q.valor) filter (where q.efeito = 'desconta'), 0), coalesce(sum(q.valor) filter (where q.efeito = 'nenhum'), 0),
         string_agg('R-' || lpad(q.numero::text, 4, '0'), ', ' order by q.numero)
    into n, v_tot, v_adi, v_custo, v_nums
  from requisicoes q where q.id = any(p_ids) and q.obra_id = p_obra and q.fornecedor_id = p_fornecedor and q.status in ('aprovada','atendida') and q.fechamento_id is null and q.tipo <> 'credito' and q.data <= c_fim;
  if n <> (select count(distinct x) from unnest(p_ids) x) then raise exception 'Há requisição marcada que não é deste fornecedor, não está aprovada, é posterior ao mês ou já foi fechada. Atualize a tela e confira.'; end if;
  v_data := least(c_fim, greatest(hoje_br(), c_ini));
  if v_custo > 0 and mes_fechado(p_obra, v_data) then raise exception 'O mês de % já está fechado: reabra o mês para lançar o custo das requisições.', to_char(c_ini, 'MM/YYYY'); end if;
  v_ref := 'FECH-REQ ' || to_char(c_ini, 'MM/YYYY') || coalesce(' · ' || nullif(trim(p_documento), ''), '');
  perform set_config('app.rpc', '1', true);
  insert into req_fechamentos (obra_id, fornecedor_id, competencia, documento, vencimento, obs, n, total, adiantamentos, custo)
  values (p_obra, p_fornecedor, c_ini, nullif(trim(coalesce(p_documento, '')), ''), p_vencimento, nullif(trim(coalesce(p_obs, '')), ''), n, v_tot, v_adi, v_custo) returning id into v_id;
  update requisicoes q set fechamento_id = v_id, status = 'atendida', atendida_em = coalesce(q.atendida_em, hoje_br()), atendida_por = coalesce(q.atendida_por, meu_nome()) where q.id = any(p_ids);
  insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref, fornecedor_id, vencimento, req_fechamento_id)
  select p_obra, v_data, q.servico, q.cc, 'terceiro', v_razao || ' · requisições ' || string_agg('R-' || lpad(q.numero::text, 4, '0') || ' ' || q.descricao, '; ' order by q.numero), sum(q.valor), v_ref, p_fornecedor, p_vencimento, v_id
  from requisicoes q where q.fechamento_id = v_id and q.efeito = 'nenhum' group by q.servico, q.cc;
  if v_adi > 0 then
    insert into fin_avulsos (obra_id, tipo, categoria, descricao, favorecido, documento, vencimento, valor, criado_por, req_fechamento_id)
    select p_obra, 'pagar', 'adiantamento', 'Requisições por conta de terceiros (abatidas na medição deles): ' || string_agg('R-' || lpad(q.numero::text, 4, '0') || ' ' || q.descricao, '; ' order by q.numero),
           v_razao, v_ref, p_vencimento, v_adi, meu_nome(), v_id
    from requisicoes q where q.fechamento_id = v_id and q.efeito = 'desconta';
  end if;
  perform set_config('app.rpc', '', true);
  return v_id;
end $$;
revoke all on function req_fechar(uuid, uuid, date, uuid[], text, date, text) from public, anon; grant execute on function req_fechar(uuid, uuid, date, uuid[], text, date, text) to authenticated;

create function req_fechamento_cancelar(p_id uuid, p_motivo text) returns void language plpgsql security definer set search_path = public as $$
declare f req_fechamentos;
begin
  select * into f from req_fechamentos where id = p_id for update;
  if not found or not acesso_obra(f.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'O fechamento é cancelado pelo engenheiro ou pelo diretor.'; end if;
  if f.cancelado then raise exception 'Este fechamento já foi cancelado.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  if exists (select 1 from lancamentos_custo l where l.req_fechamento_id = p_id and not l.cancelado
             and (exists (select 1 from fin_estado e where e.origem = 'terceiro' and e.origem_id = l.id::text and e.pago_em is not null)
                  or exists (select 1 from fin_parciais x where x.origem = 'terceiro' and x.origem_id = l.id::text)))
     or exists (select 1 from fin_avulsos a where a.req_fechamento_id = p_id and not a.cancelado
             and (exists (select 1 from fin_estado e where e.origem = 'avulso' and e.origem_id = a.id::text and e.pago_em is not null)
                  or exists (select 1 from fin_parciais x where x.origem = 'avulso' and x.origem_id = a.id::text))) then
    raise exception 'Já há pagamento (ou baixa parcial) em título deste fechamento. Estorne a baixa no Financeiro antes de cancelar.'; end if;
  perform set_config('app.rpc', '1', true);
  update lancamentos_custo set cancelado = true, cancelado_motivo = 'Fechamento de requisições cancelado: ' || p_motivo, cancelado_por = meu_nome(), cancelado_em = now() where req_fechamento_id = p_id and not cancelado;
  update fin_avulsos set cancelado = true, cancelado_motivo = 'Fechamento de requisições cancelado: ' || p_motivo where req_fechamento_id = p_id and not cancelado;
  update requisicoes set fechamento_id = null where fechamento_id = p_id;
  update req_fechamentos set cancelado = true, cancelado_motivo = p_motivo, cancelado_por = meu_nome(), cancelado_em = now() where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;
revoke all on function req_fechamento_cancelar(uuid, text) from public, anon; grant execute on function req_fechamento_cancelar(uuid, text) to authenticated;

-- fechamentos do período com o fornecedor e a situação dos títulos gerados
create function req_fechamentos_lista(p_obra uuid, p_ini date, p_fim date)
returns table (id uuid, competencia date, fornecedor_id uuid, fornecedor text, documento text, vencimento date, obs text, n int, total numeric, adiantamentos numeric, custo numeric,
  cancelado boolean, cancelado_motivo text, fechado_por text, fechado_em timestamptz, custo_aprovacao text, requisicoes text)
language sql stable security definer set search_path = public as $$
  select f.id, f.competencia, f.fornecedor_id, fo.razao, f.documento, f.vencimento, f.obs, f.n, f.total, f.adiantamentos, f.custo, f.cancelado, f.cancelado_motivo, f.fechado_por, f.fechado_em,
         (select case when bool_and(l.aprovacao = 'aprovada') then 'aprovada' else min(l.aprovacao) end from lancamentos_custo l where l.req_fechamento_id = f.id and not l.cancelado),
         (select string_agg('R-' || lpad(q.numero::text, 4, '0'), ', ' order by q.numero) from requisicoes q where q.fechamento_id = f.id)
  from req_fechamentos f join fornecedores fo on fo.id = f.fornecedor_id
  where f.obra_id = p_obra and f.competencia between date_trunc('month', p_ini)::date and p_fim and meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip','financeiro') and acesso_obra(p_obra)
  order by f.fechado_em desc
$$;
revoke all on function req_fechamentos_lista(uuid, date, date) from public, anon; grant execute on function req_fechamentos_lista(uuid, date, date) to authenticated;

-- opções do formulário (equipamentos e contratos aprovados), também para o ADM da obra, que não enxerga esses cadastros
create function req_opcoes(p_obra uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select case when meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(p_obra) then jsonb_build_object(
    'equipamentos', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'codigo', e.codigo, 'placa', e.placa, 'descricao', e.descricao, 'propriedade', e.propriedade, 'locador_id', e.locador_id,
                      'servico', e.servico, 'cc', e.cc) order by e.codigo), '[]'::jsonb) from equipamentos e where e.ativo and (e.obra_id = p_obra or e.obra_id is null)),
    'contratos', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'numero', c.numero, 'objeto', c.objeto, 'fornecedor_id', c.fornecedor_id, 'equipamento_id', c.equipamento_id) order by c.numero, c.objeto), '[]'::jsonb)
                  from terc_contratos c where c.obra_id = p_obra and c.status = 'aprovado'))
  else '{"equipamentos":[],"contratos":[]}'::jsonb end
$$;
revoke all on function req_opcoes(uuid) from public, anon; grant execute on function req_opcoes(uuid) to authenticated;

-- nota, cupom ou foto da entrega anexados à requisição
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao','producao','terc_contrato','equip_contrato','obra_contrato','entrada_ticket','abastecimento','requisicao'));
drop policy sel on anexos_doc; drop policy ins on anexos_doc;
create policy sel on anexos_doc for select to authenticated using (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller','financeiro') or (eh('adm_equip') and tipo in ('equip_contrato','abastecimento'))
  or (eh('adm','adm_equip') and tipo in ('entrada_ticket','requisicao'))));
create policy ins on anexos_doc for insert to authenticated with check (
  acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao') or (eh('adm_equip') and tipo in ('equip_contrato','abastecimento')) or (eh('adm','adm_equip') and tipo in ('entrada_ticket','requisicao'))) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = ref_id and p.obra_id = anexos_doc.obra_id)
            when 'producao' then ref_id = obra_id
            when 'obra_contrato' then ref_id = obra_id
            when 'terc_contrato' then exists (select 1 from terc_contratos c where c.id = ref_id and c.obra_id = anexos_doc.obra_id)
            when 'equip_contrato' then exists (select 1 from equipamentos e where e.id = ref_id and e.obra_id = anexos_doc.obra_id)
            when 'entrada_ticket' then exists (select 1 from entradas_material t where t.id = ref_id and t.obra_id = anexos_doc.obra_id)
            when 'abastecimento' then exists (select 1 from equip_apontamentos a where a.id = ref_id and a.obra_id = anexos_doc.obra_id)
            when 'requisicao' then exists (select 1 from requisicoes r where r.id = ref_id and r.obra_id = anexos_doc.obra_id)
            else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);
