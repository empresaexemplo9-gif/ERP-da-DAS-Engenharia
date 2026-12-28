-- Mais de um superadministrador.
-- A plataforma passa a aceitar mais de uma conta nesse nível (quem implanta e responde por ela). Continua sem caminho
-- pela tela: o nível é marcado na implantação, direto no banco. Para quem ainda não criou a conta, a implantação
-- reserva o e-mail: fica guardado só o resumo (sha256) do endereço, e o nível entra quando a conta confirma esse e-mail
-- pelo link que o serviço de contas envia. Conta que nasce confirmada, ou confirmada sem esse envio, não recebe a reserva.

drop index perfis_super_unico;

-- 1. Reserva do nível para um e-mail que ainda não tem conta
create table super_reservas (
  id uuid primary key default gen_random_uuid(),
  email_hash text not null unique check (email_hash ~ '^[0-9a-f]{64}$'),   -- sha256 do e-mail em minúsculas; o endereço não é guardado
  criado_em timestamptz not null default now(),
  expira_em timestamptz not null default (now() + interval '30 days'),
  usado_em timestamptz,
  usado_por uuid references auth.users(id) on delete set null
);
alter table super_reservas enable row level security;   -- sem política: ninguém lê nem grava pela API
revoke all on super_reservas from public, anon, authenticated;
create trigger trg_audit after insert or update or delete on super_reservas for each row execute function fn_audit();

-- Aplica a reserva à conta que acabou de confirmar o e-mail: acesso total, sem restrição de nível nem de telas
create function super_aplicar_reserva(p_user uuid, p_email text) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_h text := encode(sha256(convert_to(lower(trim(coalesce(p_email, ''))), 'UTF8')), 'hex'); v_nome text;
begin
  perform 1 from super_reservas where email_hash = v_h and usado_em is null and expira_em > now() for update;
  if not found then return false; end if;
  update perfis set perfil = 'diretor', super = true, somente_consulta = false, telas_ocultas = '{}'
   where user_id = p_user returning coalesce(nullif(trim(nome), ''), email) into v_nome;
  if not found then return false; end if;
  update super_reservas set usado_em = now(), usado_por = p_user where email_hash = v_h;
  begin
    perform notificar('diretor', null, null, 'Nova conta de superadministrador',
      v_nome || ' confirmou o e-mail reservado e entrou como superadministrador.', 'usuarios');
  exception when others then null;   -- o aviso nunca impede a entrada
  end;
  return true;
end $$;
revoke all on function super_aplicar_reserva(uuid, text) from public, anon, authenticated;

-- Só vale no momento em que o e-mail é confirmado, e só se o serviço de contas enviou a confirmação: é o clique no link
-- recebido que prova quem é o dono do endereço. Se a confirmação de e-mail for desligada, a reserva deixa de valer.
create function fn_super_reserva() returns trigger language plpgsql security definer set search_path = public as $$
begin
  begin
    perform super_aplicar_reserva(new.id, new.email);
  exception when others then
    raise warning 'Reserva de superadministrador não aplicada: %', sqlerrm;   -- nunca impede criar nem confirmar a conta
  end;
  return new;
end $$;
revoke all on function fn_super_reserva() from public, anon, authenticated;
create trigger trg_super_reserva_confirma after update on auth.users
  for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null and new.confirmation_sent_at is not null)
  execute function fn_super_reserva();

-- Quantas reservas ainda aguardam a criação da conta: só um superadministrador vê
create function super_reservas_abertas() returns jsonb language sql stable security definer set search_path = public as $$
  select case when sou_super() then jsonb_build_object('abertas', count(*), 'expira_em', min(expira_em)) end
    from super_reservas where usado_em is null and expira_em > now() $$;
revoke all on function super_reservas_abertas() from public, anon;
grant execute on function super_reservas_abertas() to authenticated;

-- 2. As mensagens deixam de falar em conta única; entre superadministradores, um edita os dados do outro,
--    mas ninguém tira o acesso total nem restringe uma conta desse nível
create or replace function usuario_definir(p_user uuid, p_perfil perfil_t, p_nome text, p_obras uuid[], p_cargo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só o diretor gerencia usuários.'; end if;
  if p_user = auth.uid() and p_perfil <> 'diretor' then raise exception 'Você não pode remover o seu próprio perfil de diretor.'; end if;
  if (select super from perfis where user_id = p_user) then
    if not sou_super() then raise exception 'Esta é uma conta de superadministrador. Só outro superadministrador altera os dados dela.'; end if;
    if p_perfil <> 'diretor' then raise exception 'Uma conta de superadministrador tem sempre acesso total.'; end if;
  end if;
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
    raise exception 'Esta é uma conta de superadministrador. Só outro superadministrador altera os dados dela.'; end if;
  if p_colab is not null and exists (select 1 from perfis where colaborador_id = p_colab and user_id <> p_user) then raise exception 'Este funcionário já está ligado a outro usuário.'; end if;
  update perfis set colaborador_id = p_colab where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

create or replace function usuario_nivel(p_user uuid, p_consulta boolean, p_ocultas text[] default '{}') returns void
language plpgsql security definer set search_path = public as $$
declare v_oc text[];
begin
  if meu_perfil() <> 'diretor' or eu_consulta() then raise exception 'Só quem tem acesso total define o nível de acesso.'; end if;
  if p_user = auth.uid() then raise exception 'Você não muda o próprio nível de acesso.'; end if;
  if (select super from perfis where user_id = p_user) then raise exception 'Uma conta de superadministrador não pode ser restringida.'; end if;
  select coalesce(array_agg(distinct t), '{}') into v_oc from unnest(coalesce(p_ocultas, '{}')) t where t ~ '^[a-z_]{1,40}$';
  update perfis set somente_consulta = coalesce(p_consulta, false), telas_ocultas = v_oc where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

notify pgrst, 'reload schema';
