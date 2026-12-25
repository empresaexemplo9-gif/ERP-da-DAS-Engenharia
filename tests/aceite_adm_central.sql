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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.confere(adm_central_pct((select id from o), '2026-11-01') = 3.5 and (resultado_mes((select id from o), '2026-11-01')->>'adm_central')::numeric = 2100, 'sem taxa cadastrada vale a do planejamento aprovado (3,5% de R$ 60.000 = R$ 2.100)');
select pg_temp.como('e'); select pg_temp.deve_falhar('insert into adm_central_taxas (pct, vigencia_ini) values (5, ''2026-11-01'')', 'engenheiro mudar a taxa de administração central');
select pg_temp.como('d');
insert into adm_central_taxas (pct, vigencia_ini) values (4, '2026-11-01');
insert into adm_central_taxas (obra_id, pct, vigencia_ini, vigencia_fim) values ((select id from o), 5, '2026-11-01', '2026-11-30');
select pg_temp.confere(adm_central_pct((select id from o), '2026-11-15') = 5 and adm_central_pct((select id from o), '2026-12-01') = 4 and adm_central_pct((select id from o), '2026-10-01') = 3.5,
  'taxa da obra prevalece na sua vigência (5%); depois vale a geral (4%); antes, a do planejamento (3,5%)');
select pg_temp.confere((resultado_mes((select id from o), '2026-11-01')->>'adm_central')::numeric = 3000, 'o resultado de novembro passa a usar a taxa vigente (5% = R$ 3.000)');
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from o), '2026-11-01', servico, cc, 'Desvio conferido' from rd_pendencias((select id from o), '2026-11-01');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');
select pg_temp.deve_falhar('update adm_central_taxas set pct = 9 where obra_id is not null', 'mudar a taxa de um mês já fechado');
select pg_temp.deve_falhar('insert into adm_central_taxas (pct, vigencia_ini) values (9, ''2026-10-15'')', 'criar taxa com vigência que alcança mês fechado');
insert into adm_central_taxas (obra_id, pct, vigencia_ini) values ((select id from o), 6, '2026-12-01');
select pg_temp.confere(adm_central_pct((select id from o), '2026-12-10') = 6, 'nova taxa a partir do primeiro mês em aberto é aceita');
\echo ACEITE ADM CENTRAL COM VIGÊNCIA: TODOS OS TESTES PASSARAM
