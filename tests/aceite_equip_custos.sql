-- Teste de aceite: apontamento de equipamento, leitura do medidor e custo de diesel e manutenção por equipamento (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table e as select id from equipamentos where codigo = 'EQ-DEMO'; grant select on e to authenticated;
delete from equip_apontamentos where data >= '2026-12-01';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, medidor_ini, medidor_fim, horas_trab, horas_paradas, horas_disposicao, litros, lubrificante_l, frente, motivo_parada)
  values ((select id from o), (select id from e), '2026-12-01', 'SER.PAV', 5000, 5008, 8, 2, 0, 100, 2, 'Frente 1', 'Chuva');
insert into insumos (id, codigo, descricao, unidade, combustivel) values ('99999999-9999-9999-9999-999999999991', 'DIESEL-EX', 'Diesel S10 de exemplo', 'L', true);
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777771', (select id from o), (select id from fornecedores limit 1), 'D-1', '2026-12-01', 'aprovada', 'Diesel'),
  ('77777777-7777-7777-7777-777777777772', (select id from o), (select id from fornecedores limit 1), 'P-1', '2026-12-02', 'aprovada', 'Peça');
insert into compra_itens (compra_id, insumo_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777771', '99999999-9999-9999-9999-999999999991', 'Diesel', 5000, 6, 'SER.PAV', 'CC0026');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc, equipamento_id) values ('77777777-7777-7777-7777-777777777772', 'Mangueira hidráulica', 1, 350, 'SER.PAV', 'CC0034', (select id from e));

select pg_temp.como('a');
-- medidor
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, medidor_ini, medidor_fim, horas_trab, horas_paradas, horas_disposicao, litros)
  values ((select id from o), (select id from e), '2026-12-02', 'SER.PAV', 5008, 5014, 6, 0, 2, 80);
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, medidor_ini, medidor_fim, horas_trab) values ((select id from o), (select id from e), ''2026-12-03'', ''SER.PAV'', 5010, 5016, 6)', 'leitura inicial menor que a última do equipamento');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, medidor_ini, medidor_fim, horas_trab) values ((select id from o), (select id from e), ''2026-12-03'', ''SER.PAV'', 5014, 5050, 8)', 'horímetro avançando 36 h num dia');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, medidor_ini, medidor_fim, horas_trab, medidor_obs) values ((select id from o), (select id from e), '2026-12-03', 'SER.PAV', 0, 4, 4, 'Horímetro trocado em 03/12');
select pg_temp.confere((select count(*) = 3 from equip_apontamentos where data >= '2026-12-01'), 'com justificativa, a leitura fora do normal é aceita (medidor trocado)');
-- custos e disponibilidade
select pg_temp.confere((select horas = 18 and paradas = 2 and disposicao = 2 and disponibilidade = round(20 / 22.0 * 100, 1) and litros = 180 and lubrificante = 2
  from equip_custos((select id from o), '2026-12-01', '2026-12-31')), 'horas, paradas e à disposição; disponibilidade = (trabalhadas + à disposição) ÷ total = 90,9%');
select pg_temp.confere((select preco_litro = 6 and custo_diesel = 1080 and custo_manutencao = 350 from equip_custos((select id from o), '2026-12-01', '2026-12-31')),
  'diesel: 180 L × R$ 6,00 (preço médio das compras) = R$ 1.080; manutenção: R$ 350 da peça comprada para o equipamento');
-- a compra grava o equipamento do item
create temp table cp as select compra_gravar(null, (select id from o), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'P-2', 'serie', '1', 'data_emissao', '2026-12-05', 'obs', 'Filtros'),
  jsonb_build_array(jsonb_build_object('insumo_id', '', 'descricao', 'Filtro', 'quantidade', 2, 'unidade', 'un', 'valor_unit', 75, 'servico', 'SER.PAV', 'cc', 'CC0034', 'deposito_id', '', 'equipamento_id', (select id from e))),
  jsonb_build_array(jsonb_build_object('vencimento', '2027-01-05', 'valor', 150))) id;
select pg_temp.confere((select equipamento_id = (select id from e) from compra_itens where compra_id = (select id from cp)), 'a compra de peça lançada pelo ADM de equipamentos fica ligada ao equipamento');
select pg_temp.como('d'); update obras set lubrificante_preco = 30 where id = (select id from o);
select pg_temp.como('a');
select pg_temp.confere((select lubrificante > 0 and custo_lubrificante = round(lubrificante * 30, 2) from equip_custos((select id from o), '2026-12-01', '2026-12-31')), 'lubrificante valorizado pelo preço por litro da obra');
select pg_temp.confere((select sum(horas) = (select horas from equip_custos((select id from o), '2026-12-01', '2026-12-31')) and sum(custo_diesel) = 1080 and sum(custo_manutencao) = 350 and bool_and(servico is not null and mes = 12)
  from equip_custos_servico((select id from o), '2026-12-01', '2026-12-31')), 'custos por equipamento e serviço fecham com o total do equipamento (horas, diesel e manutenção)');
-- diesel comprado direto para o equipamento e peças ligadas à ocorrência
reset role; set session_replication_role = replica;
insert into ocorrencias (id, obra_id, equipamento_id, tipo, descricao, status) values ('0c0c0c0c-0000-0000-0000-000000000001', (select id from o), (select id from e), 'corretiva', 'Vazamento hidráulico', 'aberta');
update compra_itens set ocorrencia_id = '0c0c0c0c-0000-0000-0000-000000000001' where descricao = 'Mangueira hidráulica';
insert into compra_itens (compra_id, insumo_id, descricao, quantidade, valor_unit, servico, cc, equipamento_id) values ('77777777-7777-7777-7777-777777777771', '99999999-9999-9999-9999-999999999991', 'Diesel direto no equipamento', 100, 6, 'SER.PAV', 'CC0026', (select id from e));
set session_replication_role = origin; select pg_temp.como('a');
select pg_temp.confere((select custo_manutencao = 350 and custo_diesel = 1080 + 600 from equip_custos((select id from o), '2026-12-01', '2026-12-31')), 'diesel comprado direto para o equipamento entra no diesel (R$ 600), não na manutenção');
select pg_temp.confere((select sum(custo_diesel) = 1680 and sum(custo_manutencao) = 350 from equip_custos_servico((select id from o), '2026-12-01', '2026-12-31')), 'e o relatório por serviço segue a mesma regra');
select pg_temp.confere((select itens = 1 and valor = 350 and descricao like 'Mangueira hidráulica%' from ocorrencia_custos((select id from o)) where ocorrencia_id = '0c0c0c0c-0000-0000-0000-000000000001'), 'peças compradas aparecem somadas na ocorrência');
select pg_temp.como('1'); select pg_temp.confere((select count(*) = 0 from equip_custos((select id from o), '2026-12-01', '2026-12-31')), 'DP não enxerga custos de equipamento');
\echo ACEITE EQUIPAMENTOS (APONTAMENTO E CUSTOS): TODOS OS TESTES PASSARAM
