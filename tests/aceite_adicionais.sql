-- Teste de aceite: adicionais de insalubridade e de periculosidade na folha (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),
 ('00000000-0000-0000-0000-000000000002','adm@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
insert into regras (chave, valor) values ('ponto_antecipado', 'true'::jsonb) on conflict do nothing;   -- o cenário envia o ponto de dezembro antes de 25/12 (revisão 4: por padrão, só depois do fim do período)
update folha_parametros set exemplo = false, salario_minimo = 1500 where ano = 2026;
update colaboradores set admissao = '2025-06-01' where chapa = 'EX-03';
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select c.obra_id, c.id, d::date, case when extract(dow from d) = 0 then 'D' else 'T' end,
         case when extract(dow from d) = 0 then null else '07:00'::time end, case when extract(dow from d) = 0 then null else '16:00'::time end
  from ids c, generate_series('2026-12-13'::date, current_date, '1 day') d where not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date);

select pg_temp.como('1');
select pg_temp.deve_falhar('update colaborador_privado set adicional = ''insalubridade'' where colaborador_id = (select id from ids where chapa = ''EX-01'')', 'insalubridade sem grau');
select pg_temp.deve_falhar('update colaborador_privado set adicional = ''periculosidade'', insalubridade_grau = 20 where colaborador_id = (select id from ids where chapa = ''EX-02'')', 'periculosidade com grau de insalubridade (não se acumulam)');
update colaborador_privado set adicional = 'insalubridade', insalubridade_grau = 20 where colaborador_id = (select id from ids where chapa = 'EX-01');
update colaborador_privado set adicional = 'periculosidade' where colaborador_id = (select id from ids where chapa = 'EX-03');
select pg_temp.deve_falhar('select * from folha_adicional((select id from ids where chapa = ''EX-01''), 2026)', 'chamar a rotina interna de adicional pela API');
select pg_temp.como('2'); select ponto_transicao((select id from o), '2026-12-01', 'enviar');
select pg_temp.como('d'); select ponto_transicao((select id from o), '2026-12-01', 'aprovar');
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
create temp table f as select chapa, fi.* from folha_itens fi join ids on ids.id = fi.colaborador_id; grant select on f to authenticated;
select pg_temp.confere((select dias_pagos = 30 and v_insalubridade = 300 and v_periculosidade = 0 from f where chapa = 'EX-01'), 'insalubridade grau médio: 20% do salário mínimo de R$ 1.500 = R$ 300,00');
select pg_temp.confere((select v_periculosidade = 1050 and v_insalubridade = 0 from f where chapa = 'EX-03'), 'periculosidade: 30% do salário-base de R$ 3.500 = R$ 1.050,00');
select pg_temp.confere((select v_insalubridade = 0 and v_periculosidade = 0 from f where chapa = 'EX-02'), 'colaborador sem adicional não recebe nada');
select pg_temp.confere((select he50_h > 0 and v_he50 = round(he50_h * (2200 + 300) / 220.0 * 1.5, 2) from f where chapa = 'EX-01'), 'o adicional integra a hora que paga as horas extras: (2.200 + 300) ÷ 220');
select pg_temp.confere((select bool_and(bruto = v_salario + v_insalubridade + v_periculosidade + v_he50 + v_he100 + v_noturno + v_dsr + v_gratificacao + v_reembolso
  and inss = folha_inss(bruto - v_reembolso, 2026) and fgts = round((bruto - v_reembolso) * 0.08, 2)) from f), 'adicionais compõem o bruto e as bases de INSS e FGTS');
update folha_parametros set insalubridade_base = 'salario', periculosidade_pct = 35 where ano = 2026;
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select v_insalubridade = 440 from folha_itens where colaborador_id = (select id from ids where chapa = 'EX-01'))
  and (select v_periculosidade = 1225 from folha_itens where colaborador_id = (select id from ids where chapa = 'EX-03')), 'base da insalubridade e percentual da periculosidade são configuráveis por ano (convenção coletiva)');
update folha_parametros set insalubridade_base = 'minimo', periculosidade_pct = 30, salario_minimo = 0 where ano = 2026;
select pg_temp.deve_falhar('select folha_calcular((select id from o), ''2026-12-01'')', 'calcular insalubridade sem salário mínimo cadastrado');
update folha_parametros set salario_minimo = 1500 where ano = 2026;
-- falta reduz o adicional na mesma proporção do salário
update colaborador_privado set adicional = 'insalubridade', insalubridade_grau = 40 where colaborador_id = (select id from ids where chapa = 'EX-02');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select faltas = 1 and v_insalubridade = round(600.0 / 30 * dias_pagos, 2) and v_insalubridade < 600 from folha_itens where colaborador_id = (select id from ids where chapa = 'EX-02')),
  'grau máximo (40%) proporcional aos dias pagos quando há falta');
-- 13º e férias sobre salário + adicional
select decimo_gerar((select id from o), 2026, 1, '2026-11-30');
select pg_temp.confere((select bruto = round((3500 + 1050) / 2.0, 2) from folha_eventos e where colaborador_id = (select id from ids where chapa = 'EX-03') and tipo = 'decimo1'), '13º calculado sobre salário + periculosidade (R$ 4.550)');
select ferias_calcular((select id from ids where chapa = 'EX-03'), '2026-12-28', 30);
select pg_temp.confere((select bruto = 4550 + round(4550 / 3.0, 2) from folha_eventos where tipo = 'ferias'), 'férias + 1/3 sobre salário + periculosidade');
\echo ACEITE INSALUBRIDADE E PERICULOSIDADE: TODOS OS TESTES PASSARAM
