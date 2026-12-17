-- Teste de aceite: desconto do DSR por falta injustificada (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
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
reset role; select set_config('request.jwt.claim.sub','',false);
update folha_parametros set exemplo = false where ano = 2026;
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
-- período de dezembro: 26/11 a 25/12. Natal (sexta, 25/12) é feriado nacional do cadastro.
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select c.obra_id, c.id, d::date, case when extract(dow from d) = 0 or d::date = '2026-12-25' then 'D' else 'T' end,
         case when extract(dow from d) = 0 or d::date = '2026-12-25' then null else '07:00'::time end, case when extract(dow from d) = 0 or d::date = '2026-12-25' then null else '16:00'::time end
  from ids c, generate_series('2026-12-13'::date, '2026-12-25', '1 day') d where not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date);
-- EX-02 já tem falta na quinta 03/12. EX-01: falta na segunda 21/12 (semana do Natal). EX-03: atestado na terça 08/12.
update ponto_dias set tipo = 'F' where data = '2026-12-21' and colaborador_id = (select id from ids where chapa = 'EX-01');
update ponto_dias set tipo = 'A' where data = '2026-12-08' and colaborador_id = (select id from ids where chapa = 'EX-03');
insert into ponto_periodos (obra_id, competencia, status) select id, '2026-12-01', 'aprovado' from o;
create view f as select chapa, fi.* from folha_itens fi join colaboradores c on c.id = fi.colaborador_id; grant select on f to authenticated;

select pg_temp.como('1');
select pg_temp.deve_falhar('select folha_dsr_perdidos((select id from ids where chapa = ''EX-02''), (select id from o), ''2026-11-26'', ''2026-12-25'')', 'chamar a rotina interna pela API');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select faltas = 1 and dsr_perdidos = 1 and dias_pagos = 28 and v_salario = round(2200.0 / 30 * 28, 2) from f where chapa = 'EX-02'), 'uma falta na semana: perde o dia e o domingo (30 − 1 − 1 = 28 dias pagos)');
select pg_temp.confere((select faltas = 1 and dsr_perdidos = 2 and dias_pagos = 27 from f where chapa = 'EX-01'), 'falta na semana do feriado: perde o domingo e o feriado (30 − 1 − 2 = 27)');
select pg_temp.confere((select faltas = 0 and dsr_perdidos = 0 and dias_pagos = 30 from f where chapa = 'EX-03'), 'atestado médico não tira o descanso');
reset role; select set_config('request.jwt.claim.sub','',false);
update ponto_dias set tipo = 'F', entrada = null, saida = null where data = '2026-12-04' and colaborador_id = (select id from ids where chapa = 'EX-02');
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select faltas = 2 and dsr_perdidos = 1 and dias_pagos = 27 from f where chapa = 'EX-02'), 'duas faltas na mesma semana perdem um descanso só');
reset role; select set_config('request.jwt.claim.sub','',false);
update ponto_dias set tipo = 'F', entrada = null, saida = null where data = '2026-12-09' and colaborador_id = (select id from ids where chapa = 'EX-02');
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select faltas = 3 and dsr_perdidos = 2 and dias_pagos = 25 from f where chapa = 'EX-02'), 'faltas em duas semanas perdem dois descansos');
select pg_temp.confere((select bool_and(inss = folha_inss(bruto - v_reembolso, 2026)) from f), 'o desconto reduz a base do INSS');
update ponto_config set desconta_dsr = false, vigente_desde = '2026-01-01' where obra_id = (select id from o);
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select dsr_perdidos = 0 and dias_pagos = 27 from f where chapa = 'EX-02') and (select dsr_perdidos = 0 and dias_pagos = 29 from f where chapa = 'EX-01'), 'obra configurada para não descontar o DSR: só o dia da falta sai');
\echo ACEITE DSR POR FALTA: TODOS OS TESTES PASSARAM
