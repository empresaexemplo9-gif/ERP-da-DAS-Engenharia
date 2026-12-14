-- ERP DAS Engenharia · checklist de equipamento (entrada, saída e diário) e ocorrências mecânicas (seções 6.2 e 6.7)

alter table obras add column chk_prazo_dias int not null default 5;      -- prazo para o dono validar o checklist

create table chk_modelos (
  id uuid primary key default gen_random_uuid(),
  nome text not null unique,                       -- tipo de equipamento
  acessorios text[] not null default '{}',
  ativo boolean not null default true
);
create table chk_itens (
  id uuid primary key default gen_random_uuid(),
  modelo_id uuid not null references chk_modelos(id) on delete cascade,
  grupo text not null,
  descricao text not null,
  ordem int not null default 0
);
alter table equipamentos add column modelo_id uuid references chk_modelos(id);

create table chk (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  equipamento_id uuid not null references equipamentos(id),
  tipo text not null check (tipo in ('entrada','saida','diario')),
  data_hora timestamptz not null default now(),
  medidor numeric, tanque text check (tanque in ('vazio','1/4','1/2','3/4','cheio')),
  origem_destino text, operador text, obs text,
  acessorios jsonb not null default '{}',
  status text not null default 'rascunho' check (status in ('rascunho','finalizado')),
  feito_por text default meu_nome(), finalizado_em timestamptz, assinatura_path text,
  -- validação pelo dono do equipamento (entrada e saída)
  token uuid not null default gen_random_uuid(),
  validacao text check (validacao in ('pendente','validado','contestado')),
  enviado_em timestamptz, lido_em timestamptz, respondido_em timestamptz, validacao_comentario text
);
create index on chk (obra_id, equipamento_id, data_hora);
create unique index chk_token on chk (token);

create table chk_respostas (
  chk_id uuid not null references chk(id) on delete cascade,
  item_id uuid not null,
  grupo text not null, descricao text not null, ordem int not null default 0,
  resposta text check (resposta in ('ok','nao_ok','na')),
  obs text, foto_path text,
  primary key (chk_id, item_id)
);
create table chk_fotos (
  id uuid primary key default gen_random_uuid(),
  chk_id uuid not null references chk(id) on delete cascade,
  tipo text not null check (tipo in ('frente','traseira','lateral_esq','lateral_dir','painel','pneus','tanque','avaria')),
  path text not null
);

create table ocorrencias (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  equipamento_id uuid not null references equipamentos(id),
  chk_id uuid references chk(id) on delete set null,
  tipo text not null default 'corretiva' check (tipo in ('preventiva','corretiva','avaria')),
  descricao text not null,
  parada_em timestamptz not null default now(), liberado_em timestamptz,
  mecanico text, custo numeric not null default 0, solucao text,
  status text not null default 'aberta' check (status in ('aberta','resolvida')),
  aberto_por text default meu_nome()
);

-- ---------------------------------------------------------------- regras
create function fn_chk_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare st text; r record;
begin
  r := coalesce(new, old);
  if auth.uid() is null or em_rpc() then return r; end if;
  if tg_table_name = 'chk' then
    if tg_op = 'INSERT' then raise exception 'Abra o checklist pelo botão “Novo checklist”.'; end if;
    st := old.status;
    if tg_op = 'UPDATE' and (new.status is distinct from old.status or new.validacao is distinct from old.validacao or new.token is distinct from old.token) then
      raise exception 'A situação do checklist só muda ao finalizar ou pela resposta do dono.'; end if;
  else
    select status into st from chk where id = r.chk_id;
  end if;
  if st = 'finalizado' then raise exception 'Checklist finalizado não pode ser alterado.'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on chk for each row execute function fn_chk_guard();
create trigger trg_guard before insert or update or delete on chk_respostas for each row execute function fn_chk_guard();
create trigger trg_guard before insert or update or delete on chk_fotos for each row execute function fn_chk_guard();

-- o equipamento está na obra (tem checklist de entrada finalizado e ainda sem saída) numa data?
create function chk_na_obra(p_equip uuid, p_obra uuid, p_data date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from chk e where e.equipamento_id = p_equip and e.obra_id = p_obra and e.tipo = 'entrada' and e.status = 'finalizado' and e.data_hora::date <= p_data
    and not exists (select 1 from chk s where s.equipamento_id = p_equip and s.obra_id = p_obra and s.tipo = 'saida' and s.status = 'finalizado' and s.data_hora > e.data_hora and s.data_hora::date < p_data))
$$;

-- sem checklist de entrada, o equipamento não recebe apontamento de horas nem diesel
create function fn_apont_chk() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not em_rpc() and not chk_na_obra(new.equipamento_id, new.obra_id, new.data) then
    raise exception 'Equipamento sem checklist de entrada finalizado nesta obra para esta data (ou já com checklist de saída). Faça o checklist antes de apontar.'; end if;
  return new;
end $$;
create trigger trg_chk before insert or update on equip_apontamentos for each row execute function fn_apont_chk();

create function chk_novo(p_equip uuid, p_obra uuid, p_tipo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare e equipamentos; nid uuid; aberto boolean;
begin
  if meu_perfil() not in ('adm_equip','engenheiro','diretor') or not acesso_obra(p_obra) then raise exception 'Sem permissão para fazer checklist nesta obra.'; end if;
  select * into e from equipamentos where id = p_equip;
  if not found then raise exception 'Equipamento não encontrado.'; end if;
  if e.modelo_id is null then raise exception 'Defina o modelo de checklist do equipamento no cadastro de frota.'; end if;
  aberto := chk_na_obra(p_equip, p_obra, current_date + 1);
  if p_tipo = 'entrada' and aberto then raise exception 'Este equipamento já tem checklist de entrada nesta obra, sem saída.'; end if;
  if p_tipo in ('saida','diario') and not aberto then raise exception 'O equipamento precisa do checklist de entrada antes do diário ou da saída.'; end if;
  if exists (select 1 from chk where equipamento_id = p_equip and obra_id = p_obra and tipo = p_tipo and status = 'rascunho') then
    raise exception 'Já existe um checklist deste tipo em rascunho para o equipamento.'; end if;
  if p_tipo = 'diario' and exists (select 1 from chk where equipamento_id = p_equip and obra_id = p_obra and tipo = 'diario' and data_hora::date = current_date) then
    raise exception 'O checklist diário de hoje já foi feito para este equipamento.'; end if;
  perform set_config('app.rpc', '1', true);
  insert into chk (obra_id, equipamento_id, tipo, acessorios)
  values (p_obra, p_equip, p_tipo, coalesce((select jsonb_object_agg(a, false) from unnest((select acessorios from chk_modelos where id = e.modelo_id)) a), '{}'))
  returning id into nid;
  insert into chk_respostas (chk_id, item_id, grupo, descricao, ordem)
    select nid, i.id, i.grupo, i.descricao, i.ordem from chk_itens i where i.modelo_id = e.modelo_id;
  perform set_config('app.rpc', '', true);
  return nid;
end $$;

create function chk_finalizar(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c chk; n int; falt text;
begin
  select * into c from chk where id = p_id for update;
  if not found or not acesso_obra(c.obra_id) or meu_perfil() not in ('adm_equip','engenheiro','diretor') then raise exception 'Checklist não encontrado.'; end if;
  if c.status <> 'rascunho' then raise exception 'Checklist já finalizado.'; end if;
  select count(*) into n from chk_respostas where chk_id = p_id and resposta is null;
  if n > 0 then raise exception 'Faltam % item(ns) sem resposta.', n; end if;
  select count(*) into n from chk_respostas where chk_id = p_id and resposta = 'nao_ok' and foto_path is null;
  if n > 0 then raise exception '% item(ns) NÃO OK estão sem foto.', n; end if;
  if c.medidor is null then raise exception 'Informe o horímetro ou odômetro.'; end if;
  if c.tipo in ('entrada','saida') then
    if c.tanque is null or coalesce(trim(c.origem_destino), '') = '' then raise exception 'Informe o nível do tanque e a origem/destino.'; end if;
    select string_agg(t, ', ') into falt from unnest(array['frente','traseira','lateral_esq','lateral_dir','painel','pneus']) t
      where not exists (select 1 from chk_fotos f where f.chk_id = p_id and f.tipo = t);
    if falt is not null then raise exception 'Faltam as fotos obrigatórias: %.', falt; end if;
  end if;
  perform set_config('app.rpc', '1', true);
  update chk set status = 'finalizado', finalizado_em = now(), feito_por = meu_nome(),
         validacao = case when c.tipo in ('entrada','saida') then 'pendente' end,
         enviado_em = case when c.tipo in ('entrada','saida') then now() end where id = p_id;
  -- todo item NÃO OK vira ocorrência para o mecânico (se ainda não houver uma aberta igual)
  insert into ocorrencias (obra_id, equipamento_id, chk_id, tipo, descricao)
  select c.obra_id, c.equipamento_id, p_id, 'corretiva', r.grupo || ': ' || r.descricao || coalesce(' · ' || nullif(trim(r.obs), ''), '')
  from chk_respostas r where r.chk_id = p_id and r.resposta = 'nao_ok'
    and not exists (select 1 from ocorrencias o where o.equipamento_id = c.equipamento_id and o.status = 'aberta' and o.descricao like r.grupo || ': ' || r.descricao || '%');
  perform set_config('app.rpc', '', true);
end $$;

-- situação da validação, contando o prazo sem resposta
create function chk_situacao(c chk, prazo int) returns text language sql stable as $$
  select case when c.validacao = 'pendente' and c.enviado_em < now() - make_interval(days => prazo) then 'sem_resposta' else c.validacao end
$$;

-- página pública do dono do equipamento: acessa só com o código do link
create function chk_publico(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c chk; j jsonb;
begin
  select * into c from chk where token = p_token and status = 'finalizado' and tipo in ('entrada','saida');
  if not found then return null; end if;
  if c.lido_em is null then perform set_config('app.rpc', '1', true); update chk set lido_em = now() where id = c.id; perform set_config('app.rpc', '', true); end if;
  select jsonb_build_object('tipo', c.tipo, 'data_hora', c.data_hora, 'medidor', c.medidor, 'tanque', c.tanque, 'origem_destino', c.origem_destino, 'obs', c.obs,
    'feito_por', c.feito_por, 'validacao', chk_situacao(c, o.chk_prazo_dias), 'comentario', c.validacao_comentario, 'respondido_em', c.respondido_em,
    'obra', o.codigo || ' · ' || o.nome, 'equipamento', e.codigo || ' · ' || e.descricao || coalesce(' · ' || e.placa, ''), 'acessorios', c.acessorios,
    'itens', (select count(*) from chk_respostas r where r.chk_id = c.id),
    'nao_ok', coalesce((select jsonb_agg(jsonb_build_object('grupo', r.grupo, 'descricao', r.descricao, 'obs', r.obs) order by r.ordem) from chk_respostas r where r.chk_id = c.id and r.resposta = 'nao_ok'), '[]'),
    'fotos', (select count(*) from chk_fotos f where f.chk_id = c.id))
  into j from obras o, equipamentos e where o.id = c.obra_id and e.id = c.equipamento_id;
  return j;
end $$;

create function chk_responder(p_token uuid, p_aceito boolean, p_comentario text) returns text
language plpgsql security definer set search_path = public as $$
declare c chk;
begin
  select * into c from chk where token = p_token and status = 'finalizado' and tipo in ('entrada','saida') for update;
  if not found then raise exception 'Link inválido.'; end if;
  if c.validacao <> 'pendente' then raise exception 'Este checklist já foi respondido.'; end if;
  if not p_aceito and coalesce(trim(p_comentario), '') = '' then raise exception 'Para contestar, descreva o motivo.'; end if;
  perform set_config('app.rpc', '1', true);
  update chk set validacao = case when p_aceito then 'validado' else 'contestado' end, validacao_comentario = nullif(trim(p_comentario), ''), respondido_em = now() where id = c.id;
  perform set_config('app.rpc', '', true);
  return case when p_aceito then 'validado' else 'contestado' end;
end $$;

-- ---------------------------------------------------------------- permissões
do $$ declare t text; begin
  foreach t in array array['chk_modelos','chk_itens','chk','chk_respostas','chk_fotos','ocorrencias'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
  end loop;
  foreach t in array array['chk','ocorrencias'] loop
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;
create policy sel on chk_modelos for select to authenticated using (not eh('pendente'));
create policy esc on chk_modelos for all to authenticated using (eh('adm_equip','engenheiro','diretor')) with check (eh('adm_equip','engenheiro','diretor'));
create policy sel on chk_itens for select to authenticated using (not eh('pendente'));
create policy esc on chk_itens for all to authenticated using (eh('adm_equip','engenheiro','diretor')) with check (eh('adm_equip','engenheiro','diretor'));
create policy sel on chk for select to authenticated using (eh('adm_equip','engenheiro','diretor','controller') and acesso_obra(obra_id));
create policy upd on chk for update to authenticated using (eh('adm_equip','engenheiro','diretor') and acesso_obra(obra_id)) with check (eh('adm_equip','engenheiro','diretor') and acesso_obra(obra_id));
create policy del on chk for delete to authenticated using (eh('adm_equip','engenheiro','diretor') and acesso_obra(obra_id));
create policy sel on chk_respostas for select to authenticated using (exists (select 1 from chk c where c.id = chk_id));
create policy upd on chk_respostas for update to authenticated using (eh('adm_equip','engenheiro','diretor') and exists (select 1 from chk c where c.id = chk_id)) with check (eh('adm_equip','engenheiro','diretor') and exists (select 1 from chk c where c.id = chk_id));
create policy sel on chk_fotos for select to authenticated using (exists (select 1 from chk c where c.id = chk_id));
create policy ins on chk_fotos for insert to authenticated with check (eh('adm_equip','engenheiro','diretor') and exists (select 1 from chk c where c.id = chk_id));
create policy del on chk_fotos for delete to authenticated using (eh('adm_equip','engenheiro','diretor') and exists (select 1 from chk c where c.id = chk_id));
create policy sel on ocorrencias for select to authenticated using (eh('adm_equip','engenheiro','diretor','controller') and acesso_obra(obra_id));
create policy esc on ocorrencias for all to authenticated using (eh('adm_equip','engenheiro','diretor') and acesso_obra(obra_id)) with check (eh('adm_equip','engenheiro','diretor') and acesso_obra(obra_id));

revoke execute on all functions in schema public from public, anon;
grant execute on function chk_na_obra(uuid, uuid, date), chk_novo(uuid, uuid, text), chk_finalizar(uuid), chk_situacao(chk, int) to authenticated;
grant execute on function chk_publico(uuid), chk_responder(uuid, boolean, text) to anon, authenticated;   -- o dono do equipamento não tem login
revoke execute on function fn_chk_guard(), fn_apont_chk() from authenticated;

insert into storage.buckets (id, name, public) values ('equip', 'equip', false) on conflict do nothing;
create policy equip_sel on storage.objects for select to authenticated
  using (bucket_id = 'equip' and public.eh('adm_equip','engenheiro','diretor','controller') and public.acesso_obra(((storage.foldername(name))[1])::uuid));
create policy equip_ins on storage.objects for insert to authenticated
  with check (bucket_id = 'equip' and public.eh('adm_equip','engenheiro','diretor') and public.acesso_obra(((storage.foldername(name))[1])::uuid));

-- ---------------------------------------------------------------- modelos de checklist dos Anexos 24 a 29 (o ADM de equipamentos cria novos sem programador)
do $$
declare m uuid; n int;
  lub_v text[] := array['Verificar se o veículo está lubrificado (engraxado)'];
  lub_e text[] := array['Verificar se o equipamento está lubrificado (engraxado)'];
  cal text[] := array['Verificar se os pneus estão cheios (calibragem correta)'];
  ele text[] := array['Verificar funcionamento de faróis/setas/lanternas', 'Testar com acionamento a buzina e alarme de ré', 'Verificar condição de partida do motor', 'Erros e códigos de falhas eletrônicos'];
  mot text[] := array['Verificar vazamentos de óleo', 'Verificar nível de óleo', 'Verificar sons e vibrações anormais', 'Drenar água do filtro separador (caso seja necessário)'];
  arr_v text[] := array['Verificar vazamentos de fluido de arrefecimento (água)', 'Verificar nível do fluido de arrefecimento (água)'];
  arr_e text[] := array['Verificar encaixe/aperto da tampa', 'Verificar nível do fluido de arrefecimento'];
  est_v text[] := array['Verificar dano no painel e em botões', 'Verificar funcionamento dos marcadores do painel', 'Verificar lanternas internas', 'Verificar estado do para-brisa', 'Verificar cinto de segurança do motorista', 'Verificar extintor de incêndio. Está carregado?'];
  est_e text[] := array['Verificar a situação do assento do operador', 'Verificar comandos de joystick/comandos de painel', 'Verificar lanternas internas', 'Verificar estado do para-brisa', 'Verificar cinto de segurança'];
  ar text[] := array['Funcionamento do ar-condicionado'];
  freio text[] := array['Verificar qualidade do enchimento do balão'];
  tra text[] := array['Verificar nível de óleo da transmissão', 'Verificar sons e vibrações anormais'];
  hid text[] := array['Verificar sons e vibrações anormais', 'Conferir nível de óleo hidráulico'];
  r record;
begin
  for r in select * from (values
    ('Caminhão de apoio', array['Macaco','Estepe','Chave de roda','Triângulo','Extintor','Ferramentas'], jsonb_build_array(
      jsonb_build_array('Lubrificação', to_jsonb(lub_v)), jsonb_build_array('Pneus', to_jsonb(cal)), jsonb_build_array('Elétrica', to_jsonb(ele)), jsonb_build_array('Motor', to_jsonb(mot)),
      jsonb_build_array('Caixa de marcha', to_jsonb(array['Verificar vazamentos na caixa de marcha', 'Verificar sons e vibrações anormais', 'Inspecionar vazamento no cubo de roda (vazamento de óleo na roda)', 'Verificar condições dos pneus'])),
      jsonb_build_array('Arrefecimento', to_jsonb(arr_v)), jsonb_build_array('Estação do operador', to_jsonb(est_v)), jsonb_build_array('Sistema de ar / freios', to_jsonb(freio)))),
    ('Caminhão espargidor', array['Macaco','Estepe','Chave de roda','Triângulo','Extintor','Ferramentas','Caneta espargidora'], jsonb_build_array(
      jsonb_build_array('Lubrificação', to_jsonb(lub_v)), jsonb_build_array('Pneus', to_jsonb(cal)), jsonb_build_array('Elétrica', to_jsonb(ele)), jsonb_build_array('Motor', to_jsonb(mot)),
      jsonb_build_array('Transmissão', to_jsonb(array['Verificar vazamentos de óleo da transmissão', 'Verificar sons e vibrações anormais', 'Inspecionar vazamento no cubo de roda (vazamento de óleo na roda)', 'Verificar condições dos pneus e a calibragem'])),
      jsonb_build_array('Arrefecimento', to_jsonb(arr_v)), jsonb_build_array('Estação do operador', to_jsonb(est_v)),
      jsonb_build_array('Espargidor', to_jsonb(array['Verificar barra', 'Inspecionar graxeiros de barra e bomba', 'Inspecionar bicos', 'Inspecionar mangueiras de ar comprimido', 'Inspecionar copos (pistões pneumáticos)', 'Verificar pressão pneumática'])),
      jsonb_build_array('Sistema de ar / freios', to_jsonb(freio)))),
    ('Mini pá carregadeira', array['Caçamba','Extintor','Ferramentas'], jsonb_build_array(
      jsonb_build_array('Lubrificação', to_jsonb(lub_e)), jsonb_build_array('Hidráulico', to_jsonb(hid || array['Verificar situação dos joysticks de acionamento', 'Testar trava do sistema hidráulico'])),
      jsonb_build_array('Elétrica', to_jsonb(ele)), jsonb_build_array('Motor', to_jsonb(mot)), jsonb_build_array('Transmissão', to_jsonb(tra)), jsonb_build_array('Arrefecimento', to_jsonb(arr_e)),
      jsonb_build_array('Estação do operador', to_jsonb(est_e)), jsonb_build_array('Ar-condicionado', to_jsonb(ar)), jsonb_build_array('Pneus', to_jsonb(cal)))),
    ('Rolo compactador liso', array['Extintor','Ferramentas'], jsonb_build_array(
      jsonb_build_array('Lubrificação', to_jsonb(lub_e)), jsonb_build_array('Hidráulico', to_jsonb(hid)), jsonb_build_array('Elétrica', to_jsonb(ele)), jsonb_build_array('Motor', to_jsonb(mot)),
      jsonb_build_array('Arrefecimento', to_jsonb(arr_e)), jsonb_build_array('Estação do operador', to_jsonb(est_e)), jsonb_build_array('Estrutura', to_jsonb(array['Verificar raspadores do rolo'])), jsonb_build_array('Ar-condicionado', to_jsonb(ar)))),
    ('Rolo compactador de pneu', array['Extintor','Ferramentas'], jsonb_build_array(
      jsonb_build_array('Lubrificação', to_jsonb(lub_e)), jsonb_build_array('Hidráulico', to_jsonb(hid)), jsonb_build_array('Elétrica', to_jsonb(ele)), jsonb_build_array('Motor', to_jsonb(mot)),
      jsonb_build_array('Arrefecimento', to_jsonb(arr_e)), jsonb_build_array('Estação do operador', to_jsonb(est_e)),
      jsonb_build_array('Pneus', to_jsonb(array['Verificar raspadores dos pneus', 'Verificar conservação dos pneus', 'Verificar linha de ar de enchimento dos pneus'] || cal)), jsonb_build_array('Ar-condicionado', to_jsonb(ar)))),
    ('Vibroacabadora', array['Mesa','Rosca sem fim','Extintor','Ferramentas'], jsonb_build_array(
      jsonb_build_array('Lubrificação', to_jsonb(lub_e)), jsonb_build_array('Hidráulico', to_jsonb(array['Verificar sons e vibrações anormais', 'Inspecionar vazamento hidráulico em componentes'])),
      jsonb_build_array('Elétrica', to_jsonb(ele)), jsonb_build_array('Motor', to_jsonb(mot)), jsonb_build_array('Transmissão', to_jsonb(tra)), jsonb_build_array('Arrefecimento', to_jsonb(arr_e)),
      jsonb_build_array('Estação do operador', to_jsonb(est_e)), jsonb_build_array('Sistema de aplicação', to_jsonb(array['Verificar aperto dos parafusos da rosca sem fim', 'Inspecionar visualmente a mesa', 'Inspecionar visualmente o silo de massa']))))
  ) v(nome, acess, grupos) loop
    insert into chk_modelos (nome, acessorios) values (r.nome, r.acess) returning id into m;
    n := 0;
    insert into chk_itens (modelo_id, grupo, descricao, ordem)
    select m, g.value->>0, it.value #>> '{}', (g.ordinality * 100 + it.ordinality)::int
    from jsonb_array_elements(r.grupos) with ordinality g, jsonb_array_elements(g.value->1) with ordinality it;
  end loop;
  -- equipamento demonstrativo: recebe o modelo de rolo liso e um checklist de entrada já validado, para continuar apontando
  update equipamentos set modelo_id = (select id from chk_modelos where nome = 'Rolo compactador liso') where codigo = 'EQ-DEMO';
  insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, tanque, origem_destino, status, feito_por, finalizado_em, validacao, enviado_em, respondido_em)
  select obra_id, id, 'entrada', '2026-11-02 08:00-03', 4512, '1/4', 'Pátio central (exemplo)', 'finalizado', 'Carga de demonstração', '2026-11-02 08:30-03', 'validado', '2026-11-02 08:30-03', '2026-11-03 09:00-03'
  from equipamentos where codigo = 'EQ-DEMO' and obra_id is not null;
end $$;
