-- Superadministrador: a conta que responde pela plataforma.
-- Tem acesso total, como a presidência e a diretoria, e os demais usuários com acesso total não conseguem rebaixar,
-- bloquear nem editar essa conta. A primeira conta é marcada na implantação, direto no banco; daí em diante um
-- superadministrador marca ou desmarca outras contas em Usuários e acessos.

alter table perfis add column super boolean not null default false;
alter table perfis add constraint perfis_super_acesso_total check (not super or perfil = 'diretor');

create function sou_super() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select super from perfis where user_id = auth.uid()), false) $$;
revoke all on function sou_super() from public, anon;
grant execute on function sou_super() to authenticated;

-- 1. Definir acesso: a conta de superadministrador só é alterada por um superadministrador e continua com acesso total
create or replace function usuario_definir(p_user uuid, p_perfil perfil_t, p_nome text, p_obras uuid[], p_cargo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor gerencia usuários.'; end if;
  if p_user = auth.uid() and p_perfil <> 'diretor' then raise exception 'Você não pode remover o seu próprio perfil de diretor.'; end if;
  if (select super from perfis where user_id = p_user) then
    if not sou_super() then raise exception 'Esta é a conta de superadministrador. Só um superadministrador altera o acesso dela.'; end if;
    if p_perfil <> 'diretor' then raise exception 'O superadministrador tem sempre acesso total. Para mudar o setor desta conta, desmarque antes “Superadministrador”.'; end if;
  end if;
  -- a empresa nunca fica sem alguém com acesso total
  if p_perfil <> 'diretor' and (select perfil from perfis where user_id = p_user) = 'diretor'
     and not exists (select 1 from perfis where perfil = 'diretor' and user_id <> p_user) then
    raise exception 'Este é o único usuário com acesso total. Dê acesso total a outra pessoa antes de mudar este perfil.'; end if;
  update perfis set perfil = p_perfil, nome = coalesce(nullif(trim(p_nome), ''), nome),
         cargo = case when p_cargo is null then cargo else nullif(left(trim(p_cargo), 60), '') end where user_id = p_user;
  delete from usuario_obras where user_id = p_user and not (obra_id = any(coalesce(p_obras, '{}')));
  insert into usuario_obras select p_user, o from unnest(coalesce(p_obras, '{}')) o on conflict do nothing;
end $$;

-- 2. Vínculo com o cadastro de funcionário: o desligamento pode tirar o acesso, então segue a mesma proteção
create or replace function usuario_vincular(p_user uuid, p_colab uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor liga o usuário ao cadastro de funcionário.'; end if;
  if (select super from perfis where user_id = p_user) and not sou_super() then raise exception 'Esta é a conta de superadministrador. Só um superadministrador altera o acesso dela.'; end if;
  if p_colab is not null and exists (select 1 from perfis where colaborador_id = p_colab and user_id <> p_user) then raise exception 'Este funcionário já está ligado a outro usuário.'; end if;
  update perfis set colaborador_id = p_colab where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

-- 3. Marcar ou desmarcar superadministrador: só quem já é; a plataforma nunca fica sem nenhum
create function usuario_super(p_user uuid, p_sim boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not sou_super() then raise exception 'Só um superadministrador marca ou desmarca outro superadministrador.'; end if;
  if not exists (select 1 from perfis where user_id = p_user) then raise exception 'Usuário não encontrado.'; end if;
  if not coalesce(p_sim, false) and not exists (select 1 from perfis where super and user_id <> p_user) then
    raise exception 'Esta é a única conta de superadministrador. Marque outra conta antes de desmarcar esta.'; end if;
  update perfis set super = coalesce(p_sim, false), perfil = case when coalesce(p_sim, false) then 'diretor'::perfil_t else perfil end where user_id = p_user;
end $$;
revoke all on function usuario_super(uuid, boolean) from public, anon;
grant execute on function usuario_super(uuid, boolean) to authenticated;

notify pgrst, 'reload schema';
