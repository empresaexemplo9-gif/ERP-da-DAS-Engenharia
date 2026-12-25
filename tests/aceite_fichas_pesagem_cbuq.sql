-- Teste de aceite: ficha de controle de pesagem gera entradas por ticket (e reabrir desfaz), a distância de cada carga de CBUQ
-- paga o transporte da massa do ticket, e obra localizada por quilômetro grava a liberação de frente em estaca.
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_carreteiros.sql
\o
-- 1) transporte da massa por carga: o ticket 1 (20 t) foi aplicado em dois pontos (12 t a 4 km e 8 t a 6 km → 4,8 km); o ticket 2 (18 t) segue a distância única da usina (10 km)
reset role; set session_replication_role = replica;
insert into fichas (id, obra_id, tipo, data, servico, cabecalho, conferida) values ('aaaaaaaa-0000-0000-0000-0000000000a1', (select id from o), 'aplicacao', '2026-12-12', 'SER.PAV', '{"usina_estaca": 100}', true);
insert into ficha_linhas (ficha_id, ordem, dados) values ('aaaaaaaa-0000-0000-0000-0000000000a1', 1, '{"ticket":"1","peso":12,"estaca_ini":300,"estaca_fim":300,"dist_km":4}'),
  ('aaaaaaaa-0000-0000-0000-0000000000a1', 2, '{"ticket":" 1 ","peso":"8","estaca_ini":400,"estaca_fim":400,"dist_km":6}'), ('aaaaaaaa-0000-0000-0000-0000000000a1', 3, '{"ticket":"9","peso":5,"estaca_ini":10}');
set session_replication_role = origin;
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 1 and bool_and(viagens = 2 and volume = 38 and momento = 276 and valor = 552) from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31') where unidade = 't·km'),
  'transporte da massa: ticket com carga aplicada usa a distância da carga (20 t × 4,8 km) e o outro a distância da usina (18 t × 10 km)');
select pg_temp.confere((select count(*) = 1 and bool_and(viagens = 3 and volume = 56 and momento = 20 * 4.8 + 36 * 10) from viagens_relatorio((select id from o), '2026-12-01', '2026-12-31') where grupo = 'massa'),
  'relatório de viagens: a massa usa a mesma distância por carga');
reset role; set session_replication_role = replica; update fichas set conferida = false where id = 'aaaaaaaa-0000-0000-0000-0000000000a1'; set session_replication_role = origin;
select pg_temp.como('d');
select pg_temp.confere((select bool_and(momento = 380) from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31') where unidade = 't·km'), 'ficha de aplicação ainda não conferida não muda o transporte da massa');
select pg_temp.deve_falhar($$set role authenticated; select cbuq_dist_ticket((select id from o), '2026-12-12', '1')$$, 'a função de apoio não é chamada direto pelo usuário');
select pg_temp.como('c');

-- 2) controle de pesagem → entradas por ticket
insert into insumos (id, codigo, descricao, unidade, estoque) values ('aaaaaaaa-0000-0000-0000-0000000000b1', 'T-BRITA1', 'Brita 1', 't', true), ('aaaaaaaa-0000-0000-0000-0000000000b2', 'T-SEMEST2', 'Sem estoque', 'un', false);
insert into depositos (id, obra_id, nome, tipo) select 'bbbbbbbb-0000-0000-0000-0000000000b1', id, 'Pátio de agregados', 'Pátio' from o;
insert into fichas (id, obra_id, tipo, data, servico) select 'dddddddd-0000-0000-0000-0000000000b1', id, 'pesagem', hoje_br(), 'SER.PAV' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000b1', 1, '{"placa":"abc1d23","nf":"T-501","bruto":30,"tara":10,"retorno":2}'), ('dddddddd-0000-0000-0000-0000000000b1', 2, '{"placa":"QQQ1A11","nf":"T-502","bruto":25,"tara":10}');
\set cab '"ticket_cab":{"fornecedor_id":"55555555-5555-5555-5555-555555555555","insumo_id":"aaaaaaaa-0000-0000-0000-0000000000b1","deposito_id":"bbbbbbbb-0000-0000-0000-0000000000b1"}'
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b1', 0, 'un', null, '{"tickets":[{"ticket":"T-501","quantidade":18}]}')$$, 'tickets sem fornecedor, material e depósito');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b1', 0, 'un', null, '{"ticket_cab":{"fornecedor_id":"55555555-5555-5555-5555-555555555555","insumo_id":"aaaaaaaa-0000-0000-0000-0000000000b2","deposito_id":"bbbbbbbb-0000-0000-0000-0000000000b1"},"tickets":[{"ticket":"T-501","quantidade":18}]}')$$, 'material que não é controlado em estoque');
select pg_temp.confere((select not conferida from fichas where id = 'dddddddd-0000-0000-0000-0000000000b1') and (select count(*) = 0 from entradas_material where ficha_id is not null), 'as recusas não deixam ficha conferida nem entrada pela metade');
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b1', 0, 'un', null, ('{' || :'cab' || ',"tickets":[{"ticket":" T-501 ","quantidade":18,"placa":"abc1d23","motorista":"João","obs":"chuva"},{"ticket":"T-502","quantidade":15,"placa":"QQQ1A11"}]}')::jsonb);
select pg_temp.confere((select conferida and producao_id is null from fichas where id = 'dddddddd-0000-0000-0000-0000000000b1'), 'ficha de pesagem conferida, sem lançamento na produção');
select pg_temp.confere((select count(*) = 2 and sum(quantidade) = 33 and bool_and(data = hoje_br() and servico = 'SER.PAV' and transporte = 'fornecedor' and compra_id is null) and min(ticket) = 'T-501' and max(placa) = 'QQQ1A11'
  from entradas_material where ficha_id = 'dddddddd-0000-0000-0000-0000000000b1'), 'duas entradas por ticket geradas: 18 t e 15 t, com a ficha como origem');
select pg_temp.confere((select obs = 'Ficha de controle de pesagem · chuva' and motorista = 'João' from entradas_material where ticket = 'T-501'), 'a observação e o motorista da linha seguem para a entrada');
select pg_temp.confere((select saldo = 33 from v_estoque_saldo where deposito_id = 'bbbbbbbb-0000-0000-0000-0000000000b1' and insumo_id = 'aaaaaaaa-0000-0000-0000-0000000000b1'), 'o estoque do depósito recebe as 33 t');
-- outro lançamento com o mesmo ticket do mesmo fornecedor é recusado com mensagem clara
insert into fichas (id, obra_id, tipo, data, servico) select 'dddddddd-0000-0000-0000-0000000000b2', id, 'pesagem', hoje_br(), 'SER.PAV' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000b2', 1, '{"nf":"T-501","bruto":20,"tara":10}');
select pg_temp.deve_falhar(format($$select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b2', 0, 'un', null, %L::jsonb)$$, '{' || :'cab' || ',"tickets":[{"ticket":"T-501","quantidade":10}]}'), 'ticket repetido para o mesmo fornecedor');
-- só a ficha de pesagem gera tickets
insert into fichas (id, obra_id, tipo, data, servico) select 'dddddddd-0000-0000-0000-0000000000b3', id, 'monitoramento', hoje_br(), 'SER.PAV' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000b3', 1, '{"placa":"ABC1D23"}');
select pg_temp.deve_falhar(format($$select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b3', 0, 'un', null, %L::jsonb)$$, '{' || :'cab' || ',"tickets":[{"ticket":"T-900","quantidade":10}]}'), 'outro tipo de ficha gerando entrada por ticket');
-- ticket já juntado a uma nota: reabrir a conferência é recusado até soltar
reset role; set session_replication_role = replica;
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, obs) select 'eeeeeeee-0000-0000-0000-0000000000b1', id, '55555555-5555-5555-5555-555555555555', 'NF-PES-1', hoje_br(), 'teste' from o;
update entradas_material set compra_id = 'eeeeeeee-0000-0000-0000-0000000000b1' where ticket = 'T-502';
set session_replication_role = origin;
select pg_temp.como('c');
select pg_temp.deve_falhar($$select ficha_reabrir('dddddddd-0000-0000-0000-0000000000b1')$$, 'reabrir com ticket já juntado à nota');
reset role; set session_replication_role = replica; update entradas_material set compra_id = null where ticket = 'T-502'; set session_replication_role = origin;
select pg_temp.como('c');
select ficha_reabrir('dddddddd-0000-0000-0000-0000000000b1');
select pg_temp.confere((select not conferida from fichas where id = 'dddddddd-0000-0000-0000-0000000000b1') and (select count(*) = 0 from entradas_material where ficha_id = 'dddddddd-0000-0000-0000-0000000000b1'), 'reabrir a conferência desfaz as entradas por ticket');
select pg_temp.confere(coalesce((select saldo from v_estoque_saldo where deposito_id = 'bbbbbbbb-0000-0000-0000-0000000000b1' and insumo_id = 'aaaaaaaa-0000-0000-0000-0000000000b1'), 0) = 0, 'o estoque volta ao que era');
-- sem tickets, a ficha de pesagem continua só de controle
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b1', 0, 'un', null, '{}');
select pg_temp.confere((select conferida from fichas where id = 'dddddddd-0000-0000-0000-0000000000b1') and (select count(*) = 0 from entradas_material where ficha_id is not null), 'pesagem sem fornecedor, material e depósito: só controle, nada no estoque');

-- 3) obra localizada por quilômetro: a topografia libera a frente em estaca (km 1,5 a 2,0 → estacas 75 a 100, com estaca de 20 m)
select pg_temp.como('d');
update obras set localiza_por = 'km' where id = (select id from o);
select pg_temp.como('c');
insert into fichas (id, obra_id, tipo, data, servico, frente) select 'dddddddd-0000-0000-0000-0000000000b4', id, 'topografia', hoje_br(), 'SER.PAV', 'Frente km' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000b4', 1, '{"estaca_ini":"1,5","estaca_fim":2,"liberado":"Base"}');
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b4', 0, 'un', null, '{}');
select pg_temp.confere((select estaca_ini = 75 and estaca_fim = 100 from frente_liberacoes where ficha_id = 'dddddddd-0000-0000-0000-0000000000b4'), 'obra por km: liberação gravada em estaca (75 a 100)');
reset role;
\echo ACEITE FICHAS PESAGEM E CBUQ: TODOS OS TESTES PASSARAM
