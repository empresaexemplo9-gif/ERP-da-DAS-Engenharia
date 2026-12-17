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
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000002','adm@teste'),('00000000-0000-0000-0000-000000000001','dp@teste') on conflict do nothing;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
reset role;
create temp table k as select (select id from equipes limit 1) eq, (select data from ponto_dias where almoco order by data limit 1) dia,
  (select count(*)::int from ponto_dias where almoco and data = (select data from ponto_dias where almoco order by data limit 1)) alm,
  (select sum(he50 + he100) from ponto_dias where tipo in ('T','DT') and extract(year from data) = 2026) he, (select sum(he50_acima + he100_acima) from ponto_dias where extract(year from data) = 2026) ac;
grant select on k to authenticated;
select pg_temp.confere((select alm > 0 from k), 'cenário tem almoço marcado no ponto');

-- 1. horas extras e acima do limite por equipe e mês
select pg_temp.como('e');
select pg_temp.confere((select sum(horas_extras) = (select he from k) and sum(horas_acima) = (select ac from k) and count(distinct mes) >= 1 and bool_and(equipe is not null) from he_acima_mensal(array[(select id from o)], 2026)), 'horas extras e acima do limite por equipe e mês fecham com o ponto');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from he_acima_mensal(array[(select id from o)], 2026)), 'financeiro não vê o relatório de horas extras');

-- 2. marmitas por equipe × ponto
select pg_temp.como('2');
insert into alim_marmitas (obra_id, equipe_id, data, almoco) select (select id from o), eq, dia, alm + 2 from k;
select pg_temp.confere((select marmitas = (select alm + 2 from k) and marcadas = (select alm from k) and diferenca = 2 from alim_marmitas_conf((select id from o), (select dia from k), (select dia from k)) where refeicao = 'almoco'), 'conferência mostra 2 marmitas a mais que as refeições marcadas no ponto');
select pg_temp.deve_falhar('insert into alim_marmitas (obra_id, equipe_id, data, almoco) values ((select id from o), gen_random_uuid(), ''2026-12-01'', 1)', 'marmita para equipe inexistente');
select pg_temp.como('c'); select pg_temp.deve_falhar('insert into alim_marmitas (obra_id, equipe_id, data, almoco) select (select id from o), eq, dia + 1, 1 from k', 'controller lançar marmitas');

-- 3. lista nominal sem dados pessoais
select pg_temp.confere((select count(*) > 0 and bool_and(nome is not null and chapa is not null) from alim_lista((select id from o), (select dia from k))), 'controller recebe a lista nominal (chapa, nome, função) para a conferência');
select pg_temp.confere((select count(*) = 0 from colaboradores), 'sem enxergar o cadastro de pessoal');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from alim_lista((select id from o), (select dia from k))), 'financeiro não recebe a lista');

-- 4. justificativa do engenheiro para ajuste pós-fechamento
select pg_temp.como('e'); insert into fechamento_ajuste_just (obra_id, competencia, texto) select id, '2026-11-01', 'DGP de 2 h não digitadas em novembro' from o;
select pg_temp.confere((select por = 'Eng Teste' from fechamento_ajuste_just), 'engenheiro justifica o ajuste, com nome e data');
select pg_temp.como('c'); select pg_temp.deve_falhar('insert into fechamento_ajuste_just (obra_id, competencia, texto) select id, ''2026-11-01'', ''x'' from o', 'controller justificar ajuste');
reset role;
select 'ACEITE PONTO E ALIMENTAÇÃO (COMPLEMENTOS 3): TODOS OS TESTES PASSARAM' as resultado;
