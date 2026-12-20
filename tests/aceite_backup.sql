-- Teste de aceite do backup externo: quem pode consultar e pedir, e o que a rotina de cópia enxerga. Roda numa transação e desfaz tudo no fim.
-- Precisa do papel service_role, do esquema vault e das colunas do storage do Supabase (no banco de teste local, equivalentes mínimos).
\set ON_ERROR_STOP 1
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),
  ('00000000-0000-0000-0000-00000000000f','fin@teste'),('00000000-0000-0000-0000-00000000000a','adm@teste') on conflict do nothing;
insert into perfis (user_id, nome, perfil) values ('00000000-0000-0000-0000-00000000000d','Dir Teste','diretor'),('00000000-0000-0000-0000-00000000000e','Eng Teste','engenheiro'),
  ('00000000-0000-0000-0000-00000000000c','Controller Teste','controller'),('00000000-0000-0000-0000-00000000000f','Fin Teste','financeiro'),('00000000-0000-0000-0000-00000000000a','Adm Teste','adm')
  on conflict (user_id) do update set perfil = excluded.perfil, nome = excluded.nome;
insert into usuario_obras select u, (select id from obras where codigo = 'DEMO-001') from unnest(array['00000000-0000-0000-0000-00000000000e','00000000-0000-0000-0000-00000000000c','00000000-0000-0000-0000-00000000000a']::uuid[]) u on conflict do nothing;
grant usage on schema public, auth to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,true), set_config('request.jwt.claims','{"aal":"aal2"}',true) $$;
create function pg_temp.raiz() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true), set_config('request.jwt.claims','',true) $$;
create function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
create temp table o on commit drop as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table t (k text primary key, id uuid) on commit drop; grant all on t to authenticated;


-- só o diretor consulta e pede backup; as rotinas internas não são chamadas por usuário do sistema
select pg_temp.como('d');
select pg_temp.confere((select (backup_situacao()->>'configurado') = 'false' and jsonb_array_length(backup_situacao()->'ultimas') = 0), 'diretor consulta a situação do backup (ambiente sem chaves: não configurado)');
select pg_temp.deve_falhar('select backup_agora()', 'pedir backup sem as chaves no cofre');
select pg_temp.como('e');
select pg_temp.deve_falhar('select backup_situacao()', 'engenheiro consultar o backup');
select pg_temp.deve_falhar('select backup_agora()', 'engenheiro pedir backup');
select pg_temp.confere((select count(*) = 0 from backup_execucoes), 'engenheiro não lê o histórico de backups');
select pg_temp.deve_falhar($q$select backup_dump('public', 'colaborador_privado', 0, 10)$q$, 'usuário do sistema ler uma tabela pelo backup');
select pg_temp.deve_falhar('select backup_cfg()', 'usuário do sistema ler as chaves do backup');
select pg_temp.deve_falhar('select * from backup_tabelas()', 'usuário do sistema listar as tabelas do backup');
select pg_temp.deve_falhar('select * from backup_pendentes(10)', 'usuário do sistema listar os arquivos pendentes');
select pg_temp.deve_falhar($q$select backup_disparar(null, 'manual')$q$, 'usuário do sistema disparar a função de backup direto');
select pg_temp.como('d');
select pg_temp.deve_falhar($q$select backup_dump('public', 'obras', 0, 10)$q$, 'nem o diretor lê tabela pelo backup');
select set_config('role', 'anon', true);
select pg_temp.deve_falhar('select backup_situacao()', 'visitante consultar o backup');
select pg_temp.deve_falhar('select backup_cfg()', 'visitante ler as chaves');

-- a rotina de backup (service_role) enxerga tudo o que precisa
select pg_temp.raiz(); select set_config('role', 'service_role', true);
select pg_temp.confere((select count(*) > 100 and bool_or(esquema = 'auth' and tabela = 'users') and bool_or(tabela = 'colaborador_privado') from backup_tabelas()), 'o backup cobre todas as tabelas do sistema e os logins');
select pg_temp.confere((select backup_dump('public', 'obras', 0, 10) like '%DEMO-001%'), 'trecho de tabela sai em JSON, uma linha por registro');
select pg_temp.confere((select backup_dump('public', 'obras', 1, 10) = ''), 'depois da última linha, o trecho vem vazio');
select pg_temp.deve_falhar($q$select backup_dump('pg_catalog', 'pg_authid', 0, 10)$q$, 'tabela fora da lista do backup');
select pg_temp.raiz();
select pg_temp.confere((select (select sum(array_length(string_to_array(backup_dump('public', 'auditoria', o, 100), E'\n'), 1)) from generate_series(0, 900, 100) o) = (select count(*) from auditoria)), 'tabela lida em trechos de 100 soma o total de linhas, sem repetir nem pular');
select pg_temp.raiz();
insert into storage.objects (bucket_id, name, metadata) values ('anexos', 'teste/a.pdf', '{"size": 10}'), ('anexos', 'teste/b.pdf', '{"size": 20}');
insert into backup_arquivos (bucket, nome, versao, bytes) select bucket_id, name, coalesce(updated_at, created_at)::text, 10 from storage.objects where name = 'teste/a.pdf';
select pg_temp.confere((select count(*) = 1 and min(nome) = 'teste/b.pdf' from backup_pendentes(10) where nome like 'teste/%'), 'arquivo já copiado não entra de novo; o novo fica pendente');
update storage.objects set updated_at = now() + interval '1 minute' where name = 'teste/a.pdf';
select pg_temp.confere((select count(*) = 2 from backup_pendentes(10) where nome like 'teste/%'), 'arquivo alterado depois da cópia volta a ficar pendente');
insert into backup_arquivos (bucket, nome, versao, bytes, erro, tentativas) select bucket_id, name, coalesce(updated_at, created_at)::text, 20, 'falha', 5 from storage.objects where name = 'teste/b.pdf';
select pg_temp.confere((select count(*) = 1 from backup_pendentes(10) where nome like 'teste/%'), 'arquivo que falhou 5 vezes sai da fila até mudar');

-- backup no computador: só o diretor lê; os logins vão sem senha; a cópia fica registrada
select pg_temp.como('e');
select pg_temp.deve_falhar('select * from backup_local_tabelas()', 'engenheiro listar as tabelas do backup no computador');
select pg_temp.deve_falhar($q$select backup_local_dump('public', 'colaborador_privado', 0, 10)$q$, 'engenheiro ler tabela pelo backup no computador');
select pg_temp.deve_falhar('select * from backup_local_arquivos()', 'engenheiro listar os anexos');
select pg_temp.deve_falhar($q$select backup_local_registrar(1, 1, 0, 0, 1, 'x')$q$, 'engenheiro registrar uma cópia');
select pg_temp.como('d');
select pg_temp.confere((select count(*) > 100 and count(*) filter (where esquema = 'auth') = 1 and count(*) filter (where esquema = 'storage') = 0 from backup_local_tabelas()), 'diretor lista as tabelas do sistema e os logins');
select pg_temp.confere((select backup_local_dump('public', 'obras', 0, 10) like '%DEMO-001%'), 'diretor lê os dados de uma tabela');
select pg_temp.confere((select backup_local_dump('auth', 'users', 0, 100) like '%diretor@teste%' and backup_local_dump('auth', 'users', 0, 100) not like '%password%'), 'logins vão com e-mail e sem senha');
select pg_temp.deve_falhar($q$select backup_local_dump('auth', 'identities', 0, 10)$q$, 'tabela fora do backup no computador');
select pg_temp.confere((select count(*) >= 2 from backup_local_arquivos()), 'diretor lista os anexos de todos os buckets');
select backup_local_registrar(119, 795, 2, 1, 123456, 'Computador · pasta Teste/EAR-backup');
select pg_temp.confere((select tipo = 'local' and status = 'ok' and pedido_por = 'Dir Teste' and linhas = 795 and erro like '1 anexo%' from backup_execucoes order by inicio desc limit 1), 'a cópia no computador fica no histórico, com quem fez');
select pg_temp.confere((select (backup_situacao()->>'ultimo_local') is not null and (backup_situacao()->>'ultimo_ok') is null), 'a cópia no computador não conta como backup externo em dia');

rollback;
\echo TODOS OS TESTES PASSARAM
