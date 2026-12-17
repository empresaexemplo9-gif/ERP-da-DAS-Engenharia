-- Teste de aceite: horas acima do limite pagas ou levadas ao banco de horas (parte do cenário de pessoal, DEMO-001).
create or replace function pg_temp.msg3(q text) returns text language plpgsql as $$ begin execute q; return $r$sem erro$r$; exception when others then return sqlerrm; end $$;
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_dsr.sql
\o
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table antes as select chapa, he50_h, he100_h, acima_h, liquido from f; grant select on antes to authenticated;
select pg_temp.confere((select sum(acima_h) > 0 from antes), 'o cenário tem horas acima do limite');
select pg_temp.como('1');
select pg_temp.confere((select pg_temp.msg3('select ponto_acima_definir((select id from o), ''2026-12-01'', ''banco'', '' '')') like 'Informe o motivo%'), 'tratamento sem motivo é recusado');
select ponto_acima_definir((select id from o), '2026-12-01', 'banco', 'Acordo de banco de horas da obra');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.he50_h + f.he100_h = a.he50_h + a.he100_h - a.acima_h and f.acima_banco_h = a.acima_h and (a.acima_h = 0 or f.liquido < a.liquido)) from f join antes a using (chapa)),
  'no banco de horas, as horas acima do limite saem das extras pagas, ficam registradas e o líquido diminui');
select ponto_acima_definir((select id from o), '2026-12-01', 'pagar', 'Volta ao padrão');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.he50_h = a.he50_h and f.he100_h = a.he100_h and f.acima_banco_h = 0 and f.liquido = a.liquido) from f join antes a using (chapa)), 'de volta a "pagar", a folha é a mesma de antes');
-- premiação: as horas acima do limite saem das horas extras (e do DSR) e entram como gratificação pelo mesmo valor
create temp table pg as select chapa, v_dsr, v_gratificacao, v_he50, v_he100 from f; grant select on pg to authenticated;
select ponto_acima_definir((select id from o), '2026-12-01', 'premiacao', 'Decisão da diretoria: prêmio por produção');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.he50_h + f.he100_h = a.he50_h + a.he100_h - a.acima_h and f.acima_banco_h = 0) from f join antes a using (chapa)), 'premiação: horas acima do limite saem das horas extras, sem ir para o banco');
select pg_temp.confere((select bool_and(f.v_gratificacao = pg.v_gratificacao + f.v_acima_premio and round(f.v_acima_premio, 2) = round((pg.v_he50 + pg.v_he100) - (f.v_he50 + f.v_he100), 2)) and sum(f.v_acima_premio) > 0 and bool_and(f.v_dsr <= pg.v_dsr) from f join pg using (chapa)),
  'o valor das horas acima do limite entra na gratificação, igual ao que saiu das horas extras, e o DSR não cresce');
select pg_temp.confere((select pg_temp.msg3('select ponto_acima_definir((select id from o), ''2026-12-01'', ''outra'', ''x'')') like 'Tratamento inválido%'), 'tratamento desconhecido é recusado');
select ponto_acima_definir((select id from o), '2026-12-01', 'pagar', 'Volta ao padrão');
select folha_calcular((select id from o), '2026-12-01');
-- percentual da hora extra e incidências das rubricas configuráveis
create temp table b0 as select chapa, v_he50, v_he100, v_dsr, inss, fgts, he50_h, bruto from f; grant select on b0 to authenticated;
select pg_temp.confere((select sum(v_he50) > 0 from b0), 'cenário tem hora extra a 50%');
select pg_temp.como('d'); update ponto_config set he_pct_normal = 60 where obra_id = (select id from o);
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(abs(f.v_he50 - b0.v_he50 * 1.6 / 1.5) <= 0.02 and f.v_he100 = b0.v_he100) from f join b0 using (chapa)), 'hora extra de dia útil a 60% pela configuração da obra; a de folga não muda');
select pg_temp.como('d'); update ponto_config set he_pct_normal = 50 where obra_id = (select id from o);
update folha_rubricas set inc_fgts = false, inc_dsr = false where chave = 'he50';
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.v_he50 = b0.v_he50 and f.v_dsr <= b0.v_dsr and (b0.v_he50 = 0 or (f.fgts < b0.fgts and f.v_dsr < b0.v_dsr))) from f join b0 using (chapa)), 'rubrica sem incidência de FGTS e de DSR tira a hora extra a 50% dessas bases');
select pg_temp.como('d'); update folha_rubricas set inc_fgts = true, inc_dsr = true where chave = 'he50';
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.fgts = b0.fgts and f.v_dsr = b0.v_dsr and f.bruto = b0.bruto) from f join b0 using (chapa)), 'de volta ao padrão, a folha é a mesma');
-- limite próprio para folga trabalhada (DT)
reset role; select set_config('request.jwt.claim.sub','',false);
update ponto_config set limite_he_folga = 4, limite_he_dt = null where obra_id = (select id from o);
create temp table dd as select id from ponto_dias where tipo = 'D' limit 1;
update ponto_dias set tipo = 'DT', entrada = '07:00', saida = '13:00', intervalo_min = 0 where id = (select id from dd);
select pg_temp.confere((select he100 = 6 and he100_acima = 2 from ponto_dias where id = (select id from dd)), 'folga trabalhada sem limite próprio usa o de domingo e feriado (6 h, 2 h acima de 4)');
update ponto_config set limite_he_dt = 1 where obra_id = (select id from o);
update ponto_dias set saida = '13:00' where id = (select id from dd);
select pg_temp.confere((select he100 = 6 and he100_acima = 5 from ponto_dias where id = (select id from dd)), 'com limite próprio de 1 h para a folga trabalhada, 5 h ficam acima do limite');
\echo ACEITE HORAS ACIMA NO BANCO: PASSOU
