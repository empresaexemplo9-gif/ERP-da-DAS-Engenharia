-- Teste de aceite: reserva do nível de superadministrador para um e-mail que ainda não tem conta.
-- A implantação guarda só o resumo (sha256) do endereço; o nível entra quando a conta confirma esse e-mail.
-- O banco de teste precisa das colunas auth.users.email_confirmed_at e confirmation_sent_at, como no Supabase.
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
create or replace function pg_temp.resumo(e text) returns text language sql as $$ select encode(sha256(convert_to(lower(e), 'UTF8')), 'hex') $$;
grant usage on schema public, auth to authenticated, anon;
\set a '00000000-0000-0000-0000-0000000061a1'
\set h '00000000-0000-0000-0000-0000000061a2'
\set b '00000000-0000-0000-0000-0000000061a3'
\set c '00000000-0000-0000-0000-0000000061a4'
\set v '00000000-0000-0000-0000-0000000061a5'
\set f '00000000-0000-0000-0000-0000000061a6'
\set g '00000000-0000-0000-0000-0000000061a7'
\set n '00000000-0000-0000-0000-0000000061a8'

-- base: um superadministrador e um diretor comum, ambos com o e-mail confirmado
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values (:'a', 'dono@reserva.teste', '{"nome":"Dono"}', now()), (:'h', 'diretor@reserva.teste', '{"nome":"Diretor Comum"}', now());
update perfis set perfil = 'diretor', super = true where user_id = :'a';
update perfis set perfil = 'diretor' where user_id = :'h';

-- a implantação reserva o e-mail: fica só o resumo, com validade
insert into super_reservas (email_hash) values (pg_temp.resumo('reservada@reserva.teste'));
select pg_temp.confere((select count(*) = 0 from super_reservas r where to_jsonb(r)::text ilike '%reserva.teste%'), 'a reserva não guarda o endereço de e-mail');
select pg_temp.confere((select expira_em between now() + interval '29 days' and now() + interval '31 days' from super_reservas), 'a reserva vale 30 dias');
select pg_temp.deve_falhar('insert into super_reservas (email_hash) values (''reservada@reserva.teste'')', 'guardar o endereço no lugar do resumo');

-- a conta é criada, o serviço de contas envia a confirmação e ela ainda não foi confirmada: entra como qualquer conta nova
insert into auth.users (id, email, raw_user_meta_data, confirmation_sent_at) values (:'b', 'Reservada@Reserva.Teste', '{"nome":"Pessoa Reservada"}', now());
select pg_temp.confere((select perfil = 'pendente' and not super from perfis where user_id = :'b'), 'antes de confirmar o e-mail a conta reservada é uma conta comum, aguardando liberação');
select pg_temp.confere((select usado_em is null from super_reservas where email_hash = pg_temp.resumo('reservada@reserva.teste')), 'a reserva continua aberta enquanto o e-mail não é confirmado');

-- outro e-mail confirma: nada muda
insert into auth.users (id, email, raw_user_meta_data, confirmation_sent_at) values (:'c', 'outra@reserva.teste', '{"nome":"Outra Pessoa"}', now());
update auth.users set email_confirmed_at = now() where id = :'c';
select pg_temp.confere((select perfil = 'pendente' and not super from perfis where user_id = :'c'), 'confirmar um e-mail sem reserva não dá nível nenhum');

-- o e-mail reservado é confirmado por quem só alcança o esquema de contas (como o serviço de contas): a conta vira superadministrador, sem restrição
do $$ begin if not exists (select 1 from pg_roles where rolname = 'servico_contas_teste') then create role servico_contas_teste nologin; end if; end $$;   -- papel vale para o servidor inteiro
grant usage on schema auth to servico_contas_teste; grant select, insert, update on auth.users to servico_contas_teste;
set role servico_contas_teste;
update auth.users set email_confirmed_at = now() where id = :'b';
reset role;
select pg_temp.confere((select super and perfil = 'diretor' and not somente_consulta and telas_ocultas = '{}' from perfis where user_id = :'b'), 'ao confirmar o e-mail reservado (maiúsculas não importam) a conta entra como superadministrador');
select pg_temp.confere((select usado_em is not null and usado_por = :'b' from super_reservas where email_hash = pg_temp.resumo('reservada@reserva.teste')), 'a reserva fica marcada como usada por essa conta');
select pg_temp.confere((select count(*) = 1 from notificacoes where titulo = 'Nova conta de superadministrador' and corpo like 'Pessoa Reservada%'), 'quem tem acesso total é avisado da nova conta de superadministrador');
select pg_temp.confere((select count(*) = 1 from auditoria where tabela = 'perfis' and registro_id = :'b' and antes ->> 'super' = 'false' and depois ->> 'super' = 'true'), 'a entrada no nível fica na auditoria');
select pg_temp.como(:'b');
select pg_temp.confere(sou_super() and meu_perfil() = 'diretor' and not eu_consulta(), 'a nova conta tem os poderes de superadministrador');
reset role;

-- reserva usada não vale outra vez
update perfis set super = false where user_id = :'b';
update auth.users set email_confirmed_at = null where id = :'b';
update auth.users set email_confirmed_at = now() where id = :'b';
select pg_temp.confere((select not super from perfis where user_id = :'b'), 'uma reserva já usada não devolve o nível');
update perfis set super = true where user_id = :'b';

-- reserva vencida não vale
insert into super_reservas (email_hash, expira_em) values (pg_temp.resumo('vencida@reserva.teste'), now() - interval '1 minute');
insert into auth.users (id, email, raw_user_meta_data, confirmation_sent_at) values (:'v', 'vencida@reserva.teste', '{"nome":"Reserva Vencida"}', now());
update auth.users set email_confirmed_at = now() where id = :'v';
select pg_temp.confere((select perfil = 'pendente' and not super from perfis where user_id = :'v'), 'reserva vencida não dá o nível');

-- sem o envio da confirmação não há prova de quem é o dono do endereço: conta que nasce confirmada ou é confirmada sem envio não recebe
insert into super_reservas (email_hash) values (pg_temp.resumo('nasce@reserva.teste')), (pg_temp.resumo('semenvio@reserva.teste'));
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values (:'f', 'nasce@reserva.teste', '{"nome":"Nasce Confirmada"}', now());
select pg_temp.confere((select perfil = 'pendente' and not super from perfis where user_id = :'f'), 'conta que já nasce confirmada (confirmação de e-mail desligada) não recebe o nível');
insert into auth.users (id, email, raw_user_meta_data) values (:'n', 'semenvio@reserva.teste', '{"nome":"Sem Envio"}');
update auth.users set email_confirmed_at = now() where id = :'n';
select pg_temp.confere((select perfil = 'pendente' and not super from perfis where user_id = :'n'), 'conta confirmada sem envio do e-mail de confirmação não recebe o nível');
select pg_temp.confere((select count(*) = 2 from super_reservas where usado_em is null and email_hash in (pg_temp.resumo('nasce@reserva.teste'), pg_temp.resumo('semenvio@reserva.teste'))), 'essas duas reservas continuam abertas');
delete from super_reservas where email_hash in (pg_temp.resumo('nasce@reserva.teste'), pg_temp.resumo('semenvio@reserva.teste'));

-- reserva junto com convite restrito: prevalece o nível de superadministrador, sem restrição
select pg_temp.como(:'a');
select convite_criar('convidada@reserva.teste', 'engenheiro', '{}', 'Convidada', 'Engenheira', true, array['painel']) as tok \gset
reset role;
insert into super_reservas (email_hash) values (pg_temp.resumo('convidada@reserva.teste'));
insert into auth.users (id, email, raw_user_meta_data, confirmation_sent_at) values (:'g', 'convidada@reserva.teste', jsonb_build_object('nome', 'Convidada', 'convite', :'tok'), now());
select pg_temp.confere((select perfil = 'engenheiro' and somente_consulta and not super from perfis where user_id = :'g'), 'antes de confirmar, vale o que o convite definiu');
update auth.users set email_confirmed_at = now() where id = :'g';
select pg_temp.confere((select super and perfil = 'diretor' and not somente_consulta and telas_ocultas = '{}' from perfis where user_id = :'g'), 'ao confirmar, a reserva prevalece sobre o convite restrito');

-- o que não dá o nível: atualização comum da conta e troca de e-mail de conta já confirmada
insert into super_reservas (email_hash) values (pg_temp.resumo('trocada@reserva.teste'));
update auth.users set last_sign_in_at = now() where id = :'c';
update auth.users set email = 'trocada@reserva.teste' where id = :'c';
select pg_temp.confere((select not super from perfis where user_id = :'c') and (select usado_em is null from super_reservas where email_hash = pg_temp.resumo('trocada@reserva.teste')), 'trocar o e-mail de uma conta já confirmada para um endereço reservado não dá o nível');

-- ninguém alcança a reserva pela API; só um superadministrador vê quantas estão abertas
select pg_temp.como(:'h');
select pg_temp.deve_falhar('select count(*) from super_reservas', 'diretor comum ler as reservas');
select pg_temp.deve_falhar('insert into super_reservas (email_hash) values (repeat(''a'', 64))', 'diretor comum criar uma reserva');
select pg_temp.deve_falhar(format('select super_aplicar_reserva(%L, ''trocada@reserva.teste'')', :'h'), 'diretor comum aplicar uma reserva a si mesmo');
select pg_temp.confere(super_reservas_abertas() is null, 'diretor comum não vê quantas reservas existem');
select pg_temp.como(:'a');
select pg_temp.deve_falhar('select count(*) from super_reservas', 'superadministrador ler a tabela de reservas pela API');
select pg_temp.deve_falhar('insert into super_reservas (email_hash) values (repeat(''b'', 64))', 'superadministrador criar reserva pela API');
select pg_temp.confere((super_reservas_abertas() ->> 'abertas')::int = 1 and (super_reservas_abertas() ->> 'expira_em') is not null, 'superadministrador vê quantas reservas aguardam a criação da conta');
set role anon;
select pg_temp.deve_falhar('select super_reservas_abertas()', 'visitante sem login consultar as reservas');
reset role;
select pg_temp.confere((select count(*) = 3 from perfis where super), 'ficam três contas de superadministrador: a da implantação e as duas que confirmaram o e-mail reservado');
select pg_temp.confere((select count(*) >= 5 from auditoria where tabela = 'super_reservas'), 'criação e uso das reservas ficam na auditoria');
\o
\echo 'ACEITE SUPER RESERVA: TODOS OS TESTES PASSARAM'
