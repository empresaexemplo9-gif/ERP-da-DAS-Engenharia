-- Teste de aceite: vínculo com a Microsoft 365, segunda parte (migração 0158).
-- Novos tipos no registro de envios; o que é trazido da Microsoft fica na obra, no nome de quem trouxe, e não se altera
-- nem se apaga; assinaturas e avisos do servidor só são vistos por quem tem acesso total e só o servidor grava.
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
\set d '00000000-0000-0000-0000-0000000058d1'
\set e '00000000-0000-0000-0000-0000000058d2'
\set f '00000000-0000-0000-0000-0000000058d3'
select id as obra from obras order by codigo limit 1 \gset
select id as outra from obras order by codigo offset 1 limit 1 \gset

insert into auth.users (id, email, raw_user_meta_data) values
  (:'d', 'diretor@ms2.teste', '{"nome":"Diretor Teste"}'), (:'e', 'engenheiro@ms2.teste', '{"nome":"Engenheiro Teste"}'), (:'f', 'financeiro@ms2.teste', '{"nome":"Financeiro Teste"}');
update perfis set perfil = 'diretor' where user_id = :'d';
update perfis set perfil = 'engenheiro' where user_id = :'e';
update perfis set perfil = 'financeiro' where user_id = :'f';
insert into usuario_obras (user_id, obra_id) values (:'e', :'obra');

-- 1. Registro de envios aceita os tipos novos e continua recusando o que não existe
select pg_temp.como(:'e');
insert into microsoft_envios (servico, destino) values ('tarefa', 'To Do › Tarefas · Conferir medição'), ('excel', 'OneDrive › EAR/DEMO-001/Produção'), ('automatico', 'cliente@empresa.com.br · pela caixa ear@empresa.com.br');
select pg_temp.confere((select count(*) = 3 and bool_and(user_id = :'e'::uuid) from microsoft_envios where servico in ('tarefa', 'excel', 'automatico')), 'tarefa, planilha fixa e envio automático entram no registro, no nome de quem fez');
select pg_temp.deve_falhar($$insert into microsoft_envios (servico) values ('outro')$$, 'tipo de envio que não existe');

-- 2. Trazido da Microsoft: só na obra da pessoa, só na pasta da obra, no próprio nome; não se altera nem se apaga
insert into microsoft_recebidos (obra_id, origem, remetente, assunto, arquivo, bytes, path)
  values (:'obra', 'email', 'Fornecedor <nf@fornecedor.com.br>', 'NF 123', 'nf123.pdf', 1000, :'obra' || '/microsoft/1-nf123.pdf');
select pg_temp.confere((select count(*) = 1 and bool_and(user_id = :'e'::uuid and quem = 'Engenheiro Teste') from microsoft_recebidos), 'o arquivo trazido fica registrado no nome de quem trouxe');
select pg_temp.deve_falhar(format($$insert into microsoft_recebidos (obra_id, origem, arquivo, path) values (%L, 'onedrive', 'x.xlsx', %L)$$, :'outra', :'outra' || '/microsoft/2-x.xlsx'), 'trazer arquivo para obra que a pessoa não acompanha');
select pg_temp.deve_falhar(format($$insert into microsoft_recebidos (obra_id, origem, arquivo, path) values (%L, 'onedrive', 'x.xlsx', %L)$$, :'obra', :'outra' || '/microsoft/3-x.xlsx'), 'registrar arquivo guardado na pasta de outra obra');
select pg_temp.deve_falhar(format($$insert into microsoft_recebidos (obra_id, origem, arquivo, path) values (%L, 'teams', 'x.xlsx', %L)$$, :'obra', :'obra' || '/microsoft/4-x.xlsx'), 'origem que não existe');
select pg_temp.deve_falhar(format($$insert into microsoft_recebidos (user_id, obra_id, origem, arquivo, path) values (%L, %L, 'email', 'x.pdf', %L)$$, :'d', :'obra', :'obra' || '/microsoft/5-x.pdf'), 'registrar no nome de outra pessoa');
select pg_temp.deve_falhar($$update microsoft_recebidos set arquivo = 'outro.pdf'$$, 'alterar o registro do que foi trazido');
select pg_temp.deve_falhar($$delete from microsoft_recebidos$$, 'apagar o registro do que foi trazido');
select pg_temp.como(:'f');
select pg_temp.confere((select count(*) = 1 from microsoft_recebidos), 'o financeiro vê o que foi trazido (como vê os anexos)');
select pg_temp.deve_falhar(format($$insert into microsoft_recebidos (obra_id, origem, arquivo, path) values (%L, 'email', 'x.pdf', %L)$$, :'obra', :'obra' || '/microsoft/6-x.pdf'), 'financeiro trazer arquivo (não anexa na obra)');
select pg_temp.como(:'d');
select pg_temp.confere((select count(*) = 1 from microsoft_recebidos), 'quem tem acesso total vê o que foi trazido em qualquer obra');

-- 3. Servidor: só quem tem acesso total comanda e vê; só o servidor grava
select pg_temp.confere(microsoft_admin(), 'quem tem acesso total comanda a parte do servidor');
select pg_temp.deve_falhar($$insert into microsoft_assinaturas (id, recurso, caixa, expira_em) values ('assinatura-falsa', 'users/x/messages', 'ear@empresa.com.br', now() + interval '1 day')$$, 'usuário criar assinatura direto no banco');
select pg_temp.deve_falhar($$insert into microsoft_avisos (assinatura, tipo, item_id) values ('a', 'created', 'i')$$, 'usuário gravar aviso direto no banco');
select pg_temp.deve_falhar($$select microsoft_aviso_registrar('a', 'created', 'i', null, null, null, null, null)$$, 'usuário chamar a entrega de avisos');
select pg_temp.deve_falhar($$select microsoft_renovar_disparar()$$, 'usuário disparar a renovação');
select pg_temp.como(:'e');
select pg_temp.confere(not microsoft_admin(), 'engenheiro não comanda a parte do servidor');
reset role;
update perfis set somente_consulta = true where user_id = :'d';
select pg_temp.como(:'d');
select pg_temp.confere(not microsoft_admin(), 'acesso total somente de consulta não comanda a parte do servidor');
reset role; update perfis set somente_consulta = false where user_id = :'d';

set role service_role;
insert into microsoft_assinaturas (id, recurso, caixa, expira_em) values ('assinatura-teste-58', 'users/ear@empresa.com.br/mailFolders(''inbox'')/messages', 'ear@empresa.com.br', now() + interval '2 days');
select pg_temp.confere(microsoft_aviso_registrar('assinatura-teste-58', 'created', 'mensagem-1', 'ear@empresa.com.br', 'Cliente <c@cliente.com.br>', 'Medição de dezembro', true, now()), 'o servidor registra o aviso de e-mail novo');
select pg_temp.confere(not microsoft_aviso_registrar('assinatura-teste-58', 'created', 'mensagem-1', 'ear@empresa.com.br', 'Cliente <c@cliente.com.br>', 'Medição de dezembro', true, now()), 'aviso repetido pela Microsoft não duplica');
select pg_temp.confere(not microsoft_aviso_registrar('assinatura-que-nao-existe', 'created', 'mensagem-2', null, null, null, null, null), 'aviso de assinatura desconhecida é ignorado');
update microsoft_assinaturas set ativa = false where id = 'assinatura-teste-58';
select pg_temp.confere(not microsoft_aviso_registrar('assinatura-teste-58', 'created', 'mensagem-3', null, null, null, null, null), 'aviso de assinatura desligada é ignorado');
reset role;
select pg_temp.confere((select count(*) = 1 from microsoft_avisos), 'ficou um aviso só');
select pg_temp.confere((select count(*) = 1 from notificacoes where tela = 'microsoft' and perfil = 'diretor' and titulo like 'E-mail novo em ear@empresa.com.br' and corpo like '%Medição de dezembro%com anexo'), 'o aviso foi para o sino de quem tem acesso total');
select microsoft_renovar_disparar();   -- sem assinatura ativa, não chama nada (nem exige o cofre)
select pg_temp.como(:'d');
select pg_temp.confere((select count(*) = 1 from microsoft_avisos) and (select count(*) = 1 from microsoft_assinaturas), 'quem tem acesso total vê assinaturas e avisos');
select pg_temp.como(:'e');
select pg_temp.confere((select count(*) = 0 from microsoft_avisos) and (select count(*) = 0 from microsoft_assinaturas), 'os demais não veem assinaturas nem avisos');

-- limpeza
reset role;
delete from notificacoes where tela = 'microsoft' and titulo like 'E-mail novo em ear@empresa.com.br';
delete from microsoft_avisos where assinatura = 'assinatura-teste-58';
delete from microsoft_assinaturas where id = 'assinatura-teste-58';
delete from microsoft_recebidos where user_id in (:'d', :'e', :'f');
delete from microsoft_envios where user_id in (:'d', :'e', :'f');
delete from usuario_obras where user_id in (:'d', :'e', :'f');
delete from auth.users where id in (:'d', :'e', :'f');
\o
\echo 'Vínculo com a Microsoft, segunda parte: aceite concluído.'
