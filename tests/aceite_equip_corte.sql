\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.confere((select ini = '2026-11-01' and fim = '2026-11-30' from equip_periodo((select id from o), '2026-11-01')), 'dia de corte 1: período = mês civil');
update obras set equip_dia_corte = 21 where codigo = 'DEMO-001';
select pg_temp.confere((select ini = '2026-10-21' and fim = '2026-11-20' from equip_periodo((select id from o), '2026-11-01')), 'dia de corte 21: novembro vai de 21/10 a 20/11');
create temp table h as select sum(horas_trab) filter (where data <= '2026-11-20') a, sum(horas_trab) filter (where data > '2026-11-20') b from equip_apontamentos; grant select on h to authenticated;
select pg_temp.como('a');
select equip_fechar_medicao((select id from o), '2026-11-01');
reset role;
select pg_temp.confere((select sum(valor) = (select a from h) * 150 and bool_and(data = '2026-11-30') from lancamentos_custo where ref = 'MED-EQ 11/2026'), 'custo de novembro só com as horas até o dia 20, lançado no fim do mês');
select pg_temp.como('a'); select equip_fechar_medicao((select id from o), '2026-12-01');
reset role;
select pg_temp.confere((select sum(valor) = (select b from h) * 150 from lancamentos_custo where ref = 'MED-EQ 12/2026'), 'as horas de 21 a 30/11 entram na medição de dezembro');
-- leitura do checklist de entrada como limite
select pg_temp.como('a');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, medidor_ini, medidor_fim) select obra_id, id, ''2026-12-02'', ''SER.PAV'', 8, 4000, 4008 from equipamentos where codigo = ''EQ-DEMO''', 'leitura menor que a do checklist de entrada (4.512)');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, medidor_ini, medidor_fim, medidor_obs) select obra_id, id, '2026-12-02', 'SER.PAV', 8, 4000, 4008, 'Horímetro trocado em 01/12' from equipamentos where codigo = 'EQ-DEMO';
select pg_temp.confere((select count(*) = 1 from equip_apontamentos where data = '2026-12-02'), 'com justificativa na observação da leitura, o apontamento é aceito');
\echo ACEITE CORTE E MEDIDOR: TODOS OS TESTES PASSARAM
