-- Teste de aceite: vínculo com a Microsoft 365.
-- Só quem tem acesso total grava a configuração da empresa; cada pessoa vincula a própria conta; o registro de envios
-- não se altera nem se apaga; quem só consulta, o apontador e o visitante não gravam nada.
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
\set d '00000000-0000-0000-0000-0000000056d1'
\set e '00000000-0000-0000-0000-0000000056d2'
\set a '00000000-0000-0000-0000-0000000056d3'
\set c '00000000-0000-0000-0000-0000000056d4'
\set ap '00000000-0000-0000-0000-0000000056d5'
select id as obra from obras order by codigo limit 1 \gset

insert into auth.users (id, email, raw_user_meta_data) values
  (:'d', 'diretor@microsoft.teste', '{"nome":"Diretor Teste"}'), (:'e', 'engenheiro@microsoft.teste', '{"nome":"Engenheiro Teste"}'),
  (:'a', 'adm@microsoft.teste', '{"nome":"Adm Teste"}'), (:'c', 'consulta@microsoft.teste', '{"nome":"Consulta Teste"}'),
  (:'ap', 'apontador@microsoft.teste', '{"nome":"Apontador Teste"}');
update perfis set perfil = 'diretor' where user_id = :'d';
update perfis set perfil = 'engenheiro' where user_id = :'e';
update perfis set perfil = 'adm' where user_id = :'a';
update perfis set perfil = 'engenheiro', somente_consulta = true where user_id = :'c';
update perfis set perfil = 'apontador' where user_id = :'ap';

-- 1. Configuração da empresa: regra geral "microsoft", gravada só por quem tem acesso total
select pg_temp.como(:'e');
select pg_temp.deve_falhar($$insert into regras (chave, valor) values ('microsoft', '{"clientId":"11111111-2222-3333-4444-555555555555","tenant":"organizations"}')$$, 'engenheiro gravar a configuração da Microsoft');
select pg_temp.como(:'d');
select pg_temp.deve_falhar($$insert into regras (chave, valor) values ('microsoft', '{"clientId":"não é um identificador","tenant":"organizations"}')$$, 'ID do aplicativo fora do formato');
select pg_temp.deve_falhar($$insert into regras (chave, valor) values ('microsoft', '{"clientId":"11111111-2222-3333-4444-555555555555","tenant":"empresa.com/../x"}')$$, 'ID do diretório com caracteres de endereço');
select pg_temp.deve_falhar($$insert into regras (chave, valor) values ('microsoft', '"texto"')$$, 'configuração que não é um conjunto de campos');
select pg_temp.deve_falhar(format($$insert into regras (chave, obra_id, valor) values ('microsoft', %L, '{"clientId":"11111111-2222-3333-4444-555555555555","tenant":"organizations"}')$$, :'obra'), 'configuração da Microsoft por obra');
insert into regras (chave, valor) values ('microsoft', '{"ativo":true,"clientId":"11111111-2222-3333-4444-555555555555","tenant":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","servicos":{"onedrive":true,"email":true}}');
update regras set valor = valor || '{"tenant":"empresa.onmicrosoft.com"}' where chave = 'microsoft';
select pg_temp.confere((select valor->>'tenant' = 'empresa.onmicrosoft.com' from regras where chave = 'microsoft'), 'quem tem acesso total grava e altera a configuração (por identificador ou por domínio)');
select pg_temp.deve_falhar($$update regras set valor = valor || '{"clientId":"x"}' where chave = 'microsoft'$$, 'alterar para um ID do aplicativo inválido');
select pg_temp.como(:'e');
select pg_temp.confere((select valor->>'clientId' = '11111111-2222-3333-4444-555555555555' from regras where chave = 'microsoft'), 'todos leem a configuração (a conexão é feita no navegador de cada pessoa)');
select pg_temp.confere((select count(*) = 0 from regras where chave = 'microsoft' and valor::text ~* 'secret|senha|token'), 'a configuração não guarda segredo');

-- 2. Cada pessoa vincula a própria conta
insert into microsoft_contas (conta, nome, diretorio, ms_id) values ('engenheiro@empresa.com.br', 'Engenheiro Teste', 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee', 'oid-e');
select pg_temp.confere((select count(*) = 1 and bool_and(user_id = :'e'::uuid) from microsoft_contas), 'a conta vinculada fica no nome de quem vinculou');
select pg_temp.deve_falhar(format($$insert into microsoft_contas (user_id, conta) values (%L, 'outro@empresa.com.br')$$, :'a'), 'vincular conta no nome de outra pessoa');
select pg_temp.deve_falhar($$insert into microsoft_contas (conta) values ('segunda@empresa.com.br')$$, 'segunda conta para a mesma pessoa');
update microsoft_contas set conta = 'engenheiro.novo@empresa.com.br' where user_id = :'e';
select pg_temp.confere((select conta = 'engenheiro.novo@empresa.com.br' from microsoft_contas where user_id = :'e'), 'a pessoa troca a própria conta vinculada');
select pg_temp.como(:'a');
select pg_temp.confere((select count(*) = 0 from microsoft_contas), 'um usuário não vê a conta vinculada de outro');
insert into microsoft_contas (conta) values ('adm@empresa.com.br');
update microsoft_contas set conta = 'invadida@empresa.com.br' where user_id = :'e';
select pg_temp.como(:'d');
select pg_temp.confere((select count(*) = 2 and bool_or(conta = 'engenheiro.novo@empresa.com.br') from microsoft_contas), 'quem tem acesso total vê todas as contas vinculadas, e ninguém altera a de outro');
delete from microsoft_contas where user_id = :'e';
select pg_temp.confere((select count(*) = 2 from microsoft_contas), 'nem quem tem acesso total apaga o vínculo de outra pessoa (a conexão fica no navegador dela)');
select pg_temp.como(:'a');
delete from microsoft_contas where user_id = :'a';
select pg_temp.como(:'d');
select pg_temp.confere((select count(*) = 1 and bool_and(user_id = :'e'::uuid) from microsoft_contas), 'a própria pessoa desvincula a conta dela');

-- 3. Registro de envios: cada um grava o seu, ninguém altera nem apaga
select pg_temp.como(:'e');
insert into microsoft_envios (obra_id, tela, servico, destino, arquivo, link) values (:'obra', 'Produção diária', 'onedrive', 'EAR/OB-001/Produção diária', 'Producao_diaria.xlsx', 'https://empresa.sharepoint.com/x');
insert into microsoft_envios (obra_id, tela, servico, destino) values (:'obra', 'Medição do cliente', 'email', 'cliente@orgao.gov.br');
select pg_temp.confere((select count(*) = 2 and bool_and(user_id = :'e'::uuid and quem = 'Engenheiro Teste') from microsoft_envios), 'o envio fica registrado com quem fez');
select pg_temp.deve_falhar(format($$insert into microsoft_envios (user_id, servico) values (%L, 'teams')$$, :'a'), 'registrar envio no nome de outra pessoa');
select pg_temp.deve_falhar($$insert into microsoft_envios (servico) values ('dropbox')$$, 'serviço que não é da Microsoft');
select pg_temp.deve_falhar($$update microsoft_envios set destino = 'apagado'$$, 'alterar o registro de envios');
select pg_temp.deve_falhar($$delete from microsoft_envios$$, 'apagar o registro de envios');
select pg_temp.confere(not has_table_privilege('authenticated', 'microsoft_envios', 'update') and not has_table_privilege('authenticated', 'microsoft_envios', 'delete')
  and not has_table_privilege('authenticated', 'microsoft_envios', 'truncate') and not has_table_privilege('authenticated', 'microsoft_contas', 'truncate'),
  'o usuário logado não tem permissão de alterar, apagar nem esvaziar o registro de envios (nem de esvaziar os vínculos)');
select pg_temp.confere(not has_table_privilege('anon', 'microsoft_envios', 'select') and not has_table_privilege('anon', 'microsoft_contas', 'select'), 'o visitante não tem permissão nenhuma nas duas tabelas');
select pg_temp.como(:'a');
select pg_temp.confere((select count(*) = 0 from microsoft_envios), 'um usuário não vê os envios de outro');
select pg_temp.como(:'d');
select pg_temp.confere((select count(*) = 2 from microsoft_envios), 'quem tem acesso total vê todos os envios');

-- 4. Quem só consulta não grava (o pedido dele roda em transação só de leitura), o apontador e o visitante não acessam
select pg_temp.como(:'c');
select set_config('request.path', '/microsoft_contas', false);
begin;
select fn_pre_requisicao();
select pg_temp.deve_falhar($$insert into microsoft_contas (conta) values ('consulta@empresa.com.br')$$, 'somente consulta vincular conta');
select pg_temp.deve_falhar($$insert into microsoft_envios (servico) values ('email')$$, 'somente consulta registrar envio');
rollback;
select pg_temp.como(:'ap');
select pg_temp.deve_falhar($$select fn_pre_requisicao()$$, 'apontador acessar as contas Microsoft');
select set_config('request.path', '', false);
set role anon;
select set_config('request.jwt.claim.sub', '', false);
select pg_temp.deve_falhar('select conta from microsoft_contas', 'visitante listar contas vinculadas');
select pg_temp.deve_falhar($$insert into microsoft_envios (servico) values ('email')$$, 'visitante registrar envio');
reset role;

-- 5. Vincular e desvincular ficam na auditoria; excluir o usuário leva o vínculo junto e mantém o registro de envios
select pg_temp.confere((select count(*) >= 3 from auditoria where tabela = 'microsoft_contas'), 'vincular e trocar a conta ficam na auditoria');
delete from auth.users where id = :'e';
select pg_temp.confere((select count(*) = 0 from microsoft_contas where user_id = :'e') and (select count(*) = 2 from microsoft_envios where user_id = :'e'), 'excluir o usuário leva o vínculo e mantém o registro do que ele enviou');

-- 6. Primeira entrada com a conta Microsoft: chega com o nome informado pela Microsoft e fica aguardando liberação,
--    mesmo quando a conta já chega confirmada (a reserva de superadministrador e o convite não valem por esse caminho)
\set m '00000000-0000-0000-0000-0000000056d6'
\set n '00000000-0000-0000-0000-0000000056d7'
insert into super_reservas (email_hash, expira_em) values (encode(sha256(convert_to('presidente@empresa.com.br', 'UTF8')), 'hex'), now() + interval '1 day');
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  (:'m', 'presidente@empresa.com.br', now(), '{"full_name":"Maria da Microsoft","name":"Maria","email":"presidente@empresa.com.br","iss":"https://login.microsoftonline.com/x/v2.0"}'),
  (:'n', 'semnome@empresa.com.br', now(), '{"name":"  João do Teams  "}');
select pg_temp.confere((select nome = 'Maria da Microsoft' and perfil = 'pendente' and not super from perfis where user_id = :'m'), 'a conta Microsoft chega com o nome da Microsoft, aguardando liberação, sem herdar a reserva de superadministrador');
select pg_temp.confere((select nome = 'João do Teams' from perfis where user_id = :'n'), 'na falta do nome completo vale o nome curto informado pela Microsoft');
select pg_temp.confere((select usado_em is null from super_reservas where email_hash = encode(sha256(convert_to('presidente@empresa.com.br', 'UTF8')), 'hex')), 'a reserva de superadministrador continua aberta para a confirmação pelo link do e-mail');
select pg_temp.confere((select count(*) = 2 from notificacoes where titulo = 'Nova conta aguardando liberação' and corpo ~ '^(Maria da Microsoft|João do Teams) criou a conta'), 'quem tem acesso total é avisado com o nome da pessoa');

\o
\echo TODOS OS TESTES PASSARAM
