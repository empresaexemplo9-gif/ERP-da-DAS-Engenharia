-- Teste de aceite do reajustamento sobre a obra fictícia DEMO-001 (medição de novembro/2026: 60 un a R$ 1.000, grupo pav).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
grant usage on schema public, auth to authenticated, anon;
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
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
create temp table o as select id from obras; grant select on o to authenticated;

select pg_temp.confere((select valor = 60000 and valor_pi = 60000 from v_faturamento), 'sem data-base a obra não reajusta: faturamento igual ao preço inicial');
select pg_temp.como('e'); select pg_temp.deve_falhar('insert into indices values (''pav'', ''2025-11-01'', 100)', 'engenheiro cadastrar índice');
select pg_temp.como('3'); insert into indices values ('pav', '2025-11-01', 412.357), ('pav', '2026-11-01', 446.752);
select pg_temp.como('d'); update obras set data_base = '2025-11-15';
-- fator = 446,752 ÷ 412,357 = 1,08341… → 1,0834; preço = R$ 1.083,40; 60 un = R$ 65.004,00
select pg_temp.confere(reajuste_fator((select id from o), 'pav', '2026-11-01') = 1.0834, 'fator = índice do mês ÷ índice da data-base, com 4 casas (1,0834)');
select pg_temp.confere((select valor = 65004 and valor_pi = 60000 and valor - valor_pi = 5004 from v_faturamento), 'medição: R$ 60.000 a preço inicial + R$ 5.004 de reajustamento');
select pg_temp.confere((resultado_mes((select id from o), '2026-11-01')->>'faturamento')::numeric = 65004, 'o RD passa a usar o faturamento reajustado');
select pg_temp.como('3'); select pg_temp.confere((select valor = 65004 from fin_titulos() where origem = 'medicao'), 'o título a receber sai pelo valor reajustado');
select pg_temp.como('e');
select pg_temp.confere((select (j->>'aplica')::boolean and (j->'fatores'->>'pav')::numeric = 1.0834 and jsonb_array_length(j->'faltando') = 0 from (select reajuste_info((select id from o), '2026-11-01') j) x), 'a tela recebe os fatores do mês');
select pg_temp.confere((select jsonb_array_length(j->'faltando') = 1 and (j->'fatores'->>'pav')::numeric = 1 from (select reajuste_info((select id from o), '2026-12-01') j) x), 'mês sem índice cadastrado: fator 1 e aviso do índice que falta');
-- arredondamento: preço reajustado com 2 casas e total do item truncado
reset role; set session_replication_role = replica; update contrato_itens set preco_unit = 12.345; set session_replication_role = origin; select pg_temp.como('d');
select pg_temp.confere((select valor = trunc(60 * round(12.345 * 1.0834, 2), 2) and valor = 802.20 from v_faturamento), 'preço reajustado arredondado a 2 casas (13,37) e total truncado (802,20)');
reset role; set session_replication_role = replica; update contrato_itens set preco_unit = 1000; set session_replication_role = origin; select pg_temp.como('d'); update obras set reajuste_inicio = '2026-12-01';
select pg_temp.confere((select valor = 60000 from v_faturamento), 'reajuste só a partir do mês configurado: novembro volta ao preço inicial');
update obras set reajuste_inicio = null, desagio_pct = 10;
select pg_temp.confere((select valor = 58503.60 and valor_pi = 54000 from v_faturamento), 'deságio do contrato aplicado sobre o valor reajustado');
update obras set desagio_pct = 0;
-- índice usado em mês fechado: só o diretor altera
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from o), '2026-11-01', servico, cc, 'Desvio conferido com a produção do mês' from rd_pendencias((select id from o), '2026-11-01'); insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');
select pg_temp.como('3'); select pg_temp.deve_falhar('update indices set valor = 500 where mes = ''2026-11-01''', 'financeiro alterar índice de mês fechado');
select pg_temp.deve_falhar('update indices set valor = 500 where mes = ''2025-11-01''', 'financeiro alterar o índice da data-base com mês fechado');
insert into indices values ('pav', '2026-12-01', 449.1); select pg_temp.confere(true, 'financeiro cadastra o índice de mês ainda aberto');
select pg_temp.como('d'); update indices set valor = 446.8 where mes = '2026-11-01';
select pg_temp.confere((select usuario_nome = 'diretor@teste' and antes->>'valor' = '446.752' from auditoria where tabela = 'indices' and acao = 'UPDATE' order by id desc limit 1), 'alteração do diretor fica na auditoria com o valor anterior');
-- mês de referência do reajuste no planejamento: o último índice lançado até janeiro do ano do plano
select pg_temp.confere(reajuste_mes_ref('pav', '2027-01-01') = '2026-12-01' and reajuste_mes_ref('pav', '2026-11-15') = '2026-11-01' and reajuste_mes_ref('grupo sem índice', '2027-01-01') = '2027-01-01',
  'sem o índice de janeiro lançado, o plano usa o último índice disponível (e não o preço inicial)');
select set_config('role', 'anon', false), set_config('request.jwt.claim.sub', '', false);
select pg_temp.deve_falhar('select reajuste_fator(gen_random_uuid(), ''pav'', ''2026-11-01'')', 'visitante sem login chamar a função de reajuste');
reset role;
select 'ACEITE REAJUSTE: TODOS OS TESTES PASSARAM' as resultado;
