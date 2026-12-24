-- Início do uso real: a plataforma passa a ser alimentada pelos usuários da empresa, cada um no seu setor, e pela
-- presidência/diretoria, com acesso total. Esta migração só acrescenta o que faltava para isso; os dados de
-- demonstração saem com supabase/implantacao/limpar_demonstracao.sql.

-- 1. Cargo da pessoa (texto livre: "Presidente (CEO)", "Gerente de contratos"...). O que libera telas continua sendo o perfil.
alter table perfis add column cargo text;

drop function usuario_definir(uuid, perfil_t, text, uuid[]);
create function usuario_definir(p_user uuid, p_perfil perfil_t, p_nome text, p_obras uuid[], p_cargo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor gerencia usuários.'; end if;
  if p_user = auth.uid() and p_perfil <> 'diretor' then raise exception 'Você não pode remover o seu próprio perfil de diretor.'; end if;
  -- a empresa nunca fica sem alguém com acesso total
  if p_perfil <> 'diretor' and (select perfil from perfis where user_id = p_user) = 'diretor'
     and not exists (select 1 from perfis where perfil = 'diretor' and user_id <> p_user) then
    raise exception 'Este é o único usuário com acesso total. Dê acesso total a outra pessoa antes de mudar este perfil.'; end if;
  update perfis set perfil = p_perfil, nome = coalesce(nullif(trim(p_nome), ''), nome),
         cargo = case when p_cargo is null then cargo else nullif(left(trim(p_cargo), 60), '') end where user_id = p_user;
  delete from usuario_obras where user_id = p_user and not (obra_id = any(coalesce(p_obras, '{}')));
  insert into usuario_obras select p_user, o from unnest(coalesce(p_obras, '{}')) o on conflict do nothing;
end $$;
revoke all on function usuario_definir(uuid, perfil_t, text, uuid[], text) from public, anon;
grant execute on function usuario_definir(uuid, perfil_t, text, uuid[], text) to authenticated;

-- 2. Conta nova avisa quem tem acesso total: sem isso a pessoa fica pendente até alguém lembrar de olhar a lista
create or replace function fn_novo_usuario() returns trigger language plpgsql security definer set search_path = public as $$
declare v_perfil perfil_t;
begin
  perform pg_advisory_xact_lock(4711);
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

-- 3. Situação da implantação: o que já foi alimentado, para a tela "Primeiros passos"
create function implantacao_situacao() returns jsonb language sql stable security definer set search_path = public as $$
  select case when meu_perfil() = 'diretor' then jsonb_build_object(
    'empresa', (select coalesce(trim(razao), '') <> '' and coalesce(trim(cnpj), '') <> '' from empresa limit 1),
    'obras', (select count(*) from obras),
    'usuarios', (select count(*) from perfis where perfil <> 'pendente'),
    'pendentes', (select count(*) from perfis where perfil = 'pendente'),
    'por_perfil', (select coalesce(jsonb_object_agg(perfil, n), '{}'::jsonb) from (select perfil::text, count(*) n from perfis group by 1) x),
    'sem_obra', (select count(*) from perfis p where p.perfil not in ('pendente', 'diretor', 'financeiro') and not exists (select 1 from usuario_obras u where u.user_id = p.user_id)),
    'fornecedores', (select count(*) from fornecedores),
    'insumos', (select count(*) from insumos),
    'equipamentos', (select count(*) from equipamentos),
    'funcoes', (select count(*) from funcoes),
    'colaboradores', (select count(*) from colaboradores),
    'depositos', (select count(*) from depositos),
    'contratos', (select count(distinct obra_id) from contrato_itens),
    'planejamentos', (select count(distinct obra_id) from planejamentos),
    'bancos', (select count(*) from fin_contas),
    'lancamentos', (select (select count(*) from producao) + (select count(*) from equip_apontamentos) + (select count(*) from compras) + (select count(*) from fichas) + (select count(*) from requisicoes))
  ) end $$;
revoke all on function implantacao_situacao() from public, anon;
grant execute on function implantacao_situacao() to authenticated;
