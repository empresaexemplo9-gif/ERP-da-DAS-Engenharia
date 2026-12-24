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
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000a','campo@teste') on conflict do nothing;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc, locador) select 'GAR-T1', 'Escavadeira com garantia', 'escavadeira', 'alugado', 10, 'hora', 100, id, 'SER.PAV', 'CC0011', 'Locadora de exemplo' from o;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id, servico, cc) select 'MES-T1', 'Caminhão próprio mensal', 'caminhao', 'proprio', 3100, 'mes', id, 'SER.PAV', 'CC0011' from o;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc, locador) select 'GAR-T2', 'Rolo com garantia e horas', 'rolo', 'alugado', 10, 'hora', 100, id, 'SER.PAV', 'CC0011', 'Locadora de exemplo' from o;
reset role; set session_replication_role = replica;
update equip_alocacoes set de = '2026-12-01' where equipamento_id in (select id from equipamentos where codigo in ('GAR-T1','GAR-T2'));
update equip_alocacoes set de = '2026-12-17' where equipamento_id = (select id from equipamentos where codigo = 'MES-T1');
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status) select obra_id, id, 'entrada', '2026-12-01 07:00', 0, 'finalizado' from equipamentos where codigo in ('GAR-T2','GAR-T1','MES-T1');
set session_replication_role = origin;
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-02', 'SER.PAV', 30 from equipamentos where codigo = 'GAR-T2';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-03', 'SER.TERRA', 10 from equipamentos where codigo = 'GAR-T2';
select equip_fechar_medicao((select id from o), '2026-12-01');
reset role;
select pg_temp.confere((select count(*) = 1 and sum(valor) = 1000 and bool_and(servico = 'SER.PAV' and descricao like '%garantia mínima%') from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'GAR-T1%'), 'equipamento sem hora no mês paga a garantia mínima, no serviço onde está alocado');
select pg_temp.confere((select count(*) = 2 and sum(valor) = 1000 and sum(valor) filter (where servico = 'SER.PAV') = 750 from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'GAR-T2%'), 'com horas abaixo da garantia paga a garantia, rateada pelas horas de cada serviço');
select pg_temp.confere((select count(*) = 1 and sum(valor) = round(round(15::numeric / 31, 4) * 3100, 2) from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'MES-T1%'), 'equipamento próprio mensal: proporcional aos 15 dias na obra, mesmo sem hora');
-- terceira auditoria: diária rateada, mensal alugado sem desconto em dobro, custo só com checklist, troca de obra, tanque, odômetro e prazo do checklist
select pg_temp.como('d');
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id, servico, cc, locador) select 'DIA-T1', 'Caminhão por diária', 'caminhao', 'alugado', 400, 'dia', id, 'SER.PAV', 'CC0011', 'Locadora de exemplo' from o;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id, servico, cc, medidor, locador) select 'MES-T3', 'Caminhão alugado mensal', 'caminhao', 'alugado', 3100, 'mes', id, 'SER.PAV', 'CC0011', 'odometro', 'Locadora de exemplo' from o;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc, locador) select 'SEM-CHK', 'Rolo sem checklist de entrada', 'rolo', 'alugado', 10, 'hora', 100, id, 'SER.PAV', 'CC0011', 'Locadora de exemplo' from o;
reset role; set session_replication_role = replica;
update equip_alocacoes set de = '2026-12-01' where equipamento_id in (select id from equipamentos where codigo in ('DIA-T1','SEM-CHK'));
update equip_alocacoes set de = '2026-12-17' where equipamento_id = (select id from equipamentos where codigo = 'MES-T3');
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, validacao, enviado_em) select obra_id, id, 'entrada', case codigo when 'MES-T3' then '2026-12-22 07:00'::timestamptz else '2026-12-01 07:00' end, 0, 'finalizado', 'pendente', now() - interval '30 days' from equipamentos where codigo in ('DIA-T1','MES-T3');
delete from lancamentos_custo where ref = 'MED-EQ 12/2026';
set session_replication_role = origin;
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-02', 'SER.PAV', 6 from equipamentos where codigo = 'DIA-T1';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-02', 'SER.TERRA', 2 from equipamentos where codigo = 'DIA-T1';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-03', 'SER.PAV', 8 from equipamentos where codigo = 'DIA-T1';
select equip_fechar_medicao((select id from o), '2026-12-01');
select equip_medicao_gerar((select id from o), '2026-12-01');
reset role;
select pg_temp.confere((select sum(valor) = 800 and sum(valor) filter (where servico = 'SER.TERRA') = 100 and sum(quantidade) = 2 from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'DIA-T1%'), 'diária em dois serviços no mesmo dia: uma diária só, dividida pelas horas');
select pg_temp.confere((select count(*) = 0 from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'SEM-CHK%'), 'sem checklist de entrada o equipamento não entra na medição');
select pg_temp.confere((select bruto = round(round(15::numeric / 31, 4) * 3100, 2) and dias_obra = 10 and desc_proporcional = round(bruto * (1 - 10::numeric / 15), 2) from equip_medicoes m join equipamentos e on e.id = m.equipamento_id where e.codigo = 'MES-T3'),
  'mensal alugado: o apurado já é proporcional aos 15 dias de alocação e o desconto só cobre a diferença para os 10 dias do checklist');
select pg_temp.como('a');
select pg_temp.deve_falhar('update equipamentos set obra_id = null where codigo = ''DIA-T1''', 'tirar o equipamento da obra pelo cadastro, sem a movimentação');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, medidor_ini, medidor_fim) select obra_id, id, ''2026-12-23'', ''SER.PAV'', 8, 1000, 2500 from equipamentos where codigo = ''MES-T3''', 'odômetro avançando 1.500 km num dia');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, medidor_ini, medidor_fim) select obra_id, id, '2026-12-23', 'SER.PAV', 8, 1000, 1300 from equipamentos where codigo = 'MES-T3';
reset role;
insert into insumos (codigo, descricao, unidade, combustivel) values ('DIESEL-T', 'Diesel de teste', 'L', true);
insert into depositos (obra_id, nome, insumo_id) select (select id from o), 'Tanque de teste', id from insumos where codigo = 'DIESEL-T';
select pg_temp.confere((select count(*) = 1 from depositos where nome = 'Tanque de teste'), 'cenário tem insumo combustível para o tanque');
select pg_temp.como('a');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, litros, abast_origem) select obra_id, id, ''2026-12-04'', ''SER.PAV'', 8, 50, ''comboio'' from equipamentos where codigo = ''DIA-T1''', 'abastecimento por comboio sem dizer o tanque');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, litros, abast_origem) select obra_id, id, '2026-12-04', 'SER.PAV', 8, 50, 'posto' from equipamentos where codigo = 'DIA-T1';
-- prazo do checklist
reset role; create temp table ck as select c.id, c.token from chk c join equipamentos e on e.id = c.equipamento_id where e.codigo = 'DIA-T1'; grant select on ck to authenticated, anon;
select pg_temp.como('a');
select pg_temp.confere(chk_registrar_envio((select id from ck)) > now() - interval '1 minute', 'finalizado há 30 dias sem o link ter sido enviado: o primeiro envio registrado inicia o prazo');
reset role; set session_replication_role = replica; update chk set enviado_em = now() - interval '30 days' where id = (select id from ck); set session_replication_role = origin;
select pg_temp.como('a');
select pg_temp.confere(chk_registrar_envio((select id from ck)) < now() - interval '20 days', 'link já enviado e prazo vencido: reenviar não reabre o prazo');
select pg_temp.deve_falhar('select chk_responder((select token from ck), true, null)', 'responder o checklist depois do prazo');
reset role; set session_replication_role = replica; update chk set enviado_em = now() - interval '2 days' where id = (select id from ck); set session_replication_role = origin;
select pg_temp.como('a');
select pg_temp.confere(chk_registrar_envio((select id from ck)) > now() - interval '1 minute', 'dentro do prazo, o envio fica registrado e o prazo conta do último envio');
select pg_temp.confere(chk_responder((select token from ck), true, null) = 'validado', 'dentro do prazo a resposta é aceita');
reset role;
select 'ACEITE GARANTIA E MENSAL DE EQUIPAMENTO: TODOS OS TESTES PASSARAM' as resultado;
