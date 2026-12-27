-- O superadministrador é uma conta só: a de quem implanta e responde pela plataforma.
-- Ninguém recebe esse nível pela tela nem por outro usuário; ele é marcado na implantação, direto no banco.

drop function usuario_super(uuid, boolean);
create unique index perfis_super_unico on perfis ((true)) where super;

create or replace function usuario_definir(p_user uuid, p_perfil perfil_t, p_nome text, p_obras uuid[], p_cargo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor gerencia usuários.'; end if;
  if p_user = auth.uid() and p_perfil <> 'diretor' then raise exception 'Você não pode remover o seu próprio perfil de diretor.'; end if;
  if (select super from perfis where user_id = p_user) and not sou_super() then
    raise exception 'Esta é a conta de superadministrador. Nenhum outro usuário altera o acesso dela.'; end if;
  -- a empresa nunca fica sem alguém com acesso total
  if p_perfil <> 'diretor' and (select perfil from perfis where user_id = p_user) = 'diretor'
     and not exists (select 1 from perfis where perfil = 'diretor' and user_id <> p_user) then
    raise exception 'Este é o único usuário com acesso total. Dê acesso total a outra pessoa antes de mudar este perfil.'; end if;
  update perfis set perfil = p_perfil, nome = coalesce(nullif(trim(p_nome), ''), nome),
         cargo = case when p_cargo is null then cargo else nullif(left(trim(p_cargo), 60), '') end where user_id = p_user;
  delete from usuario_obras where user_id = p_user and not (obra_id = any(coalesce(p_obras, '{}')));
  insert into usuario_obras select p_user, o from unnest(coalesce(p_obras, '{}')) o on conflict do nothing;
end $$;

create or replace function usuario_vincular(p_user uuid, p_colab uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor liga o usuário ao cadastro de funcionário.'; end if;
  if (select super from perfis where user_id = p_user) and not sou_super() then
    raise exception 'Esta é a conta de superadministrador. Nenhum outro usuário altera o acesso dela.'; end if;
  if p_colab is not null and exists (select 1 from perfis where colaborador_id = p_colab and user_id <> p_user) then raise exception 'Este funcionário já está ligado a outro usuário.'; end if;
  update perfis set colaborador_id = p_colab where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

notify pgrst, 'reload schema';
