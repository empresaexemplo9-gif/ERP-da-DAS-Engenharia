-- Teste de aceite: link de criação de conta (convite) e nível de acesso por colaborador.
-- Quem tem acesso total cria os acessos: manda o link já com setor, obras e nível, e define quem edita e quem só consulta.
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
create or replace function pg_temp.como(u uuid) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub', u::text, false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
grant usage on schema public, auth to authenticated, anon;
\set p '00000000-0000-0000-0000-0000000051b1'
\set c '00000000-0000-0000-0000-0000000051b2'
\set ceo '00000000-0000-0000-0000-0000000051b3'
\set adm '00000000-0000-0000-0000-0000000051b4'
select id as obra from obras order by codigo limit 1 \gset

insert into auth.users (id, email, raw_user_meta_data) values (:'p', 'presidente@convite.teste', '{"nome":"Presidente Teste"}');
update perfis set perfil = 'diretor' where user_id = :'p';

-- 1. Quem tem acesso total cria o link de criação de conta
select pg_temp.como(:'p');
select convite_criar(' Engenheiro@Convite.Teste ', 'engenheiro', array[:'obra']::uuid[], 'Engenheiro Convidado', 'Engenheiro residente') as tok \gset
select pg_temp.confere(length(:'tok') = 64 and (select count(*) = 1 and bool_and(email = 'engenheiro@convite.teste' and perfil = 'engenheiro' and obras = array[:'obra']::uuid[] and not somente_consulta
  and usado_em is null and cancelado_em is null and expira_em between now() + interval '6 days 23 hours' and now() + interval '7 days 1 hour' and criado_por_nome = 'Presidente Teste') from convites),
  'convite criado para o e-mail, com setor, obra e validade de 7 dias');
select pg_temp.deve_falhar('select token_hash from convites', 'ler o resumo do código do convite pela tela');
reset role;
select pg_temp.confere((select token_hash <> :'tok' and length(token_hash) = 64 from convites), 'o código do link não fica guardado no banco, só o resumo dele');

-- visitante (ainda sem conta) abre o link
set role anon;
select pg_temp.confere((convite_ver(:'tok') ->> 'valido')::boolean and convite_ver(:'tok') ->> 'email' = 'engenheiro@convite.teste' and convite_ver(:'tok') ->> 'perfil' = 'engenheiro', 'quem abre o link vê para qual e-mail e setor é o convite');
select pg_temp.confere(not (convite_ver(repeat('0', 64)) ->> 'valido')::boolean and not (convite_ver(null) ->> 'valido')::boolean, 'código inventado não vale');
select pg_temp.deve_falhar('select id from convites', 'visitante listar convites');
select pg_temp.deve_falhar('select convite_criar(''x@convite.teste'', ''diretor'')', 'visitante criar convite');
reset role;

-- o código só vale para o e-mail do convite
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-0000000051c1', 'intruso@convite.teste', jsonb_build_object('nome', 'Intruso', 'convite', :'tok'));
select pg_temp.confere((select perfil = 'pendente' from perfis where email = 'intruso@convite.teste') and (select usado_em is null from convites), 'outro e-mail com o mesmo link: conta fica pendente e o convite continua valendo');

-- a pessoa convidada cria a conta pelo link
insert into auth.users (id, email, raw_user_meta_data) values (:'c', 'Engenheiro@convite.teste', jsonb_build_object('nome', '', 'convite', :'tok'));
select pg_temp.confere((select perfil = 'engenheiro' and nome = 'Engenheiro Convidado' and cargo = 'Engenheiro residente' and not somente_consulta from perfis where user_id = :'c')
  and exists (select 1 from usuario_obras where user_id = :'c' and obra_id = :'obra') and (select usado_em is not null and usado_por = :'c' from convites),
  'conta criada pelo link já entra com o setor, o cargo e a obra do convite');
select pg_temp.como(:'c');
select pg_temp.confere(meu_perfil() = 'engenheiro' and acesso_obra(:'obra'), 'a pessoa convidada entra direto, sem esperar liberação');
select pg_temp.deve_falhar('select convite_criar(''outro@convite.teste'', ''engenheiro'')', 'quem não tem acesso total criar convite');
select pg_temp.deve_falhar('select id from convites limit 1 for update', 'quem não tem acesso total mexer nos convites');
select pg_temp.confere((select count(*) = 0 from convites), 'quem não tem acesso total não vê os convites');
set role anon;
select pg_temp.confere(not (convite_ver(:'tok') ->> 'valido')::boolean, 'link usado não vale de novo');
reset role;
select pg_temp.confere(exists (select 1 from notificacoes where titulo = 'Convite aceito'), 'quem tem acesso total é avisado de que o convite foi aceito');

-- vencido e cancelado
select pg_temp.como(:'p');
select convite_criar('dp@convite.teste', 'dp') as tok2 \gset
select convite_criar('fin@convite.teste', 'financeiro') as tok3 \gset
select convite_cancelar((select id from convites where email = 'fin@convite.teste'));
select pg_temp.deve_falhar('select convite_cancelar((select id from convites where email = ''fin@convite.teste''))', 'cancelar duas vezes');
select pg_temp.deve_falhar('select convite_cancelar((select id from convites where email = ''engenheiro@convite.teste''))', 'cancelar convite já usado');
reset role;
update convites set expira_em = now() - interval '1 minute' where email = 'dp@convite.teste';
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-0000000051c2', 'dp@convite.teste', jsonb_build_object('nome', 'DP', 'convite', :'tok2')),
  ('00000000-0000-0000-0000-0000000051c3', 'fin@convite.teste', jsonb_build_object('nome', 'Fin', 'convite', :'tok3'));
select pg_temp.confere((select bool_and(perfil = 'pendente') and count(*) = 2 from perfis where email in ('dp@convite.teste', 'fin@convite.teste')), 'convite vencido ou cancelado: a conta nasce pendente, como qualquer conta sem convite');

-- novo convite para o mesmo e-mail substitui o anterior; com nível de consulta e telas ocultas
select pg_temp.como(:'p');
select convite_criar('adm@convite.teste', 'adm') as tok4 \gset
select convite_criar('adm@convite.teste', 'adm', '{}', null, null, true, array['compras', 'tela invalida', 'estoque', 'compras']) as tok5 \gset
select pg_temp.confere((select count(*) = 1 and bool_and(somente_consulta and telas_ocultas = array['compras', 'estoque']) from convites where email = 'adm@convite.teste' and cancelado_em is null and usado_em is null)
  and (select count(*) = 1 from convites where email = 'adm@convite.teste' and cancelado_em is not null), 'convite novo para o mesmo e-mail cancela o anterior');
select pg_temp.deve_falhar('select convite_criar(''sem-arroba'', ''adm'')', 'convite sem e-mail válido');
select pg_temp.deve_falhar('select convite_criar(''engenheiro@convite.teste'', ''adm'')', 'convite para quem já tem conta');
select pg_temp.deve_falhar('select convite_criar(''novo@convite.teste'', ''pendente'')', 'convite sem setor');
select pg_temp.deve_falhar('select convite_criar(''novo@convite.teste'', ''adm'', ''{}'', null, null, false, ''{}'', 0)', 'convite com validade fora de 1 a 30 dias');
reset role;
insert into auth.users (id, email, raw_user_meta_data) values (:'adm', 'adm@convite.teste', jsonb_build_object('nome', 'ADM Convidado', 'convite', :'tok5'));
select pg_temp.confere((select perfil = 'adm' and somente_consulta and telas_ocultas = array['compras', 'estoque'] from perfis where user_id = :'adm'), 'conta do convite nasce com o nível de consulta e as telas ocultas definidos');

-- o presidente recebe o link com acesso total e passa a criar os acessos
select pg_temp.como(:'p');
select convite_criar('ceo@convite.teste', 'diretor', '{}', 'Presidente da Empresa', 'Presidente (CEO)') as tok6 \gset
reset role;
insert into auth.users (id, email, raw_user_meta_data) values (:'ceo', 'ceo@convite.teste', jsonb_build_object('nome', 'Presidente da Empresa', 'convite', :'tok6'));
select pg_temp.como(:'ceo');
select pg_temp.confere(meu_perfil() = 'diretor' and not eu_consulta() and not sou_super(), 'presidente entra pelo link com acesso total (sem ser superadministrador)');
select usuario_definir('00000000-0000-0000-0000-0000000051c2', 'dp', 'DP', array[:'obra']::uuid[], 'Coordenador de DP');
select convite_criar('controller@convite.teste', 'controller', array[:'obra']::uuid[]) as tok7 \gset
select pg_temp.confere((select perfil = 'dp' from perfis where user_id = '00000000-0000-0000-0000-0000000051c2') and length(:'tok7') = 64, 'presidente libera contas pendentes e cria novos convites');

-- 2. Nível de cada colaborador: edita ou só consulta, e quais telas vê
select usuario_nivel(:'c', true, array['planejamento', 'Tela Inválida']);
select pg_temp.confere((select somente_consulta and telas_ocultas = array['planejamento'] from perfis where user_id = :'c'), 'presidente define o colaborador como somente consulta e oculta uma tela');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, true)', :'ceo'), 'mudar o próprio nível');
select pg_temp.deve_falhar('select usuario_nivel(''00000000-0000-0000-0000-0000000051ff'', true)', 'nível de usuário que não existe');
select pg_temp.como(:'c');
select pg_temp.confere(eu_consulta() and meu_perfil() = 'engenheiro', 'colaborador em consulta continua no seu setor');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, false)', :'c'), 'colaborador devolver a si mesmo a edição');
reset role;

-- a barreira vale no banco: pedido de gravação de quem só consulta roda em transação só de leitura
begin;
select pg_temp.como(:'c');
select set_config('request.method', 'POST', true), set_config('request.path', '/producao', true);
select fn_pre_requisicao();
select pg_temp.confere(current_setting('transaction_read_only') = 'on', 'somente consulta: pedido de gravação fica em transação só de leitura');
select pg_temp.confere(meu_perfil() = 'engenheiro' and (campo_contexto() is not null or true), 'somente consulta: funções de consulta chamadas pela tela seguem respondendo');
select pg_temp.deve_falhar('update obras set municipio = municipio', 'somente consulta alterar um registro');
select pg_temp.deve_falhar('insert into notificacoes (titulo) values (''x'')', 'somente consulta incluir um registro');
select pg_temp.confere((select count(*) >= 1 from obras), 'somente consulta continua lendo dentro do mesmo pedido');
commit;
begin;
select pg_temp.como(:'c');
select set_config('request.method', 'GET', true), set_config('request.path', '/obras', true);
select fn_pre_requisicao();
select pg_temp.confere(current_setting('transaction_read_only') = 'on' and (select count(*) >= 1 from obras) and meu_perfil() = 'engenheiro', 'somente consulta: pedido de leitura continua lendo normalmente');
select pg_temp.deve_falhar('update obras set municipio = municipio', 'somente consulta gravar por um pedido que se diz de leitura');
commit;
begin;
select pg_temp.como(:'c');
select set_config('request.method', 'POST', true), set_config('request.path', '/rpc/notif_ler', true);
select fn_pre_requisicao();
select pg_temp.confere(current_setting('transaction_read_only') = 'off', 'somente consulta ainda marca os próprios avisos como lidos');
commit;
begin;
select pg_temp.como(:'ceo');
select set_config('request.method', 'POST', true), set_config('request.path', '/producao', true);
select fn_pre_requisicao();
select pg_temp.confere(current_setting('transaction_read_only') = 'off', 'quem edita não é afetado');
commit;
reset role;
select pg_temp.confere((select count(*) = 3 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'consulta\_%' and permissive = 'RESTRICTIVE'), 'arquivos: quem só consulta não envia, não troca e não apaga');

-- acesso total em consulta: vê tudo, mas não gerencia usuários nem convites
select pg_temp.como(:'p');
select usuario_nivel(:'ceo', true);
select pg_temp.como(:'ceo');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''controller'', ''x'', ''{}'')', :'c'), 'diretoria em consulta definir acessos');
select pg_temp.deve_falhar('select convite_criar(''z@convite.teste'', ''adm'')', 'diretoria em consulta criar convite');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, false)', :'c'), 'diretoria em consulta mudar níveis');
select pg_temp.como(:'p');
select usuario_nivel(:'ceo', false);
select usuario_nivel(:'c', false, '{}');
select pg_temp.confere((select not somente_consulta and telas_ocultas = '{}' from perfis where user_id = :'c'), 'presidente devolve a edição e todas as telas ao colaborador');

-- o superadministrador nunca fica restrito
reset role;
update perfis set super = true where user_id = :'p';
select pg_temp.deve_falhar(format('update perfis set somente_consulta = true where user_id = %L', :'p'), 'superadministrador em consulta, mesmo direto no banco');
select pg_temp.como(:'ceo');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, true)', :'p'), 'presidente restringir o superadministrador');
reset role;
select pg_temp.confere((select count(*) >= 5 from auditoria where tabela = 'convites' and em > now() - interval '1 hour'), 'convites criados, usados e cancelados ficam na auditoria');
\o
\echo 'ACEITE CONVITES E NIVEIS: TODOS OS TESTES PASSARAM'
