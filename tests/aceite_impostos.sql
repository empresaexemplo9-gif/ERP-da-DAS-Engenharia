-- Teste de aceite do módulo de impostos sobre a obra fictícia DEMO-001 (faturamento de novembro: R$ 60.000).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
create temp table o as select id from obras; grant select on o to authenticated;

select pg_temp.confere(imposto_pct((select id from o), '2026-11-01') = 0 and (select count(*) = 0 from imp_apuracao((select id from o), '2026-11-01')),
  'sem município configurado, a obra continua no percentual do planejamento (0%)');
select pg_temp.como('c'); select pg_temp.deve_falhar('insert into imp_municipios (obra_id, municipio, iss_aliquota) select id, ''X'', 5 from o', 'controller configurar imposto');

-- dois municípios: A com 60% do faturamento, ISS de 5% e dedução de 40% de materiais; B com 40%, ISS de 3%, sem dedução
select pg_temp.como('3');
insert into imp_municipios (obra_id, municipio, iss_aliquota, deducao_materiais_pct, participacao_pct) select id, 'Município A', 5, 40, 60 from o;
insert into imp_municipios (obra_id, municipio, iss_aliquota, deducao_materiais_pct, participacao_pct) select id, 'Município B', 3, 0, 40 from o;
-- efetiva = 0,6×5%×0,6 + 0,4×3% + 6,73% = 1,8% + 1,2% + 6,73% = 9,73%
select pg_temp.confere(imposto_pct((select id from o), '2026-11-01') = 9.73, 'alíquota efetiva = ISS de cada município (com dedução de materiais) + federais da obra = 9,73%');
select pg_temp.confere((select base = 21600 and devido = 1080 and vencimento = '2026-12-10' from imp_apuracao((select id from o), '2026-11-01') where tributo = 'ISSQN · Município A')
  and (select base = 24000 and devido = 720 from imp_apuracao((select id from o), '2026-11-01') where tributo = 'ISSQN · Município B')
  and (select devido = 4038 and vencimento = '2026-12-25' from imp_apuracao((select id from o), '2026-11-01') where tributo like 'Tributos federais%'), 'apuração de novembro por tributo, com base, valor e vencimento');
select pg_temp.confere((select sum(devido) = 5838 from imp_apuracao((select id from o), '2026-11-01')), 'total devido = 9,73% de R$ 60.000 = R$ 5.838');

-- o RD e o contábil passam a usar a alíquota do módulo
select pg_temp.como('d');
select pg_temp.confere((resultado_mes((select id from o), '2026-11-01')->>'impostos')::numeric = 5838 and (resultado_mes((select id from o), '2026-11-01')->>'custo')::numeric = 67000 + 5838,
  'RD de novembro passa a incluir R$ 5.838 de impostos sobre o faturamento');
select pg_temp.como('3');
select pg_temp.confere((select valor = 5838 and debito = '3.2.01' and credito = '2.1.03' from ctb_lancamentos('2026-12-01', '2026-12-31') where evento = 'Impostos sobre o faturamento'), 'contábil lança os impostos pela alíquota do módulo, na data da NF');

-- retenções sugeridas e efeito na apuração
insert into imp_retencoes (tributo, aliquota) values ('iss', 5), ('ir', 1.5), ('pcc', 4.65);
insert into imp_retencoes (cliente, tributo, aliquota, base_pct) values ('Cliente de exemplo', 'inss', 11, 50);
select pg_temp.confere((select (j->>'iss')::numeric = 3000 and (j->>'ir')::numeric = 900 and (j->>'pcc')::numeric = 2790 and (j->>'inss')::numeric = 3300
  from (select imp_retencoes_sugeridas((select id from medicoes)) j) x), 'retenções sugeridas pela alíquota do cliente (INSS de 11% sobre 50% da NF)');
insert into medicao_nf (medicao_id, iss_ret, ir_ret, pcc_ret) select id, 3000, 900, 2790 from medicoes;
select pg_temp.confere((select retido = 1080 and a_recolher = 0 from imp_apuracao((select id from o), '2026-11-01') where tributo = 'ISSQN · Município A')
  and (select retido = 720 and a_recolher = 0 from imp_apuracao((select id from o), '2026-11-01') where tributo = 'ISSQN · Município B')
  and (select retido = 3690 and a_recolher = 348 from imp_apuracao((select id from o), '2026-11-01') where tributo like 'Tributos federais%'), 'o que foi retido na NF abate o imposto a recolher');

-- guias em contas a pagar, sem duplicar
select pg_temp.confere(imp_gerar_guias((select id from o), '2026-11-01') = 1, 'gera guia só do que resta a recolher');
select pg_temp.confere((select valor = 348 and vencimento = '2026-12-25' and situacao = 'aberto' from fin_titulos() where origem = 'avulso'), 'guia entra em contas a pagar com valor e vencimento');
select pg_temp.confere(imp_gerar_guias((select id from o), '2026-11-01') = 0, 'gerar de novo não duplica a guia');

-- vigência: nova alíquota federal a partir de 2027 não altera 2026
update imp_federais set vigencia_fim = '2026-12-31' where tipo_obra = 'obra';
insert into imp_federais (tipo_obra, descricao, aliquota, vigencia_ini) values ('obra', 'CBS + IBS (transição)', 9, '2027-01-01');
select pg_temp.confere(imposto_pct((select id from o), '2026-11-01') = 9.73 and imposto_pct((select id from o), '2027-02-01') = 12, 'mudança de alíquota com vigência não altera os meses anteriores');
reset role;
select 'ACEITE IMPOSTOS: TODOS OS TESTES PASSARAM' as resultado;
