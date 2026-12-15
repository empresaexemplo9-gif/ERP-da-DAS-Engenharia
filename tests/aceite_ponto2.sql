-- Teste de aceite: ponto, complementos (quatro marcações, carga por dia da semana, escala 12x36) · DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras where codigo = 'DEMO-001'));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
delete from ponto_dias where data >= '2026-12-05';
delete from ponto_dias where data >= '2026-12-07';
select pg_temp.como('2');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida, int_saida, int_volta) select obra_id, id, '2026-12-07', 'T', '07:00', '17:00', '11:00', '12:30' from ids where chapa = 'EX-01';
select pg_temp.confere((select intervalo_min = 90 and horas_trab = 8.5 and he50 = 0.5 from ponto_dias where data = '2026-12-07'), 'quatro marcações: intervalo de 11:00 a 12:30 calculado (90 min), 8,5 h trabalhadas');
select pg_temp.deve_falhar('insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida, int_saida) select obra_id, id, ''2026-12-08'', ''T'', ''07:00'', ''16:00'', ''11:00'' from ids where chapa = ''EX-01''', 'saída do intervalo sem a volta');
select pg_temp.como('1'); update ponto_config set carga_dias = '{0,8,8,8,8,9,4}';
select pg_temp.como('2');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, '2026-12-11', 'T', '07:00', '17:00' from ids where chapa = 'EX-01';
select pg_temp.confere((select horas_trab = 9 and he50 = 0 from ponto_dias where data = '2026-12-11'), 'carga por dia da semana: sexta de 9 h não gera hora extra');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, '2026-12-10', 'T', '07:00', '17:00' from ids where chapa = 'EX-01';
select pg_temp.confere((select he50 = 1 from ponto_dias where data = '2026-12-10'), 'quinta segue com 8 h: 1 h extra');
-- vigilância em escala 12x36
reset role; insert into equipes (id, obra_id, nome, escala) select 'e0000000-0000-0000-0000-000000000036', id, 'Vigilância (exemplo)', '12x36' from o;
update colaboradores set equipe_id = 'e0000000-0000-0000-0000-000000000036' where chapa = 'EX-02';
select pg_temp.como('2');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida, intervalo_min) select obra_id, id, '2026-12-13', 'T', '19:00', '07:00', 0 from ids where chapa = 'EX-02';
select pg_temp.confere((select horas_trab = 12 and he50 = 0 and he100 = 0 and h_noturnas > 0 from ponto_dias where data = '2026-12-13'), '12x36: plantão de 12 h no domingo sem hora extra, com adicional noturno');
insert into ponto_dias (obra_id, colaborador_id, data, tipo) select obra_id, id, '2026-12-14', 'D' from ids where chapa = 'EX-02';
select pg_temp.confere((select count(*) = 1 from ponto_dias where data = '2026-12-14' and tipo = 'D'), '12x36: descanso lançado em dia útil');
insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, subtipo, valor, memoria) select obra_id, id, '2026-12-01', 'reembolso', 'passagem', 50, 'Passagem de ida' from ids where chapa = 'EX-01';
select pg_temp.confere((select subtipo = 'passagem' from ponto_extras where memoria = 'Passagem de ida'), 'reembolso com subtipo (passagem × alimentação)');
\echo ACEITE PONTO COMPLEMENTOS: TODOS OS TESTES PASSARAM
