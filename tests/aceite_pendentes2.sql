-- Teste de aceite: arredondamento, parâmetros com vigência, rateio da nota de alimentação e frete pela distância (cenário de alimentação, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_alimentacao2.sql
\o
-- 1. rateio da nota de alimentação pelos serviços
reset role; set session_replication_role = replica;
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-77777777777a', (select id from o), '55555555-5555-5555-5555-555555555555', '902', '2026-12-10', 'rascunho', 'Refeições de 07 a 09/12');
insert into compra_itens (compra_id, descricao, quantidade, unidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-77777777777a', 'Refeições', 1, 'vb', 190.01, 'SER.PAV', 'CC0003');
insert into compra_itens (compra_id, descricao, quantidade, unidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-77777777777a', 'Café da manhã', 1, 'vb', 50, 'SER.PAV', (select max(codigo) from centros_custo where nome ilike 'Alimenta%')), ('77777777-7777-7777-7777-77777777777a', 'Gás de cozinha', 1, 'vb', 12, 'SER.PAV', 'CC0045');
insert into alim_nf (compra_id, obra_id, ini, fim) values ('77777777-7777-7777-7777-77777777777a', (select id from o), '2026-12-07', '2026-12-09');
set session_replication_role = origin;
create temp table rt as select servico, pct from alim_rateio((select id from o), '2026-12-07', '2026-12-09', '55555555-5555-5555-5555-555555555555') where pct > 0; grant select on rt to authenticated;
select pg_temp.confere((select count(*) > 0 from rt), 'cenário tem rateio de refeições para o fornecedor');
select pg_temp.como('2');
select pg_temp.confere(alim_ratear_nota('77777777-7777-7777-7777-77777777777a') = (select count(*) from rt) * 2, 'a nota é dividida em um item por serviço e por centro de custo de alimentação');
reset role;
select pg_temp.confere((select sum(valor_total) filter (where cc = 'CC0003') = 190.01 and count(distinct servico) filter (where cc = 'CC0003') = (select count(*) from rt) and sum(valor_total) = 252.01
  and count(*) filter (where cc = 'CC0045' and descricao = 'Gás de cozinha' and valor_total = 12) = 1 from compra_itens where compra_id = '77777777-7777-7777-7777-77777777777a'), 'cada centro de custo de alimentação mantém o seu total; o item que não é de alimentação fica como estava');
-- nota de alimentação sem período não é aprovada; mapa de marmitas
set session_replication_role = replica;
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-7777777777c1', (select id from o), '55555555-5555-5555-5555-555555555555', '913', '2026-12-10', 'aguardando_engenheiro', 'Refeições sem período');
insert into compra_itens (compra_id, descricao, quantidade, unidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-7777777777c1', 'Refeições', 1, 'vb', 1, 'SER.PAV', 'CC0003');
set session_replication_role = origin;
select pg_temp.como('d');
do $$ begin
  begin perform compra_transicao('77777777-7777-7777-7777-7777777777c1', 'aprovar'); exception when others then
    if sqlerrm like 'Nota de alimentação sem período%' then raise notice 'OK  nota de alimentação sem período não é aprovada'; return; end if; raise; end;
  raise exception 'FALHA: nota de alimentação sem período deveria ser barrada';
end $$;
select pg_temp.confere((select count(*) > 0 and bool_and(pelo_ponto >= 0 and marmitas >= 0) from alim_marmitas_mapa((select id from o), '2026-12-01', '2026-12-31')), 'mapa de marmitas do período por fornecedor e refeição');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from alim_marmitas_mapa((select id from o), '2026-12-01', '2026-12-31')) and (select count(*) = 0 from he_acima_colab_mensal(array[(select id from o)], 2026)), 'financeiro não vê o mapa de marmitas nem as horas por colaborador');
reset role;
select pg_temp.confere(folha_base('inss', '{"premiacao":100,"gratificacao":50}') = 50 and folha_base('irrf', '{"premiacao":100,"gratificacao":50}') = 150, 'premiação tem rubrica e incidências próprias (por padrão sem INSS, com IRRF)');
select pg_temp.como('2'); select pg_temp.deve_falhar('select alim_ratear_nota(''77777777-7777-7777-7777-777777777777'')', 'ratear nota que já seguiu para aprovação');

-- 2. arredondamento na gravação
select pg_temp.como('d');
insert into lancamentos_custo (id, obra_id, data, servico, cc, origem, descricao, valor, quantidade, valor_unit) values ('1a1a1a1a-0000-0000-0000-000000000001', (select id from o), '2026-12-20', 'SER.PAV', 'CC0045', 'ajuste', 'Ajuste de exemplo', 10.126, 1.234567, 8.20304);
insert into producao (id, obra_id, data, servico, quantidade, unidade) values ('1a1a1a1a-0000-0000-0000-000000000002', (select id from o), '2026-12-20', 'SER.PAV', 3.141592, 'm³');
select pg_temp.confere((select valor = 10.13 and quantidade = 1.2346 and valor_unit = 8.203 from lancamentos_custo where id = '1a1a1a1a-0000-0000-0000-000000000001') and (select quantidade = 3.1416 from producao where id = '1a1a1a1a-0000-0000-0000-000000000002'), 'moeda gravada com 2 casas; quantidade e preço unitário com até 4');

-- 3. parâmetros com vigência
select pg_temp.confere(parametro_vigente((select id from o), 'leis_sociais_pct', '2026-12-15') = (select leis_sociais_pct from planejamentos where status = 'aprovado' and ano = 2026 order by versao desc limit 1), 'sem vigência cadastrada, vale o percentual do planejamento do ano');
insert into parametros_vigencia (obra_id, chave, valor, vigencia_ini) values ((select id from o), 'leis_sociais_pct', 88, '2027-01-01'), (null, 'densidade_cbuq', 2.4, '2027-01-01');
select pg_temp.confere(parametro_vigente((select id from o), 'leis_sociais_pct', '2027-02-10') = 88 and parametro_vigente((select id from o), 'leis_sociais_pct', '2026-12-15') <> 88 and parametro_vigente((select id from o), 'densidade_cbuq', '2027-03-01') = 2.4, 'com vigência, vale a partir da data; antes dela nada muda');
select pg_temp.como('2'); select pg_temp.deve_falhar('insert into parametros_vigencia (chave, valor, vigencia_ini) values (''lubrificante_pct'', 9, ''2027-01-01'')', 'ADM cadastrar parâmetro');
select pg_temp.como('d'); select pg_temp.confere(((folha_estimativa((select id from o), '2027-02-01'))->>'leis_sociais_pct')::numeric = 88, 'a estimativa da folha usa o percentual vigente no mês');

-- 4. frete esperado pela distância
select pg_temp.como('d');
reset role; set session_replication_role = replica;
insert into depositos (id, obra_id, nome) values ('dededede-0000-0000-0000-000000000001', (select id from o), 'Pátio de teste');
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-77777777777b', (select id from o), '55555555-5555-5555-5555-555555555555', '903', '2026-12-12', 'aprovada', 'Material');
insert into compra_itens (compra_id, insumo_id, descricao, quantidade, unidade, valor_unit, servico, cc, deposito_id) select '77777777-7777-7777-7777-77777777777b', id, 'Material', 100, 'un', 10, 'SER.PAV', 'CC0045', 'dededede-0000-0000-0000-000000000001' from insumos limit 1;
set session_replication_role = origin; select pg_temp.como('d');
insert into frete_rotas (obra_id, fornecedor_id, deposito_id, distancia_km, dt_fixa_km, preco_km) values ((select id from o), '55555555-5555-5555-5555-555555555555', 'dededede-0000-0000-0000-000000000001', 12, 20, 0.5);
select pg_temp.confere((select frete = 100 * 20 * 0.5 from frete_esperado((select id from o), '2026-12-01', '2026-12-31')), 'frete esperado = quantidade × maior entre a distância (12 km) e a DT fixa (20 km) × preço por km');
\echo ACEITE PENDENTES 2: TODOS OS TESTES PASSARAM
