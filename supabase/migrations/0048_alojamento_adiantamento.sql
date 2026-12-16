-- EAR · Alojamentos (contratos de imóveis com custo mensal no centro de custo de aluguéis e conta a pagar ao locador)
-- e adiantamento salarial (pagamento avulso ao colaborador, descontado na folha do mês)

create table alojamentos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  descricao text not null check (length(trim(descricao)) > 0),
  endereco text, fornecedor_id uuid not null references fornecedores(id),
  valor_mensal numeric not null check (valor_mensal > 0),
  dia_vencimento int not null default 10 check (dia_vencimento between 1 and 28),
  capacidade int check (capacidade > 0),
  inicio date not null, fim date, check (fim is null or fim >= inicio),
  servico text not null default 'C.INDIRETO' references servicos(codigo),
  cc text not null default 'CC0016' references centros_custo(codigo),
  contrato_path text, obs text, criado_por text default meu_nome()
);
alter table alojamentos enable row level security;
revoke all on alojamentos from anon; grant select, insert, update, delete on alojamentos to authenticated;
create policy sel on alojamentos for select to authenticated using (eh('diretor','engenheiro','controller','adm','dp','financeiro') and (acesso_obra(obra_id) or acesso_pessoal(obra_id)));
create policy esc on alojamentos for all to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on alojamentos for each row execute function fn_audit();
alter table colaboradores add column alojamento_id uuid references alojamentos(id) on delete set null;

-- gera o aluguel do mês de cada imóvel vigente (proporcional quando o contrato começa ou termina no mês); não duplica
create function alojamento_gerar(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare v_ini date := date_trunc('month', p_comp)::date; v_fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date; a record; n int := 0; dias int; v numeric; v_ref text;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('controller','engenheiro','diretor') then raise exception 'Sem permissão para gerar o aluguel dos alojamentos.'; end if;
  if mes_fechado(p_obra, v_fim) then raise exception 'Mês fechado.'; end if;
  perform set_config('app.rpc', '1', true);
  for a in select * from alojamentos where obra_id = p_obra and inicio <= v_fim and (fim is null or fim >= v_ini) loop
    v_ref := 'ALOJ ' || to_char(v_ini, 'MM/YYYY') || ' ' || left(a.id::text, 8);
    if exists (select 1 from lancamentos_custo l where l.obra_id = p_obra and l.ref = v_ref and not l.cancelado) then continue; end if;
    dias := least(coalesce(a.fim, v_fim), v_fim) - greatest(a.inicio, v_ini) + 1;
    v := case when dias >= v_fim - v_ini + 1 then a.valor_mensal else round(a.valor_mensal * dias / 30.0, 2) end;
    insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref, fornecedor_id, vencimento, anexo_path)
    values (p_obra, v_fim, a.servico, a.cc, 'terceiro', 'Aluguel · ' || a.descricao || case when dias < v_fim - v_ini + 1 then ' (' || dias || ' dias)' else '' end,
            1, v, v, v_ref, a.fornecedor_id, (v_fim + 1) + (a.dia_vencimento - 1), a.contrato_path);
    n := n + 1;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

-- adiantamento salarial: nasce um título avulso a pagar ao colaborador e o desconto correspondente na folha da competência
alter table fin_avulsos drop constraint fin_avulsos_categoria_check;
alter table fin_avulsos add constraint fin_avulsos_categoria_check check (categoria in ('guia','reposicao_caixa','outro','adiantamento'));
create function adiantamento_lancar(p_colab uuid, p_comp date, p_valor numeric, p_data date default current_date) returns uuid
language plpgsql security definer set search_path = public as $$
declare c colaboradores; v_comp date := date_trunc('month', p_comp)::date; sal numeric; v_id uuid;
begin
  select * into c from colaboradores where id = p_colab;
  if not found or meu_perfil() not in ('dp','diretor') or not acesso_pessoal(c.obra_id) then raise exception 'Só o DP ou o diretor lança adiantamento salarial.'; end if;
  if c.situacao <> 'ativo' then raise exception 'Colaborador não está ativo.'; end if;
  if coalesce(p_valor, 0) <= 0 then raise exception 'Informe o valor do adiantamento.'; end if;
  select salario into sal from colaborador_privado where colaborador_id = p_colab;
  if p_valor > coalesce(sal, 0) * 0.4
     - coalesce((select sum(e.valor) from ponto_extras e where e.colaborador_id = p_colab and e.competencia = v_comp and e.tipo = 'desconto' and e.subtipo = 'Adiantamento'), 0) then
    raise exception 'Adiantamentos do mês passam de 40%% do salário do colaborador.'; end if;
  if exists (select 1 from ponto_periodos pp where pp.obra_id = c.obra_id and pp.competencia = v_comp and pp.status = 'folha_fechada') then raise exception 'A folha desta competência já está fechada.'; end if;
  perform set_config('app.rpc', '1', true);
  insert into fin_avulsos (obra_id, tipo, categoria, descricao, favorecido, documento, vencimento, valor)
  values (c.obra_id, 'pagar', 'adiantamento', 'Adiantamento salarial de ' || to_char(v_comp, 'MM/YYYY'), c.nome, coalesce(c.chapa, 'ADIANT'), p_data, p_valor) returning id into v_id;
  insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, subtipo, valor, memoria)
  values (c.obra_id, p_colab, v_comp, 'desconto', 'Adiantamento', p_valor, 'Adiantamento salarial pago em ' || to_char(p_data, 'DD/MM/YYYY') || ' · título ' || left(v_id::text, 8));
  perform set_config('app.rpc', '', true);
  return v_id;
end $$;
revoke execute on function alojamento_gerar(uuid, date), adiantamento_lancar(uuid, date, numeric, date) from public, anon;
grant execute on function alojamento_gerar(uuid, date), adiantamento_lancar(uuid, date, numeric, date) to authenticated;
