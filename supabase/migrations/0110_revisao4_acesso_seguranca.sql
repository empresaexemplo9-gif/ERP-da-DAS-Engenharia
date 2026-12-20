-- Revisão 4: acesso, segurança e regras gerais.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. Lançamento de custo: origem, obra e vínculo com a medição não mudam depois de gravado (trocar "ajuste" por "terceiro" criava
--    conta a pagar sem aprovação); as linhas que a folha, o DGP e os eventos geram não são alteradas à mão, e a referência delas é reservada.
create function fn_lanc_imutavel() returns trigger language plpgsql security definer set search_path = public as $$
declare re constant text := '^(FOLHA \d{2}/\d{4}|DGP [0-9a-f]{8}|EVT [0-9a-f]{8})';
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'UPDATE' then
    if new.origem is distinct from old.origem or new.obra_id is distinct from old.obra_id or new.terc_medicao_id is distinct from old.terc_medicao_id then
      raise exception 'A origem, a obra e o vínculo com a medição de um lançamento de custo não mudam depois de gravado: cancele este lançamento e faça outro.'; end if;
    if old.origem = 'folha' and coalesce(old.ref, '') ~ re then
      raise exception 'Este custo foi gerado pela folha, pelo DGP ou por férias, 13º e rescisão: ele muda refazendo o documento de origem, ou por um lançamento de ajuste.'; end if;
  end if;
  if new.origem = 'folha' and coalesce(new.ref, '') ~ re then
    raise exception 'As referências “FOLHA mm/aaaa”, “DGP …” e “EVT …” são reservadas às linhas geradas pela folha. Use outra referência no lançamento manual.'; end if;
  return new;
end $$;
revoke all on function fn_lanc_imutavel() from public, anon, authenticated;
create trigger trg_imutavel before insert or update on lancamentos_custo for each row execute function fn_lanc_imutavel();

-- custo de terceiro só vira título em aberto depois de aprovado; o que já existia sem a marca (anterior à aprovação em dois níveis,
-- ou vindo de carga feita pelo administrador) fica como aprovado
update lancamentos_custo set aprovacao = 'aprovada' where origem = 'terceiro' and terc_medicao_id is null and aprovacao is null;
select pg_temp._troca('fn_terceiro_aprovacao()'::regprocedure, 'if auth.uid() is null then return new; end if;',
  'if auth.uid() is null then
    if tg_op = ''INSERT'' and new.origem = ''terceiro'' and new.terc_medicao_id is null and new.aprovacao is null then new.aprovacao := ''aprovada''; end if;
    return new;
  end if;');
select pg_temp._troca('fin_titulos(uuid)'::regprocedure,
  'case when l.aprovacao in (''aguardando_engenheiro'',''aguardando_diretor'') then ''pendente_aprovacao'' else ''aberto'' end',
  'case when l.aprovacao = ''aprovada'' then ''aberto'' else ''pendente_aprovacao'' end');

-- 2. Auditoria: o engenheiro vê a trilha das tabelas operacionais da obra; folha, eventos, DGP, ponto e cadastro de pessoal ficam só com o diretor
create function auditoria_tabelas_obra() returns text[] language sql immutable set search_path = public as $$
  select array['compras','producao','planejamentos','medicoes','lancamentos_custo','fechamentos','fechamento_ajuste_just','justificativas','producao_justificativas',
    'projecoes','contrato_itens','contrato_revisoes','equipamentos','equip_apontamentos','equip_medicoes','chk','ocorrencias','comb_cartao','diesel_pedidos','depositos',
    'est_mov','est_justificativas','fichas','frente_liberacoes','frete_rotas','terc_contratos','terc_medicoes','negociacoes_preco','anexos_doc','alojamentos','caixa_reposicoes']
$$;
revoke all on function auditoria_tabelas_obra() from public, anon;
grant execute on function auditoria_tabelas_obra() to authenticated;
drop policy sel on auditoria;
create policy sel on auditoria for select to authenticated
  using (eh('diretor') or (eh('engenheiro') and obra_id is not null and acesso_obra(obra_id) and tabela = any (auditoria_tabelas_obra())));

-- 3. Acesso ao pessoal da obra depende do perfil: antes bastava estar ligado à obra, e o ADM de equipamentos e o controller
--    liam ponto e horas extras por pessoa pelas consultas de pessoal
create or replace function acesso_pessoal(o uuid) returns boolean language sql stable security definer set search_path = public as $$
  select case meu_perfil()
    when 'diretor' then true when 'dp' then true
    when 'adm' then exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o)
    when 'engenheiro' then exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o)
    when 'controller' then regra_b('controller_ve_pessoal', false, o) and exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o)
    else false end
$$;

-- 8. Fechamentos: o retrato financeiro do mês (snapshot e taxas) fica com diretor, engenheiro, controller e financeiro;
--    os demais perfis da obra consultam só a situação dos meses
drop policy sel on fechamentos;
create policy sel on fechamentos for select to authenticated
  using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create function fechamentos_lista(p_obra uuid) returns table (competencia date, status text, fechado_por text, fechado_em timestamptz, reaberto_por text, reaberto_em timestamptz, motivo_reabertura text)
language sql stable security definer set search_path = public as $$
  select f.competencia, f.status, f.fechado_por, f.fechado_em, f.reaberto_por, f.reaberto_em, f.motivo_reabertura
  from fechamentos f where f.obra_id = p_obra and meu_perfil() <> 'pendente' and acesso_obra(p_obra) order by f.competencia desc
$$;
revoke all on function fechamentos_lista(uuid) from public, anon;
grant execute on function fechamentos_lista(uuid) to authenticated;

-- 9. Código de serviço, de centro de custo ou nome de grupo em uso: a tela consulta antes de deixar trocar a chave
create function cadastro_em_uso(p_tabela text, p_chave text) returns boolean language plpgsql stable security definer set search_path = public as $$
declare r record; achou boolean;
begin
  if meu_perfil() = 'pendente' then return true; end if;
  if p_tabela not in ('servicos','centros_custo','gcc') then return false; end if;   -- nas demais, o banco recusa a troca se houver vínculo
  for r in select c.conrelid::regclass t, a.attname col from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
           where c.contype = 'f' and c.confrelid = ('public.' || p_tabela)::regclass and c.confupdtype <> 'c' loop
    execute format('select exists (select 1 from %s where %I = $1)', r.t, r.col) into achou using p_chave;
    if achou then return true; end if;
  end loop;
  return false;
end $$;
revoke all on function cadastro_em_uso(text, text) from public, anon;
grant execute on function cadastro_em_uso(text, text) to authenticated;
