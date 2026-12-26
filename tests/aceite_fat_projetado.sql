-- Teste de aceite: faturamento projetado no fluxo de caixa (obra fictícia DEMO-001).
-- O planejamento aprovado de 2026 prevê R$ 100.000 de faturamento: 60% em novembro e 40% em dezembro.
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
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id, prazo_recebimento_dias prazo from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
-- o teste precisa valer em qualquer mês: o plano passa a distribuir o faturamento no mês atual (40%) e no seguinte (25%)
create temp table c as select date_trunc('month', current_date)::date m0, (date_trunc('month', current_date) + interval '1 month')::date m1, (date_trunc('month', current_date) + interval '2 months')::date m2; grant select on c to authenticated;
set session_replication_role = replica;   -- o plano aprovado é congelado; o cenário é montado sem as travas
delete from medicoes where competencia >= (select m0 from c);
insert into planejamentos (id, obra_id, ano, versao, status) select '99999999-9999-9999-9999-999999999999', (select id from o), extract(year from m1)::int, 9, 'aprovado' from c where extract(year from m1) <> extract(year from m0);
insert into plan_servicos (id, plan_id, servico, faturamento) select '99999999-9999-9999-9999-99999999999a', '99999999-9999-9999-9999-999999999999', 'SER.PAV', 100000 from planejamentos where id = '99999999-9999-9999-9999-999999999999';
-- o cenário de demonstração traz o plano aprovado de 2026: em outro ano, o plano é levado para o ano corrente (o teste vale em qualquer data)
update planejamentos set ano = extract(year from current_date)::int where obra_id = (select id from o)
  and not exists (select 1 from planejamentos p2 where p2.obra_id = (select id from o) and p2.status = 'aprovado' and p2.ano = extract(year from current_date)::int);
create temp table ps as select ps.id, p.ano from plan_servicos ps join planejamentos p on p.id = ps.plan_id where p.status = 'aprovado' and ps.servico = 'SER.PAV' and p.obra_id = (select id from o);
delete from plan_dist where plan_servico_id in (select id from ps);
insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat) select ps.id, extract(month from m0)::int, 0, 40 from ps, c where ps.ano = extract(year from m0)
  union all select ps.id, extract(month from m1)::int, 0, 25 from ps, c where ps.ano = extract(year from m1);

insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 0, current_date);
set session_replication_role = origin;
select pg_temp.como('3');
select pg_temp.deve_falhar('select * from fat_projetado()', 'chamar a rotina interna de projeção pela API');
select pg_temp.confere((select count(*) = 2 and bool_and(tipo = 'receber' and situacao = 'projetado' and documento = 'planejamento aprovado') from fin_titulos() where origem = 'projetado' and origem_id not like '%:nm'), 'sem medição lançada: mês atual e seguinte entram como faturamento projetado, pelo planejamento');
select pg_temp.confere((select valor = 40000 and vencimento = (select (m1 + 14) + (select prazo from o) from c) from fin_titulos() where origem = 'projetado' and origem_id like '%:' || (select m0 from c)), 'mês atual: 40% de R$ 100.000, recebimento no dia 15 do mês seguinte + prazo da obra');
select pg_temp.confere((select valor = 25000 from fin_titulos() where origem = 'projetado' and origem_id like '%:' || (select m1 from c)), 'mês seguinte: 25% de R$ 100.000');
select pg_temp.deve_falhar('select fin_baixar(''projetado'', (select origem_id from fin_titulos() where origem = ''projetado'' limit 1), current_date, ''44444444-4444-4444-4444-444444444444'', 10)', 'receber um faturamento que é só projeção');
-- projeção salva prevalece sobre o planejamento
reset role; select set_config('request.jwt.claim.sub','',false);
set session_replication_role = replica;
insert into projecoes (id, obra_id, ano, numero, status) select '99999999-9999-9999-9999-99999999999b', (select id from o), extract(year from m1)::int, 3, 'salva' from c;
insert into projecao_meses (projecao_id, mes, custo, faturamento, realizado) select '99999999-9999-9999-9999-99999999999b'::uuid, extract(month from m1)::int, 0, 31000, false from c
  union all select '99999999-9999-9999-9999-99999999999b'::uuid, extract(month from m2)::int, 0, 12000, false from c where extract(year from m2) = extract(year from m1);
set session_replication_role = origin;
select pg_temp.como('3');
select pg_temp.confere((select valor = 31000 and documento = 'projeção nº 3' from fin_titulos() where origem = 'projetado' and origem_id like '%:' || (select m1 from c)), 'projeção salva do ano prevalece sobre o planejamento (R$ 31.000)');
select pg_temp.deve_falhar('select fin_parcial(''projetado'', (select origem_id from fin_titulos() where origem = ''projetado'' limit 1), current_date, ''44444444-4444-4444-4444-444444444444'', 10)', 'recebimento parcial de projeção');
-- medição lançada no mês substitui a projeção
reset role; select set_config('request.jwt.claim.sub','',false);
insert into medicoes (obra_id, competencia, status) select (select id from o), m1, 'previa' from c;
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'projetado' and origem_id like '%:' || (select m1 from c)), 'com a prévia de medição lançada, a projeção do mês sai do fluxo');
reset role; select set_config('request.jwt.claim.sub','',false);
update obras set situacao = 'encerrada' where id = (select id from o);
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'projetado'), 'obra encerrada não projeta faturamento');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from fin_titulos()), 'controller continua sem acesso aos títulos do financeiro');
\echo ACEITE FATURAMENTO PROJETADO: TODOS OS TESTES PASSARAM
