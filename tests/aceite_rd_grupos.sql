\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('c');
select pg_temp.confere((select sum(realizado) = (select sum(valor) from v_custos where obra_id = (select id from o) and competencia = '2026-11-01') from rd_grupos((select id from o), '2026-11-01')), 'o realizado por grupo soma o custo lançado do mês');
select pg_temp.confere((select projetado1 = 28800 and projetado2 = 19200 and realizado = 19200 and diferenca = 0 from rd_grupos((select id from o), '2026-11-01') where servico = 'SER.PAV' and grupo = 'Equipamentos'),
  'pavimentação · equipamentos: Projetado I R$ 28.800, Projetado II R$ 19.200 (80 de 120 unidades), realizado R$ 19.200');
select pg_temp.confere((select count(distinct grupo) >= 3 and bool_and(diferenca = realizado - projetado2) from rd_grupos((select id from o), '2026-11-01') where servico = 'SER.PAV'), 'pavimentação aberta em pessoal, equipamentos e materiais; diferença = realizado − Projetado II');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from rd_grupos((select id from o), '2026-11-01')), 'financeiro não vê o RD por grupo');
-- RD no servidor: mês, ano e consolidado
select pg_temp.como('c');
select pg_temp.confere((select sum(realizado) filter (where cc not in ('CC0028','CC0030')) = (select sum(valor) from v_custos where obra_id = (select id from o) and competencia = '2026-11-01') from rd_mes((select id from o), '2026-11-01')), 'RD do mês: realizado igual ao custo lançado (fora adm. central e impostos calculados)');
select pg_temp.confere((select (select sum(projetado1) from rd_mes((select id from o), '2026-11-01') where cc not in ('CC0028','CC0030')) = (select sum(projetado1) from rd_grupos((select id from o), '2026-11-01'))
  and (select sum(projetado2) from rd_mes((select id from o), '2026-11-01') where cc not in ('CC0028','CC0030')) = (select sum(projetado2) from rd_grupos((select id from o), '2026-11-01'))
  and (select sum(realizado) from rd_mes((select id from o), '2026-11-01') where cc not in ('CC0028','CC0030')) = (select sum(realizado) from rd_grupos((select id from o), '2026-11-01'))), 'RD por serviço e CC fecha com o RD por grupo em realizado, Projetado I e II (fora adm. central e impostos)');
select pg_temp.confere((select realizado = 2100 and projetado1 = 4200 and projetado2 = 2800 from rd_mes((select id from o), '2026-11-01') where cc = 'CC0028'), 'adm. central: 3,5% sobre o faturamento real, o planejado em 30 dias e o planejado pela produção real');
select pg_temp.confere((select sum(realizado) filter (where mes = 11) = (select sum(realizado) from rd_mes((select id from o), '2026-11-01')) and count(distinct mes) filter (where servico is not null) = 12
  and sum(faturamento) = (select sum(valor) from v_faturamento where obra_id = (select id from o)) from rd_linhas(array[(select id from o)], 2026)), 'RD do ano: 12 meses, novembro igual ao RD mensal e faturamento das medições');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from rd_linhas(array[(select id from o)], 2026)), 'financeiro não vê o RD do ano');
-- produção × físico planejado
select pg_temp.como('c');
select pg_temp.confere((select previsto = 60 and realizado = 80 and dias = 16 and producao_dia_plano = 5 and qtd_plano = 100 from producao_fisico((select id from o), 2026) where servico = 'SER.PAV' and mes = 11)
  and (select previsto = 40 and realizado = 0 from producao_fisico((select id from o), 2026) where servico = 'SER.PAV' and mes = 12), 'produção × físico: novembro previsto 60, realizado 80 em 16 dias; dezembro previsto 40');
select pg_temp.deve_falhar('insert into producao_justificativas (obra_id, competencia, servico, texto) select id, ''2026-12-01'', ''SER.PAV'', ''x'' from o', 'controller justificar desvio de produção');
select pg_temp.como('d'); insert into producao_justificativas (obra_id, competencia, servico, texto) select id, '2026-12-01', 'SER.PAV', 'Chuva na primeira quinzena' from o;
select pg_temp.confere((select count(*) = 1 and bool_and(por is not null) from producao_justificativas), 'justificativa do desvio de produção registrada com autor');
\echo ACEITE RD POR GRUPO: TODOS OS TESTES PASSARAM
