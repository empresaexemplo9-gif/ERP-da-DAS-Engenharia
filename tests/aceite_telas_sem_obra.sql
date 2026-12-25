-- Teste de aceite: telas abertas mesmo sem obra. O aplicativo usa uma obra em branco (identificador só de zeros) para abrir as
-- telas de quem ainda não tem obra; as consultas voltam vazias, o período do ponto cai no mês civil e nada grava nessa obra.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', '{}');   -- engenheiro sem obra liberada

-- a lista das funções que só consultam
select pg_temp.confere((select count(*) > 150 from funcoes_de_leitura()), 'a lista das funções de consulta vem preenchida');
select pg_temp.confere((select count(*) = 6 from funcoes_de_leitura() f where f in ('caixa_saldo', 'ponto_periodo', 'ponto_competencia', 'plan_precos_itens', 'reajuste_fator', 'acesso_obra')), 'funções de consulta conhecidas estão na lista');
select pg_temp.confere((select count(*) = 0 from funcoes_de_leitura() f where f in ('plan_do_saldo', 'fin_baixar', 'usuario_definir', 'excluir_com_motivo', 'projecao_nova', 'ponto_transicao')), 'funções que gravam ficam fora da lista');
select pg_temp.confere((select count(*) = 0 from funcoes_de_leitura() f join pg_proc p on p.proname = f and p.pronamespace = 'public'::regnamespace where p.provolatile = 'v'), 'nenhuma função da lista pode gravar (nem por outra assinatura do mesmo nome)');

-- período do ponto sem configuração: mês civil, em vez de vazio
select pg_temp.confere(ponto_competencia('00000000-0000-0000-0000-000000000000', '2026-12-25') = '2026-12-01', 'obra em branco: a competência do ponto é o mês civil da data');
select pg_temp.confere((select ini = '2026-12-01' and fim = '2026-12-31' from ponto_periodo('00000000-0000-0000-0000-000000000000', '2026-12-01')), 'obra em branco: o período do ponto é o mês civil');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.confere((select ponto_competencia((select id from o), '2026-12-10') is not null and ini is not null and fim is not null and fim > ini from ponto_periodo((select id from o), '2026-12-01')), 'obra com configuração segue pela configuração dela');
select pg_temp.confere((select (c.dia_inicio = 1 and p.ini = '2026-12-01') or (c.dia_inicio > 1 and p.ini = ('2026-11-01'::date + (c.dia_inicio - 1)))
  from ponto_config c, ponto_periodo(c.obra_id, '2026-12-01') p where c.obra_id = (select id from o)), 'e o início do período respeita o dia de início cadastrado');

-- consultas com a obra em branco voltam vazias, sem erro, para quem tem acesso total
select pg_temp.confere((select count(*) = 0 from producao where obra_id = '00000000-0000-0000-0000-000000000000'), 'diretor: consulta de produção da obra em branco volta vazia');
select pg_temp.confere((select gasto = 0 and saldo = 0 from caixa_saldo('00000000-0000-0000-0000-000000000000')) is not false, 'diretor: saldo do caixa da obra em branco não dá erro');
-- e nada grava nela, mesmo se o pedido chegasse ao banco
select pg_temp.deve_falhar($$insert into caixa_reposicoes (obra_id, data, valor) values ('00000000-0000-0000-0000-000000000000', current_date, 10)$$, 'gravar entrega de caixa na obra em branco');
select pg_temp.deve_falhar($$select plan_do_saldo('00000000-0000-0000-0000-000000000000', 2027)$$, 'criar planejamento na obra em branco');

-- quem não tem obra liberada não enxerga nada de obra nenhuma
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 0 from obras), 'engenheiro sem obra liberada: nenhuma obra na lista');
select pg_temp.confere((select count(*) = 0 from producao) and (select count(*) = 0 from compras), 'engenheiro sem obra liberada: produção e compras vazias');
select pg_temp.confere(acesso_obra('00000000-0000-0000-0000-000000000000') is false, 'engenheiro sem obra liberada: sem acesso à obra em branco');
select pg_temp.confere((select count(*) > 150 from funcoes_de_leitura()), 'a lista das funções de consulta também é lida por quem não tem obra');
select set_config('role', 'anon', false), set_config('request.jwt.claim.sub', '', false);
select pg_temp.deve_falhar('select count(*) from funcoes_de_leitura()', 'visitante sem login ler a lista de funções');
reset role;
\echo ACEITE TELAS SEM OBRA: TODOS OS TESTES PASSARAM
