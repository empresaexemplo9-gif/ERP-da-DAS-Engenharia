-- Teste de aceite: folha fechada do mês por rubrica para a contabilidade e taxa de ligante fora da tolerância no painel (migração 0147).
\i tests/aceite_pessoal.sql
reset role;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000003','fin@teste') on conflict do nothing;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Financeiro Teste', array(select id from obras));
create temp table ob as select id from obras where codigo = 'DEMO-001'; grant select on ob to authenticated;


-- 3. folha por rubrica para a contabilidade (folha de dezembro fechada no cenário de pessoal)
select pg_temp.como('3');
select pg_temp.confere((select count(*) > 0 and count(*) filter (where grupo = 'Proventos') > 0 and count(*) filter (where grupo = 'Encargos da empresa') > 0 from ctb_apoio_folha('2026-12-01')), 'financeiro recebe a folha do mês por rubrica');
reset role;
create temp table tot as select sum(bruto) bruto, sum(liquido) liquido, sum(custo_total) custo, sum(fgts) fgts, sum(v_salario) sal from folha_itens i
  where i.competencia = '2026-12-01' and exists (select 1 from ponto_periodos pp where pp.obra_id = i.obra_id and pp.competencia = i.competencia and pp.status = 'folha_fechada');
grant select on tot to authenticated;
select pg_temp.como('3');
select pg_temp.confere((select bruto > 0 from tot), 'cenário: há folha fechada em dezembro');
select pg_temp.confere((select (select valor from ctb_apoio_folha('2026-12-01') where rubrica = '1 · Bruto') = round(t.bruto, 2) and (select valor from ctb_apoio_folha('2026-12-01') where rubrica = '2 · Líquido a pagar') = round(t.liquido, 2)
  and (select valor from ctb_apoio_folha('2026-12-01') where rubrica = '3 · Custo total (bruto + encargos)') = round(t.custo, 2) from tot t), 'bruto, líquido e custo total batem com a folha fechada');
select pg_temp.confere((select (select valor from ctb_apoio_folha('2026-12-01') where rubrica like '0001 · %') = round(t.sal, 2) and (select valor from ctb_apoio_folha('2026-12-01') where rubrica = 'FGTS') = round(t.fgts, 2) from tot t), 'salários (pela rubrica cadastrada) e FGTS batem com a folha');
select pg_temp.confere((select sum(valor) filter (where grupo = 'Proventos') = (select round(bruto, 2) from tot) from ctb_apoio_folha('2026-12-01')), 'a soma dos proventos fecha com o bruto');
select pg_temp.confere((select count(*) = 0 from ctb_apoio_folha('2026-10-01')), 'mês sem folha fechada não traz linhas');
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 0 from ctb_apoio_folha('2026-12-01')), 'engenheiro não recebe o relatório de folha da contabilidade');

-- 4. taxa de ligante fora da tolerância nas pendências do painel
select pg_temp.como('c');
select pg_temp.confere((select (rel_painel((select id from ob), '2026-12-01', '2026-12-31')->'pendencias') ? 'taxas_fora'), 'o painel traz a contagem de taxas de ligante fora da tolerância');

reset role;
\echo ACEITE FOLHA POR RUBRICA E TAXA DE LIGANTE: TODOS OS TESTES PASSARAM
