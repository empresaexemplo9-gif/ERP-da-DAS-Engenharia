-- Teste de aceite: veículos de terceiros, carreteiro por viagem, diária ou momento, relatórios e medição sugerida (cenário de produção, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_producao2.sql
\o
select pg_temp.como('c');
-- sem veículo cadastrado continua valendo o preço por momento do fornecedor
select pg_temp.confere((select modalidade = 'momento' and veiculo_id is null and dias = 1 and valor = round(904.18 * 1.5, 2) from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31')), 'sem veículo cadastrado: momento de transporte × preço do fornecedor');
insert into veiculos_terceiros (id, fornecedor_id, placa, prefixo, cubagem_m3, modalidade, preco) values ('dddddddd-0000-0000-0000-0000000000c1', '55555555-5555-5555-5555-555555555555', 'ABC1D23', 'CB-07', 16.38, 'viagem', 80);
select pg_temp.confere((select modalidade = 'viagem' and veiculo_id is not null and unidade = 'viagem' and valor = 12 * 80 and contratada = 'Carreteiro de exemplo' from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31')), 'veículo pago por viagem: 12 viagens × R$ 80,00 (reconhecido pela placa da ficha)');
update veiculos_terceiros set modalidade = 'diaria', preco = 900;
select pg_temp.confere((select valor = 900 and unidade = 'diária' and dias = 1 from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31')), 'veículo pago por diária: 1 dia com viagens × R$ 900,00');
select pg_temp.deve_falhar('insert into veiculos_terceiros (fornecedor_id, placa) values (''55555555-5555-5555-5555-555555555555'', ''ABC1D23'')', 'placa repetida');
select pg_temp.deve_falhar('insert into veiculos_terceiros (fornecedor_id, placa, modalidade) values (''55555555-5555-5555-5555-555555555555'', ''XYZ9A99'', ''quinzena'')', 'modalidade desconhecida');
-- relatórios por destino e por equipamento de carga
select pg_temp.confere((select viagens = 12 and volume = 196.56 and momento = 904.18 from viagens_relatorio((select id from o), '2026-12-01', '2026-12-31') where grupo = 'destino'), 'relatório por cascalheira / destino soma viagens, volume e momento');
select pg_temp.confere((select count(*) = 1 from viagens_relatorio((select id from o), '2026-12-01', '2026-12-31') where grupo = 'carga'), 'relatório por equipamento de carga');
-- medição do transportador sugerida pelas viagens e pela produção
insert into terc_contratos (id, obra_id, fornecedor_id, objeto, inicio) values ('cccccccc-0000-0000-0000-000000000009', (select id from o), '55555555-5555-5555-5555-555555555555', 'Transporte de cascalho', '2026-12-01');
insert into terc_itens (id, contrato_id, descricao, unidade, quantidade, preco, servico, cc, base) values
  ('cccccccc-0000-0000-0000-0000000000d1', 'cccccccc-0000-0000-0000-000000000009', 'Diária de caminhão', 'dia', 100, 900, 'SER.PAV', 'CC0047', 'diarias'),
  ('cccccccc-0000-0000-0000-0000000000d2', 'cccccccc-0000-0000-0000-000000000009', 'Transporte', 'm³·km', 100000, 1.5, 'SER.PAV', 'CC0047', 'momento'),
  ('cccccccc-0000-0000-0000-0000000000d3', 'cccccccc-0000-0000-0000-000000000009', 'Escavação e carga', 'm³', 100000, 4, 'SER.PAV', 'CC0047', 'producao'),
  ('cccccccc-0000-0000-0000-0000000000d4', 'cccccccc-0000-0000-0000-000000000009', 'Mobilização', 'vb', 1, 5000, 'SER.PAV', 'CC0047', null);
insert into terc_medicoes (id, contrato_id, obra_id, competencia, documento) values ('cccccccc-0000-0000-0000-0000000000e1', 'cccccccc-0000-0000-0000-000000000009', (select id from o), '2026-12-01', 'BM 01');
select pg_temp.confere((select count(*) = 3 and max(quantidade) filter (where item_id = 'cccccccc-0000-0000-0000-0000000000d1') = 1 and max(quantidade) filter (where item_id = 'cccccccc-0000-0000-0000-0000000000d2') = 904.18
  and max(quantidade) filter (where item_id = 'cccccccc-0000-0000-0000-0000000000d3') = (select sum(quantidade) from producao where servico = 'SER.PAV' and unidade = 'm³' and data between '2026-12-01' and '2026-12-31')
  from terc_sugestao('cccccccc-0000-0000-0000-0000000000e1')), 'medição sugere 1 diária, 904,18 m³·km e o volume produzido no mês; item sem base fica para digitar');
select pg_temp.como('1'); select pg_temp.confere((select count(*) = 0 from terc_sugestao('cccccccc-0000-0000-0000-0000000000e1')) and (select count(*) = 0 from viagens_relatorio((select id from o), '2026-12-01', '2026-12-31')), 'DP não acessa a sugestão nem o relatório de viagens');
-- transporte de massa: tickets da usina com caminhão de terceiro cadastrado entram em t·km
reset role; set session_replication_role = replica;
update veiculos_terceiros set modalidade = 'momento', preco = 2, preco_locacao = 1.2, preco_operador = 0.3, preco_diesel = 0.5 where placa = 'ABC1D23';
insert into fichas (id, obra_id, tipo, data, servico, cabecalho, conferida) values ('aaaaaaaa-0000-0000-0000-0000000000f9', (select id from o), 'usina', '2026-12-12', 'SER.PAV', '{"dmt": 10}', true);
insert into ficha_linhas (ficha_id, ordem, dados) values ('aaaaaaaa-0000-0000-0000-0000000000f9', 1, '{"ticket":"1","placa":"abc1d23","bruto":30,"tara":10}'), ('aaaaaaaa-0000-0000-0000-0000000000f9', 2, '{"ticket":"2","placa":"ABC1D23","bruto":28,"tara":10}'),
  ('aaaaaaaa-0000-0000-0000-0000000000f9', 3, '{"ticket":"3","placa":"PROPRIO1","bruto":28,"tara":10}');
set session_replication_role = origin;
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 1 and bool_and(viagens = 2 and volume = 38 and momento = 380 and valor = 760) from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31') where unidade = 't·km'),
  'tickets da usina com caminhão de terceiro: 2 viagens, 38 t, 380 t·km a R$ 2,00; caminhão sem cadastro de terceiro fica fora');
select pg_temp.confere((select count(*) = 1 and bool_and(viagens = 3 and volume = 56 and momento = 560) from viagens_relatorio((select id from o), '2026-12-01', '2026-12-31') where grupo = 'massa'), 'relatório de viagens traz o transporte de massa: 3 tickets, 56 t e 560 t·km');
reset role;
\echo ACEITE CARRETEIROS: TODOS OS TESTES PASSARAM
