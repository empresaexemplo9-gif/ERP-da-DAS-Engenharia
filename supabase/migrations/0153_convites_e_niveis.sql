-- Link de criação de conta (convite) e nível de acesso por colaborador.
-- Quem tem acesso total (presidência e diretoria) cria os acessos da empresa: envia um link de criação já com o setor,
-- as obras e o nível de cada pessoa, ou libera a conta que a pessoa criou sozinha. Para cada colaborador define
-- o que ele vê (setor, obras e telas) e se ele edita ou só consulta.

-- 1. Nível por colaborador
alter table perfis add column somente_consulta boolean not null default false;
alter table perfis add column telas_ocultas text[] not null default '{}';
alter table perfis add constraint perfis_super_sem_restricao check (not super or (not somente_consulta and telas_ocultas = '{}'));

create function eu_consulta() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select somente_consulta from perfis where user_id = auth.uid()), false) $$;
revoke all on function eu_consulta() from public, anon;
grant execute on function eu_consulta() to authenticated;

create function usuario_nivel(p_user uuid, p_consulta boolean, p_ocultas text[] default '{}') returns void
language plpgsql security definer set search_path = public as $$
declare v_oc text[];
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só quem tem acesso total define o nível de acesso.'; end if;
  if p_user = auth.uid() then raise exception 'Você não muda o próprio nível de acesso.'; end if;
  if (select super from perfis where user_id = p_user) then raise exception 'Esta é a conta de superadministrador. Nenhum outro usuário altera o acesso dela.'; end if;
  select coalesce(array_agg(distinct t), '{}') into v_oc from unnest(coalesce(p_ocultas, '{}')) t where t ~ '^[a-z_]{1,40}$';
  update perfis set somente_consulta = coalesce(p_consulta, false), telas_ocultas = v_oc where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;
revoke all on function usuario_nivel(uuid, boolean, text[]) from public, anon;
grant execute on function usuario_nivel(uuid, boolean, text[]) to authenticated;

-- quem só consulta não gerencia usuários, e "acesso total" para a regra do último diretor é quem também edita
create or replace function usuario_definir(p_user uuid, p_perfil perfil_t, p_nome text, p_obras uuid[], p_cargo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só o diretor gerencia usuários.'; end if;
  if p_user = auth.uid() and p_perfil <> 'diretor' then raise exception 'Você não pode remover o seu próprio perfil de diretor.'; end if;
  if (select super from perfis where user_id = p_user) and not sou_super() then
    raise exception 'Esta é a conta de superadministrador. Nenhum outro usuário altera o acesso dela.'; end if;
  -- a empresa nunca fica sem alguém com acesso total
  if p_perfil <> 'diretor' and (select perfil from perfis where user_id = p_user) = 'diretor'
     and not exists (select 1 from perfis where perfil = 'diretor' and not somente_consulta and user_id <> p_user) then
    raise exception 'Este é o único usuário com acesso total. Dê acesso total a outra pessoa antes de mudar este perfil.'; end if;
  update perfis set perfil = p_perfil, nome = coalesce(nullif(trim(p_nome), ''), nome),
         cargo = case when p_cargo is null then cargo else nullif(left(trim(p_cargo), 60), '') end where user_id = p_user;
  delete from usuario_obras where user_id = p_user and not (obra_id = any(coalesce(p_obras, '{}')));
  insert into usuario_obras select p_user, o from unnest(coalesce(p_obras, '{}')) o on conflict do nothing;
end $$;

create or replace function usuario_vincular(p_user uuid, p_colab uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só o diretor liga o usuário ao cadastro de funcionário.'; end if;
  if (select super from perfis where user_id = p_user) and not sou_super() then
    raise exception 'Esta é a conta de superadministrador. Nenhum outro usuário altera o acesso dela.'; end if;
  if p_colab is not null and exists (select 1 from perfis where colaborador_id = p_colab and user_id <> p_user) then raise exception 'Este funcionário já está ligado a outro usuário.'; end if;
  update perfis set colaborador_id = p_colab where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

-- 2. Somente consulta vale no banco: todo pedido de quem só consulta roda em transação só de leitura, e o banco recusa
--    qualquer gravação, venha de onde vier (tela, função ou chamada direta). Não depende do tipo do pedido: consultar
--    continua funcionando igual. Única exceção: marcar os próprios avisos como lidos. A barreira do apontador continua igual.
create or replace function fn_pre_requisicao() returns void language plpgsql volatile security definer set search_path = public as $$
declare v_p text; v_c text; v_ro boolean;
begin
  if auth.uid() is null then return; end if;
  select perfil::text, somente_consulta into v_p, v_ro from perfis where user_id = auth.uid();
  v_c := coalesce(current_setting('request.path', true), '');
  if v_ro and v_c <> '/rpc/notif_ler' then
    perform set_config('transaction_read_only', 'on', true);
  end if;
  if v_p is distinct from 'apontador' then return; end if;
  if v_c in ('/perfis', '/regras', '/notificacoes', '/fichas', '/ficha_linhas', '/leituras_ia', '/sinc_envios',
             '/rpc/meu_perfil', '/rpc/meu_nome', '/rpc/notif_ler', '/rpc/campo_contexto', '/rpc/campo_parametros', '/rpc/ficha_anexar', '/rpc/usina_tickets_dia',
             '/rpc/deposito_local', '/rpc/cubagem_em', '/rpc/excluir_com_motivo', '/rpc/leitura_ia_iniciar', '/rpc/leitura_ia_concluir', '/rpc/leitura_ia_aplicar', '/rpc/leitura_ia_descartar',
             '/rpc/sinc_registrar') then return; end if;
  raise exception 'O perfil apontador não tem acesso a esta informação.' using errcode = '42501';
end $$;

-- arquivos (fotos e anexos): quem só consulta não envia, não troca e não apaga
create policy consulta_nao_envia on storage.objects as restrictive for insert to authenticated with check (not public.eu_consulta());
create policy consulta_nao_troca on storage.objects as restrictive for update to authenticated using (not public.eu_consulta());
create policy consulta_nao_apaga on storage.objects as restrictive for delete to authenticated using (not public.eu_consulta());

-- 3. Convites: o link de criação de conta
create table convites (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  nome text,
  cargo text,
  perfil perfil_t not null check (perfil <> 'pendente'),
  obras uuid[] not null default '{}',
  somente_consulta boolean not null default false,
  telas_ocultas text[] not null default '{}',
  token_hash text not null unique,          -- só o resumo do código fica guardado; o link aparece uma vez, para quem criou
  criado_por uuid,
  criado_por_nome text,
  criado_em timestamptz not null default now(),
  expira_em timestamptz not null,
  usado_em timestamptz,
  usado_por uuid,
  cancelado_em timestamptz
);
create index on convites (lower(email));
alter table convites enable row level security;
revoke all on convites from anon, authenticated;
grant select (id, email, nome, cargo, perfil, obras, somente_consulta, telas_ocultas, criado_por, criado_por_nome, criado_em, expira_em, usado_em, usado_por, cancelado_em) on convites to authenticated;
create policy sel on convites for select to authenticated using (eh('diretor'));
create trigger trg_audit after insert or update or delete on convites for each row execute function fn_audit();

create function convite_criar(p_email text, p_perfil perfil_t, p_obras uuid[] default '{}', p_nome text default null, p_cargo text default null,
                              p_consulta boolean default false, p_ocultas text[] default '{}', p_dias int default 7) returns text
language plpgsql security definer set search_path = public as $$
declare v_email text := lower(trim(coalesce(p_email, ''))); v_tok text; v_oc text[];
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só quem tem acesso total cria convites.'; end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'Informe um e-mail válido para o convite.'; end if;
  if p_perfil is null or p_perfil = 'pendente' then raise exception 'Escolha o setor que a pessoa vai ter ao criar a conta.'; end if;
  if exists (select 1 from perfis where lower(email) = v_email) then
    raise exception 'Já existe uma conta com este e-mail. Defina o acesso dela na lista de usuários.'; end if;
  if coalesce(p_dias, 7) not between 1 and 30 then raise exception 'A validade do convite vai de 1 a 30 dias.'; end if;
  select coalesce(array_agg(distinct t), '{}') into v_oc from unnest(coalesce(p_ocultas, '{}')) t where t ~ '^[a-z_]{1,40}$';
  -- um convite aberto por e-mail: o anterior deixa de valer
  update convites set cancelado_em = now() where lower(email) = v_email and usado_em is null and cancelado_em is null;
  v_tok := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into convites (email, nome, cargo, perfil, obras, somente_consulta, telas_ocultas, token_hash, criado_por, criado_por_nome, expira_em)
  values (v_email, nullif(trim(p_nome), ''), nullif(left(trim(p_cargo), 60), ''), p_perfil,
          coalesce((select array_agg(o) from unnest(coalesce(p_obras, '{}')) o where exists (select 1 from obras ob where ob.id = o)), '{}'),
          coalesce(p_consulta, false), v_oc, encode(sha256(convert_to(v_tok, 'UTF8')), 'hex'), auth.uid(), meu_nome(), now() + make_interval(days => coalesce(p_dias, 7)));
  return v_tok;
end $$;
revoke all on function convite_criar(text, perfil_t, uuid[], text, text, boolean, text[], int) from public, anon;
grant execute on function convite_criar(text, perfil_t, uuid[], text, text, boolean, text[], int) to authenticated;

create function convite_cancelar(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só quem tem acesso total cancela convites.'; end if;
  update convites set cancelado_em = now() where id = p_id and usado_em is null and cancelado_em is null;
  if not found then raise exception 'Este convite já foi usado ou cancelado.'; end if;
end $$;
revoke all on function convite_cancelar(uuid) from public, anon;
grant execute on function convite_cancelar(uuid) to authenticated;

-- a tela de entrada consulta o convite antes de a pessoa ter conta (por isso é aberta a visitante); só responde a quem tem o código
create function convite_ver(p_token text) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_build_object('valido', true, 'email', c.email, 'nome', c.nome, 'perfil', c.perfil, 'expira_em', c.expira_em)
                   from convites c where c.token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex')
                     and c.usado_em is null and c.cancelado_em is null and c.expira_em > now()),
                  jsonb_build_object('valido', false)) $$;
revoke all on function convite_ver(text) from public;
grant execute on function convite_ver(text) to anon, authenticated;

-- conta criada pelo link já nasce com o setor, as obras e o nível do convite; sem convite válido, segue como antes
create or replace function fn_novo_usuario() returns trigger language plpgsql security definer set search_path = public as $$
declare v_perfil perfil_t; v_c convites; v_tok text := nullif(trim(new.raw_user_meta_data->>'convite'), '');
begin
  perform pg_advisory_xact_lock(4711);
  if v_tok is not null then
    select * into v_c from convites where token_hash = encode(sha256(convert_to(v_tok, 'UTF8')), 'hex')
      and usado_em is null and cancelado_em is null and expira_em > now() and lower(email) = lower(new.email) for update;
  end if;
  if v_c.id is not null then
    insert into perfis (user_id, email, nome, perfil, cargo, somente_consulta, telas_ocultas)
    values (new.id, new.email, coalesce(nullif(trim(new.raw_user_meta_data->>'nome'), ''), v_c.nome, ''), v_c.perfil, v_c.cargo, v_c.somente_consulta, v_c.telas_ocultas);
    insert into usuario_obras select new.id, o from unnest(v_c.obras) o where exists (select 1 from obras ob where ob.id = o) on conflict do nothing;
    update convites set usado_em = now(), usado_por = new.id where id = v_c.id;
    begin
      perform notificar('diretor', null, null, 'Convite aceito',
        coalesce(nullif(trim(new.raw_user_meta_data->>'nome'), ''), v_c.nome, new.email) || ' criou a conta pelo link de convite.', 'usuarios');
    exception when others then null;
    end;
    return new;
  end if;
  v_perfil := case when exists (select 1 from perfis where perfil = 'diretor') then 'pendente'::perfil_t else 'diretor'::perfil_t end;
  insert into perfis (user_id, email, nome, perfil) values (new.id, new.email, coalesce(new.raw_user_meta_data->>'nome',''), v_perfil);
  if v_perfil = 'pendente' then
    begin
      perform notificar('diretor', null, null, 'Nova conta aguardando liberação',
        coalesce(nullif(trim(new.raw_user_meta_data->>'nome'), ''), new.email) || ' criou a conta. Defina o setor e as obras em Usuários e acessos.', 'usuarios');
    exception when others then null;   -- o aviso nunca impede a criação da conta
    end;
  end if;
  return new;
end $$;

notify pgrst, 'reload schema';
