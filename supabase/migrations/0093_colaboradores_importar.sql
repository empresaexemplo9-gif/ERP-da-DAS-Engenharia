-- Carga inicial de colaboradores por planilha: entram já ativos (quem já trabalha na obra), só pelo DP ou pelo diretor.
create function colaboradores_importar(p_obra uuid, p_linhas jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare x record; n int := 0; lin int := 1; v_func uuid; v_eq uuid; v_id uuid; v_cpf text; v_tipo text;
begin
  if meu_perfil() not in ('dp','diretor') or not acesso_pessoal(p_obra) then raise exception 'Só o DP ou o diretor importam colaboradores.'; end if;
  if jsonb_array_length(coalesce(p_linhas, '[]')) = 0 then raise exception 'A planilha não tem linhas.'; end if;
  perform set_config('app.rpc', '1', true);
  for x in select * from jsonb_to_recordset(p_linhas) a(chapa text, nome text, funcao text, tipo text, servico text, equipe text, admissao date, salario numeric, cpf text) loop
    lin := lin + 1;
    if coalesce(trim(x.nome), '') = '' then raise exception 'Linha %: falta o nome.', lin; end if;
    if coalesce(trim(x.chapa), '') = '' then raise exception 'Linha %: falta a chapa (matrícula).', lin; end if;
    if x.admissao is null then raise exception 'Linha %: falta a data de admissão.', lin; end if;
    if coalesce(x.salario, 0) <= 0 then raise exception 'Linha %: falta o salário.', lin; end if;
    v_cpf := regexp_replace(coalesce(x.cpf, ''), '\D', '', 'g');
    if length(v_cpf) <> 11 then raise exception 'Linha %: o CPF precisa ter 11 dígitos.', lin; end if;
    if not exists (select 1 from servicos s where s.codigo = trim(x.servico)) then raise exception 'Linha %: serviço "%" não existe no cadastro.', lin, x.servico; end if;
    if exists (select 1 from colaboradores c where c.obra_id = p_obra and c.chapa = trim(x.chapa)) then raise exception 'Linha %: a chapa % já existe nesta obra.', lin, x.chapa; end if;
    v_func := null; v_eq := null;
    if coalesce(trim(x.funcao), '') <> '' then
      select f.id, f.tipo into v_func, v_tipo from funcoes f where lower(f.nome) = lower(trim(x.funcao)) limit 1;
      if v_func is null then raise exception 'Linha %: função "%" não existe no cadastro.', lin, x.funcao; end if;
    end if;
    if coalesce(trim(x.equipe), '') <> '' then
      select e.id into v_eq from equipes e where e.obra_id = p_obra and lower(e.nome) = lower(trim(x.equipe)) limit 1;
      if v_eq is null then raise exception 'Linha %: equipe "%" não existe nesta obra.', lin, x.equipe; end if;
    end if;
    insert into colaboradores (obra_id, equipe_id, chapa, nome, funcao_id, tipo, servico, admissao, inicio_previsto, situacao)
    values (p_obra, v_eq, trim(x.chapa), trim(x.nome), v_func, coalesce(case when lower(trim(x.tipo)) in ('direto','indireto') then lower(trim(x.tipo)) end, v_tipo, 'direto'), trim(x.servico), x.admissao, x.admissao, 'ativo')
    returning id into v_id;
    insert into colaborador_privado (colaborador_id, cpf, salario) values (v_id, v_cpf, x.salario)
    on conflict (colaborador_id) do update set cpf = excluded.cpf, salario = excluded.salario;
    n := n + 1;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;
revoke execute on function colaboradores_importar(uuid, jsonb) from public, anon;
grant execute on function colaboradores_importar(uuid, jsonb) to authenticated;
