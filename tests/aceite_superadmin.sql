-- Teste de aceite: superadministrador. Conta de quem implanta e responde pela plataforma (pode haver mais de uma), com acesso
-- total, que os demais usuários com acesso total não alteram; ninguém recebe esse nível pela tela, só na implantação (direto no banco).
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
\set s '00000000-0000-0000-0000-0000000051a1'
\set d '00000000-0000-0000-0000-0000000051a2'
\set e '00000000-0000-0000-0000-0000000051a3'

insert into auth.users (id, email, raw_user_meta_data) values (:'s', 'super@super.teste', '{"nome":"Super Teste"}'), (:'d', 'diretor@super.teste', '{"nome":"Diretor Comum"}'), (:'e', 'engenheiro@super.teste', '{"nome":"Engenheiro Comum"}');
select pg_temp.confere((select bool_and(not super) from perfis), 'conta nova nunca nasce superadministrador');

-- implantação: a primeira conta é marcada direto no banco
update perfis set perfil = 'diretor', super = true where user_id = :'s';
update perfis set perfil = 'diretor' where user_id = :'d';
update perfis set perfil = 'engenheiro' where user_id = :'e';
select pg_temp.deve_falhar(format('update perfis set perfil = ''pendente'' where user_id = %L', :'s'), 'rebaixar o superadministrador, mesmo direto no banco');
select pg_temp.confere((select count(*) = 1 from auditoria where tabela = 'perfis' and registro_id = :'s' and em > now() - interval '1 hour' and antes ->> 'super' = 'false' and depois ->> 'super' = 'true'), 'a marcação fica na auditoria');

-- diretor comum: acesso total, mas não mexe na conta do superadministrador
select pg_temp.como(:'d');
select pg_temp.confere(not sou_super() and meu_perfil() = 'diretor', 'diretor comum tem acesso total e não é superadministrador');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''engenheiro'', ''Super Teste'', ''{}'')', :'s'), 'diretor comum rebaixar o superadministrador');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''pendente'', ''Super Teste'', ''{}'')', :'s'), 'diretor comum bloquear o superadministrador');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''diretor'', ''Outro nome'', ''{}'', ''Outro cargo'')', :'s'), 'diretor comum editar nome e cargo do superadministrador');
select pg_temp.deve_falhar(format('select usuario_vincular(%L, null)', :'s'), 'diretor comum mexer no vínculo do superadministrador');
update perfis set super = true where user_id = :'d';
update perfis set super = false, perfil = 'pendente' where user_id = :'s';
select pg_temp.confere((select not super from perfis where user_id = :'d') and (select super and perfil = 'diretor' and nome = 'Super Teste' from perfis where user_id = :'s'), 'alteração direta na tabela não tem efeito');
select usuario_definir(:'e', 'controller', 'Engenheiro Comum', '{}');
select pg_temp.confere((select perfil = 'controller' from perfis where user_id = :'e'), 'diretor comum continua definindo o acesso dos demais usuários');

-- quem não tem acesso total
select pg_temp.como(:'e');
select pg_temp.confere(not sou_super(), 'outro setor não é superadministrador');
set role anon;
select pg_temp.deve_falhar('select sou_super()', 'visitante sem login consultar');

-- superadministrador: edita os próprios dados e continua com acesso total
select pg_temp.como(:'s');
select pg_temp.confere(sou_super() and meu_perfil() = 'diretor', 'superadministrador tem acesso total');
select usuario_definir(:'s', 'diretor', 'Super Renomeado', '{}', 'Responsável pela plataforma');
select pg_temp.confere((select super and perfil = 'diretor' and nome = 'Super Renomeado' and cargo = 'Responsável pela plataforma' from perfis where user_id = :'s'), 'superadministrador edita o próprio nome e cargo e continua marcado');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''engenheiro'', ''Super Renomeado'', ''{}'')', :'s'), 'superadministrador tirar o próprio acesso total');
select usuario_definir(:'d', 'financeiro', 'Diretor Comum', '{}');
select pg_temp.confere((select perfil = 'financeiro' from perfis where user_id = :'d'), 'superadministrador define o acesso de qualquer outra conta, inclusive de quem tinha acesso total');
select usuario_definir(:'d', 'diretor', 'Diretor Comum', '{}', 'Presidente (CEO)');
select pg_temp.confere(to_regprocedure('usuario_super(uuid, boolean)') is null, 'não existe caminho pela tela para marcar outro superadministrador');

-- mais de um superadministrador: a implantação marca outra conta, sempre direto no banco e só em quem tem acesso total
reset role;
select pg_temp.deve_falhar(format('update perfis set super = true where user_id = %L', :'e'), 'marcar superadministrador em conta sem acesso total');
update perfis set super = true where user_id = :'d';
select pg_temp.confere((select count(*) = 2 from perfis where super), 'a implantação marca uma segunda conta de superadministrador');
select pg_temp.como(:'d');
select pg_temp.confere(sou_super() and meu_perfil() = 'diretor', 'a segunda conta também é superadministrador, com acesso total');
select usuario_definir(:'s', 'diretor', 'Super Editado', '{}', 'Responsável');
select pg_temp.confere((select super and perfil = 'diretor' and nome = 'Super Editado' from perfis where user_id = :'s'), 'um superadministrador edita os dados de outro, que continua marcado');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''engenheiro'', ''Super Editado'', ''{}'')', :'s'), 'um superadministrador tirar o acesso total de outro');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, true, ''{}'')', :'s'), 'um superadministrador pôr outro em somente consulta');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, false, array[''painel''])', :'s'), 'um superadministrador ocultar telas de outro');
select usuario_definir(:'e', 'diretor', 'Diretor Novo', '{}');
select pg_temp.como(:'e');
select pg_temp.confere(not sou_super() and meu_perfil() = 'diretor', 'quem recebe acesso total pela tela não vira superadministrador');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''diretor'', ''Outro nome'', ''{}'')', :'s'), 'diretor comum editar a primeira conta de superadministrador');
select pg_temp.deve_falhar(format('select usuario_definir(%L, ''financeiro'', ''Diretor Comum'', ''{}'')', :'d'), 'diretor comum rebaixar a segunda conta de superadministrador');
select pg_temp.deve_falhar(format('select usuario_nivel(%L, true, ''{}'')', :'d'), 'diretor comum restringir a segunda conta de superadministrador');
reset role;
select pg_temp.confere((select count(*) = 2 from perfis where super), 'continuam duas contas de superadministrador');
reset role;
\o
\echo 'ACEITE SUPERADMIN: TODOS OS TESTES PASSARAM'
