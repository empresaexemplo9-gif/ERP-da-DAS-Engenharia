-- Teste de aceite: fichas com dados extras, carreteiros, produção × HE e consumo de materiais (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table e as select id from equipamentos where codigo = 'EQ-DEMO'; grant select on e to authenticated;
insert into fornecedores (id, razao, tipo, cubagem_m3, preco_km, preco_km_unidade, cnpj) values ('55555555-5555-5555-5555-555555555555', 'Carreteiro de exemplo', 'Transportador / carreteiro', 16.38, 1.5, 'm³·km', '11.222.333/0001-81');

select pg_temp.como('c');
-- ficha de viagens (exemplo do documento: 12 viagens × 16,38 m³ = 196,56 m³; × 4,6 km = 904,18 m³·km)
insert into fichas (id, obra_id, tipo, data, servico, frente, cabecalho) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from o), 'viagens', '2026-12-10', 'SER.PAV', 'Equipe demonstrativa',
  '{"contratada":"Carreteiro de exemplo","placa":"abc1d23","capacidade":"16.38"}');
insert into ficha_linhas (ficha_id, ordem, dados) select 'aaaaaaaa-0000-0000-0000-000000000001', g, '{"saida":"07:00","chegada":"07:30"}' from generate_series(1, 12) g;
select ficha_conferir_ext('aaaaaaaa-0000-0000-0000-000000000001', 196.56, 'm³', 'Ficha do apontador: viagens', '{"momento": 904.18}');
select pg_temp.confere((select quantidade = 196.56 and momento = 904.18 from producao where id = (select producao_id from fichas where id = 'aaaaaaaa-0000-0000-0000-000000000001')), 'viagens: volume vai para a produção e o momento de transporte fica gravado');
select pg_temp.confere((select viagens = 12 and volume = 196.56 and momento = 904.18 and valor = round(904.18 * 1.5, 2) and placa = 'ABC1D23' and fornecedor_id is not null
  from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31')), 'resumo de carreteiros: 12 viagens, 196,56 m³, 904,18 m³·km × R$ 1,50 = R$ 1.356,27');
-- Diário EH alimenta os equipamentos
insert into fichas (id, obra_id, tipo, data, servico, frente) values ('aaaaaaaa-0000-0000-0000-000000000002', (select id from o), 'diario_eh', '2026-11-20', 'SER.PAV', 'Frente 1');
insert into ficha_linhas (ficha_id, ordem, dados) values ('aaaaaaaa-0000-0000-0000-000000000002', 1, '{"equipamento":"EQ-DEMO","inicio":"07:00","fim":"12:00","situacao":"Trabalhando"}');
select ficha_conferir_ext('aaaaaaaa-0000-0000-0000-000000000002', 0, 'un', 'Diário', jsonb_build_object('apontamentos', jsonb_build_array(jsonb_build_object('equipamento_id', (select id from e), 'horas', 5, 'paradas', 2, 'motivo', 'Chuva'))));
select pg_temp.confere((select horas_trab = 5 and horas_paradas = 2 and motivo_parada = 'Chuva' and frente = 'Frente 1' from equip_apontamentos where ficha_id = 'aaaaaaaa-0000-0000-0000-000000000002'), 'Diário EH conferido grava as horas trabalhadas e paradas do equipamento');
select ficha_reabrir('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.confere((select count(*) = 0 from equip_apontamentos where ficha_id = 'aaaaaaaa-0000-0000-0000-000000000002'), 'reabrir a ficha desfaz o apontamento gerado');
-- produção × HE por equipe (só totais)
reset role; select set_config('request.jwt.claim.sub','',false);
insert into producao (obra_id, data, servico, frente, quantidade, unidade) values ((select id from o), '2026-12-01', 'SER.PAV', 'Equipe demonstrativa', 3, 'un');
select pg_temp.como('c');
select pg_temp.confere((select pessoas = 3 and he_total = 5.5 and he_media = round(5.5 / 3, 2) and producao = 3 from prod_he((select id from o), '2026-12-01', '2026-12-01')), '01/12: 3 pessoas, 5,5 h extras (média 1,83 h) e produção de 3 un na frente da equipe');
select pg_temp.confere((select count(*) = 0 from ponto_dias), 'o controller continua sem ver o ponto individual');
select pg_temp.como('1'); select pg_temp.confere((select count(*) = 0 from prod_he((select id from o), '2026-12-01', '2026-12-31')) and (select count(*) = 0 from carreteiros_resumo((select id from o), '2026-12-01', '2026-12-31')), 'DP não acessa relatórios de produção');
-- consumo de materiais: plano 1,2 un de material por un de serviço; campo aplicou 1,5
reset role; select set_config('request.jwt.claim.sub','',false);
set session_replication_role = replica;
insert into plan_recursos (id, plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco) select 'bbbbbbbb-0000-0000-0000-000000000001', ps.id, 'CC0045', 'material', 'Material de teste', 'unidade', 1, 1.2, 300 from plan_servicos ps join planejamentos p on p.id = ps.plan_id where p.status = 'aprovado' and ps.servico = 'SER.PAV';
insert into plan_recurso_vinculo (plan_recurso_id, insumo_id) select 'bbbbbbbb-0000-0000-0000-000000000001', id from insumos where codigo = 'MAT-DEMO';
insert into producao (obra_id, data, servico, quantidade, unidade, insumo_id, material_qtd) select (select id from o), '2026-12-05', 'SER.PAV', 10, 'un', id, 15 from insumos where codigo = 'MAT-DEMO';
set session_replication_role = origin;
select pg_temp.como('c');
select pg_temp.confere((select producao = 10 and aplicado = 15 and taxa_campo = 1.5 and taxa_plano = 1.2 and diferenca_qtd = 3 and diferenca_valor = round(3 * preco, 2) and preco > 0
  from consumo_materiais((select id from o), '2026-12-01', '2026-12-31')), 'consumo: taxa de campo 1,5 × taxa do plano 1,2 → 3 un a mais, valorizadas pelo preço médio das compras');
\echo ACEITE PRODUÇÃO E FICHAS (COMPLEMENTOS): TODOS OS TESTES PASSARAM
