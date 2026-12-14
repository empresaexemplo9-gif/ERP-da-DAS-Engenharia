-- Teste de aceite: prorrogação do horário noturno (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
update folha_parametros set exemplo = false where ano = 2026;
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create function pg_temp.turno(p_chapa text, p_dia date, p_ent time, p_sai time, p_int int default 60) returns table (trab numeric, noturnas numeric, prorr numeric) language sql as $$
  update ponto_dias set tipo = 'T', entrada = p_ent, saida = p_sai, intervalo_min = p_int where data = p_dia and colaborador_id = (select id from ids where chapa = p_chapa)
  returning horas_trab, h_noturnas, h_not_prorr $$;

select pg_temp.como('1');
select pg_temp.confere((select (trab, noturnas, prorr) = (9, 9, 2) from pg_temp.turno('EX-01', '2026-12-07', '22:00', '07:00', 0)), 'turno 22h–07h: 7 h na janela + 2 h de prorrogação = 9 h noturnas');
select pg_temp.confere((select (trab, noturnas, prorr) = (8, 8, 1) from pg_temp.turno('EX-01', '2026-12-08', '21:00', '07:00', 120)), 'intervalo: as horas noturnas nunca passam das trabalhadas (10 h de relógio, 8 h trabalhadas)');
select pg_temp.confere((select (noturnas, prorr) = (6, 0) from pg_temp.turno('EX-01', '2026-12-09', '19:00', '04:00')), 'turno que termina dentro da janela não tem prorrogação');
select pg_temp.confere((select (noturnas, prorr) = (6, 0) from pg_temp.turno('EX-01', '2026-12-10', '23:00', '07:00', 0)), 'regra "integral": quem entrou depois do início da janela (23h) não recebe sobre a prorrogação');
select pg_temp.confere((select (noturnas, prorr) = (0, 0) from pg_temp.turno('EX-01', '2026-12-11', '07:00', '16:00')), 'turno diurno continua sem hora noturna');
update ponto_config set noturno_prorroga = 'mista' where obra_id = (select id from o);
select pg_temp.confere((select (noturnas, prorr) = (8, 2) from pg_temp.turno('EX-01', '2026-12-10', '23:00', '07:00', 0)), 'regra "mista": 23h–07h recebe 6 h + 2 h de prorrogação');
select pg_temp.confere((select (noturnas, prorr) = (0, 0) from pg_temp.turno('EX-01', '2026-12-11', '05:00', '14:00')), 'entrar exatamente no fim da janela não é prorrogação');
update ponto_config set noturno_prorroga = 'nao' where obra_id = (select id from o);
select pg_temp.confere((select (noturnas, prorr) = (7, 0) from pg_temp.turno('EX-01', '2026-12-07', '22:00', '07:00', 0)), 'obra sem prorrogação: só as 7 h da janela');
update ponto_config set noturno_prorroga = 'integral' where obra_id = (select id from o);
select pg_temp.confere((select (noturnas, prorr) = (9, 2) from pg_temp.turno('EX-01', '2026-12-07', '22:00', '07:00', 0)), 'voltar para "integral" recalcula ao regravar o dia');
-- folha: adicional sobre janela + prorrogação
reset role; select set_config('request.jwt.claim.sub','',false);
update ponto_dias set tipo = 'T', entrada = '07:00', saida = '16:00', intervalo_min = 60 where colaborador_id = (select id from ids where chapa = 'EX-01') and data in ('2026-12-08','2026-12-09','2026-12-10','2026-12-11');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select c.obra_id, c.id, d::date, case when extract(dow from d) = 0 then 'D' else 'T' end, case when extract(dow from d) = 0 then null else '07:00'::time end, case when extract(dow from d) = 0 then null else '16:00'::time end
  from ids c, generate_series('2026-12-13'::date, current_date, '1 day') d where not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date);
insert into ponto_periodos (obra_id, competencia, status) select id, '2026-12-01', 'aprovado' from o;
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select noturno_h = 9 and v_noturno = round(9 * 60 / 52.5 * 10 * 0.20, 2) from folha_itens where colaborador_id = (select id from ids where chapa = 'EX-01')),
  'folha paga o adicional sobre as 9 h (janela + prorrogação), com hora reduzida: R$ 20,57');
\echo ACEITE PRORROGAÇÃO DO HORÁRIO NOTURNO: TODOS OS TESTES PASSARAM
