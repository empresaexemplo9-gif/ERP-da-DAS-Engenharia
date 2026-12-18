-- Regras configuráveis, terceira parte: vínculo do usuário com o funcionário e leitura da configuração do ponto pelo controller.

create function usuario_vincular(p_user uuid, p_colab uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor liga o usuário ao cadastro de funcionário.'; end if;
  if p_colab is not null and exists (select 1 from perfis where colaborador_id = p_colab and user_id <> p_user) then raise exception 'Este funcionário já está ligado a outro usuário.'; end if;
  update perfis set colaborador_id = p_colab where user_id = p_user;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;
revoke execute on function usuario_vincular(uuid, uuid) from public, anon;
grant execute on function usuario_vincular(uuid, uuid) to authenticated;
create policy sel_controller on ponto_config for select to authenticated using (eh('controller') and acesso_obra(obra_id) and regra_b('controller_ve_pessoal', false, obra_id));
