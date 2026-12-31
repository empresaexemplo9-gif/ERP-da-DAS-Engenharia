-- Teste de aceite: higiene do banco. Vale para qualquer migração futura: tabela nova tem regra de acesso por linha, chave
-- estrangeira nova tem índice, função nova tem caminho de busca fixo e função de gatilho não é executável por quem usa a API.
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
create or replace function pg_temp.confere(cond boolean, rotulo text, detalhe text default null) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: % %', rotulo, coalesce('→ ' || detalhe, ''); end if; raise notice 'OK  %', rotulo; end $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
grant usage on schema public, auth to authenticated, anon;

select pg_temp.confere(count(*) = 0, 'toda tabela tem regra de acesso por linha', string_agg(c.relname, ', '))
  from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity;

select pg_temp.confere(count(*) = 0, 'toda chave estrangeira tem índice que começa pelas colunas dela', string_agg(c.conrelid::regclass || '.' || c.conname, ', '))
  from pg_constraint c join pg_namespace n on n.oid = c.connamespace
 where c.contype = 'f' and n.nspname = 'public'
   and not exists (select 1 from pg_index i where i.indrelid = c.conrelid and (string_to_array(i.indkey::text, ' ')::int2[])[1:cardinality(c.conkey)] @> c.conkey);

select pg_temp.confere(count(*) = 0, 'toda função tem o caminho de busca fixo', string_agg(p.oid::regprocedure::text, ', '))
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f' and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');

select pg_temp.confere(count(*) > 80, 'há funções de gatilho para conferir') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prorettype = 'trigger'::regtype;
select pg_temp.confere(count(*) = 0, 'nenhuma função de gatilho é executável por visitante ou por usuário da API', string_agg(p.proname, ', '))
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prorettype = 'trigger'::regtype and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'));

-- os gatilhos continuam disparando para quem grava pela API, sem a permissão de execução
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-0000000081a1', 'diretor@higiene.teste', '{"nome":"Diretor Higiene"}');
update perfis set perfil = 'diretor' where user_id = '00000000-0000-0000-0000-0000000081a1';
select set_config('role', 'authenticated', false), set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000081a1', false);
insert into fornecedores (razao, cnpj) values ('Fornecedor Higiene Ltda', '11.222.333/0001-81');
select pg_temp.confere((select count(*) = 1 from fornecedores where razao = 'Fornecedor Higiene Ltda'), 'usuário da API grava em tabela com gatilho');
reset role;
select pg_temp.confere((select count(*) >= 1 from auditoria where tabela = 'fornecedores' and depois ->> 'razao' = 'Fornecedor Higiene Ltda'), 'o gatilho de auditoria disparou nessa gravação');
select set_config('role', 'authenticated', false);
select pg_temp.deve_falhar('select fn_audit()', 'usuário da API chamar uma função de gatilho diretamente');
reset role;

-- as funções auxiliares que ganharam caminho de busca fixo respondem igual
select pg_temp.confere(rel_num(' 1,5 ') = 1.5 and rel_num('x') is null, 'rel_num lê número com vírgula');
select pg_temp.confere(int_txt('Usina Ação-01') = 'usinaacao01', 'int_txt normaliza o texto');
select pg_temp.confere(int_num('1.234,56') is not null and int_data('31/12/2026') = date '2026-12-31', 'int_num e int_data leem os formatos brasileiros');
\o
\echo 'ACEITE HIGIENE DO BANCO: TODOS OS TESTES PASSARAM'
