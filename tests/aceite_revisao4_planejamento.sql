-- Teste de aceite da revisão 4: planejamento, produção, fichas, medição do cliente, contrato e terceiros (DEMO-001). Nada fica gravado.
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste') on conflict do nothing;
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
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- contrato de teste: índice, deságio, três itens e uma revisão nova vigente
update obras set data_base = '2025-01-01', desagio_pct = 7.5 where id = (select id from o);
insert into indices (grupo, mes, valor) values ('pav','2025-01-01',100),('pav','2031-01-01',103.333),('pav', date_trunc('month', current_date)::date, 100) on conflict (grupo, mes) do update set valor = excluded.valor;
select pg_temp.como('e');
insert into contrato_itens (id, obra_id, codigo, descricao, unidade, preco_unit, grupo_reajuste, servico) values
  ('bbbbbbbb-0000-0000-0000-000000000001', (select id from o), '9.1', 'Imprimação de teste', 'm²', 10, 'pav', 'SER.TSS'),
  ('bbbbbbbb-0000-0000-0000-000000000002', (select id from o), '9.2', 'Transporte de teste', 'm³·km', 2, 'pav', 'SER.TERRA'),
  ('bbbbbbbb-0000-0000-0000-000000000003', (select id from o), '9.3', 'Aterro de teste', 'm³', 10, 'pav', 'SER.DREN');
insert into contrato_revisoes (id, obra_id, numero, nome) values ('bbbbbbbb-0000-0000-0000-0000000000f1', (select id from o), 90, 'RPFO de teste');
insert into contrato_qtd (revisao_id, item_id, quantidade) select 'bbbbbbbb-0000-0000-0000-0000000000f1', id,
  case codigo when '9.1' then 100000 when '9.2' then 50000 when '9.3' then 5000 else 100 end from contrato_itens where obra_id = (select id from o);
update contrato_revisoes set data_aprovacao = '2030-12-01' where id = 'bbbbbbbb-0000-0000-0000-0000000000f1';

-- 2. faturamento do plano = medição da mesma quantidade (mesma ordem de arredondamento e deságio sobre o total)
insert into planejamentos (id, obra_id, ano, versao, nome) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from o), 2031, 1, 'Plano de teste');
insert into plan_servicos (id, plan_id, servico, unidade, quantidade, producao_dia, mes_inicio, inicio) values ('aaaaaaaa-0000-0000-0000-0000000000b1', 'aaaaaaaa-0000-0000-0000-000000000001', 'SER.TSS', 'm²', 1530, 10, 3, '2031-03-15');
select plan_faturamento('aaaaaaaa-0000-0000-0000-000000000001', 'saldo');
insert into medicoes (id, obra_id, competencia) values ('bbbbbbbb-0000-0000-0000-0000000000e1', (select id from o), '2031-01-01');
insert into medicao_itens values ('bbbbbbbb-0000-0000-0000-0000000000e1', 'bbbbbbbb-0000-0000-0000-000000000001', 100000);
select pg_temp.confere((select faturamento from plan_servicos where id = 'aaaaaaaa-0000-0000-0000-0000000000b1') = 955525.00
  and (select valor from v_faturamento where medicao_id = 'bbbbbbbb-0000-0000-0000-0000000000e1') = 955525.00, 'plano e medição: 100.000 × R$ 10,33 − 7,5% = R$ 955.525,00 nos dois');
select pg_temp.confere((select preco = 10.33 * 0.925 from plan_precos_itens('aaaaaaaa-0000-0000-0000-000000000001') where item_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 'preço do item com deságio sem arredondar ao centavo');
select plan_faturamento('aaaaaaaa-0000-0000-0000-000000000001', 'plano');
select pg_temp.confere((select faturamento from plan_servicos where id = 'aaaaaaaa-0000-0000-0000-0000000000b1') = round(trunc(1530 * 10.33, 2) * 0.925, 2), 'faturamento pela quantidade planejada com a mesma regra');
-- 11. reequilíbrio com deságio
select pg_temp.confere((select valor_atual = 925000.00 and valor_novo = 955525.00 and diferenca = 30525.00 from reequilibrio_simular((select id from o), '2031-01-15') where codigo = '9.1'), 'reequilíbrio aplica o deságio: 925.000 → 955.525');

-- 10. distribuição mensal fecha em 100% · 9. cópia leva a data de início
select plan_distribuir('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.confere((select sum(pct_custo) = 100 and sum(pct_fat) = 100 and count(*) = 7 from plan_dist where plan_servico_id = 'aaaaaaaa-0000-0000-0000-0000000000b1'), 'distribuição de 191,25 dias corridos em 7 meses soma 100%');
create temp table dup as select plan_duplicar('aaaaaaaa-0000-0000-0000-000000000001', 'Cópia') id;
select pg_temp.confere((select inicio = '2031-03-15' from plan_servicos where plan_id = (select id from dup)), 'cópia do plano leva a data de início do serviço');

-- 8. plano pelo saldo mantém o serviço cujo contrato está em outra unidade
reset role; select set_config('request.jwt.claim.sub', '', false);
set local session_replication_role = replica;
insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia) select id, 'SER.DREN', 't', 9000, 100 from planejamentos where obra_id = (select id from o) and status = 'aprovado' and ano = 2026;
set local session_replication_role = origin;
select pg_temp.como('e');
create temp table ns as select plan_do_saldo((select id from o), 2027) id;
select pg_temp.confere((select quantidade = 9000 and unidade = 't' from plan_servicos where plan_id = (select id from ns) and servico = 'SER.DREN'), 'serviço em t com saldo em m³ no contrato fica com a quantidade anterior');
select pg_temp.confere((select obs like '%Mantidos com a quantidade do plano anterior%SER.DREN%' from planejamentos where id = (select id from ns)), 'o plano novo lista os serviços não convertidos');

-- 1. sugestão da medição: só a produção até o fim do mês e sem o executado e não medido de mês posterior
select pg_temp.como('e');
insert into producao (obra_id, data, servico, item_id, quantidade, unidade, mes_previsto_medicao) values
  ((select id from o), '2031-01-10', 'SER.TSS', 'bbbbbbbb-0000-0000-0000-000000000001', 300, 'm²', null),
  ((select id from o), '2031-01-20', 'SER.TSS', 'bbbbbbbb-0000-0000-0000-000000000001', 200, 'm²', '2031-04-01'),
  ((select id from o), '2031-02-05', 'SER.TSS', 'bbbbbbbb-0000-0000-0000-000000000001', 400, 'm²', null);
select pg_temp.como('c');
select medicao_sugerir('bbbbbbbb-0000-0000-0000-0000000000e1');
select pg_temp.confere((select quantidade = 300 from medicao_itens where medicao_id = 'bbbbbbbb-0000-0000-0000-0000000000e1' and item_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 'sugestão de janeiro = 300 (fora os 200 previstos para abril e os 400 de fevereiro)');

-- 6. medição acima do saldo: padrão só avisa (a tela confirma); com a regra em "bloqueia" o banco recusa
update medicao_itens set quantidade = 150000 where medicao_id = 'bbbbbbbb-0000-0000-0000-0000000000e1' and item_id = 'bbbbbbbb-0000-0000-0000-000000000001';
select pg_temp.como('d'); insert into regras (chave, valor) values ('medicao_acima_saldo', '"bloqueia"');
select pg_temp.como('e');
select pg_temp.deve_falhar($$select medicao_aprovar('bbbbbbbb-0000-0000-0000-0000000000e1', 'NF 1', '2031-02-10')$$, 'aprovar 150.000 com RPFO de 100.000 e regra em bloqueia');
select pg_temp.como('d'); delete from regras where chave = 'medicao_acima_saldo';
select pg_temp.como('e'); select medicao_aprovar('bbbbbbbb-0000-0000-0000-0000000000e1', 'NF 1', '2031-02-10');
select pg_temp.confere((select status = 'aprovada' from medicoes where id = 'bbbbbbbb-0000-0000-0000-0000000000e1'), 'no padrão (avisa) o banco aceita a medição acima do saldo');

-- 4. ficha: unidade diferente da do item é recusada; viagens com item em m³·km lança o momento
select pg_temp.como('c');
insert into fichas (id, obra_id, tipo, data, servico, item_id, frente, cabecalho) values
  ('ffffffff-0000-0000-0000-000000000001', (select id from o), 'viagens', '2031-03-10', 'SER.TERRA', 'bbbbbbbb-0000-0000-0000-000000000003', 'F1', '{"capacidade":16.38,"dmt":4.6}'),
  ('ffffffff-0000-0000-0000-000000000002', (select id from o), 'viagens', '2031-03-11', 'SER.TERRA', 'bbbbbbbb-0000-0000-0000-000000000002', 'F1', '{"capacidade":16.38,"dmt":4.6}'),
  ('ffffffff-0000-0000-0000-000000000003', (select id from o), 'viagens', '2031-03-12', 'SER.TERRA', 'bbbbbbbb-0000-0000-0000-000000000001', 'F1', '{"capacidade":16.38,"dmt":4.6}'),
  ('ffffffff-0000-0000-0000-000000000004', (select id from o), 'topografia', '2031-03-09', 'SER.TSS', null, 'F2', '{}');
insert into ficha_linhas (ficha_id, ordem, dados) select f.id, g, '{"saida":"07:10"}' from fichas f, generate_series(1, 12) g where f.tipo = 'viagens' and f.data >= '2031-03-10';
select pg_temp.deve_falhar($$select ficha_conferir_ext('ffffffff-0000-0000-0000-000000000003', 196.56, 'm³', 'x', '{"momento":904.18}')$$, 'ficha em m³ ligada a item em m²');
select ficha_conferir_ext('ffffffff-0000-0000-0000-000000000001', 196.56, 'm³', 'x', '{"momento":904.18}');
select ficha_conferir_ext('ffffffff-0000-0000-0000-000000000002', 196.56, 'm³', 'x', '{"momento":904.18}');
select pg_temp.confere((select quantidade = 196.56 and unidade = 'm³' and momento = 904.18 from producao where data = '2031-03-10'), 'item em m³: a ficha lança o volume');
select pg_temp.confere((select quantidade = 904.18 and unidade = 'm³·km' and momento = 904.18 from producao where data = '2031-03-11'), 'item em m³·km: a ficha lança o momento de transporte');
select pg_temp.confere(un_norm('M3.km') = 'm3km' and un_norm('t·km') = 'tkm' and un_norm('m²') = 'm2', 'unidades comparadas sem sinal nem caixa');

-- 7. produção de ficha conferida não muda fora da ficha
select pg_temp.deve_falhar($$update producao set quantidade = 999 where data = '2031-03-10'$$, 'alterar a quantidade da produção de ficha conferida');
select pg_temp.deve_falhar($$select excluir_com_motivo('producao', (select id from producao where data = '2031-03-10'), 'teste')$$, 'excluir a produção de ficha conferida');
update producao set obs = 'observação livre' where data = '2031-03-10';
select ficha_reabrir('ffffffff-0000-0000-0000-000000000001');
select pg_temp.confere((select count(*) = 0 from producao where data = '2031-03-10'), 'reabrir a ficha retira o lançamento');

-- 12. ficha de topografia conferida pelo controller gera a liberação; reabrir retira
insert into ficha_linhas (ficha_id, ordem, dados) values ('ffffffff-0000-0000-0000-000000000004', 1, '{"estaca_ini":"100","estaca_fim":"120","liberado":"Imprimação"}'), ('ffffffff-0000-0000-0000-000000000004', 2, '{"estaca_ini":"120","estaca_fim":"130","cota":"512.3"}');
select ficha_conferir_ext('ffffffff-0000-0000-0000-000000000004', 0, 'un', 'x', '{}');
select pg_temp.confere((select count(*) = 1 and bool_and(servico = 'SER.TSS' and frente = 'F2' and estaca_ini = 100 and estaca_fim = 120 and data = '2031-03-09' and liberado_por = 'Controller Teste') from frente_liberacoes where ficha_id = 'ffffffff-0000-0000-0000-000000000004'), 'só a linha com serviço liberado vira liberação de frente');
select pg_temp.confere(frente_liberada((select id from o), 'SER.TSS', 'F2', '2031-03-10'), 'a frente passa a constar como liberada');
select ficha_reabrir('ffffffff-0000-0000-0000-000000000004');
select pg_temp.confere((select count(*) = 0 from frente_liberacoes where ficha_id = 'ffffffff-0000-0000-0000-000000000004'), 'reabrir a ficha de topografia retira a liberação');

-- medição de terceiro: quantidades trocadas numa chamada só
insert into fornecedores (id, razao, cnpj) values ('55555555-5555-5555-5555-555555555555', 'Subempreiteiro de exemplo', '11.222.333/0001-81');
insert into terc_contratos (id, obra_id, fornecedor_id, objeto, inicio) values ('cccccccc-0000-0000-0000-000000000001', (select id from o), '55555555-5555-5555-5555-555555555555', 'Drenagem', '2031-03-01');
insert into terc_itens (id, contrato_id, descricao, unidade, quantidade, preco, servico, cc) values ('cccccccc-0000-0000-0000-0000000000a1', 'cccccccc-0000-0000-0000-000000000001', 'Dreno', 'm', 1000, 20, 'SER.DREN', 'CC0047'), ('cccccccc-0000-0000-0000-0000000000a2', 'cccccccc-0000-0000-0000-000000000001', 'Boca', 'un', 10, 500, 'SER.DREN', 'CC0047');
insert into terc_medicoes (id, contrato_id, obra_id, competencia) values ('cccccccc-0000-0000-0000-0000000000b1', 'cccccccc-0000-0000-0000-000000000001', (select id from o), '2031-03-01');
select terc_medicao_gravar('cccccccc-0000-0000-0000-0000000000b1', '[{"item_id":"cccccccc-0000-0000-0000-0000000000a1","quantidade":400},{"item_id":"cccccccc-0000-0000-0000-0000000000a2","quantidade":2}]');
select terc_medicao_gravar('cccccccc-0000-0000-0000-0000000000b1', '[{"item_id":"cccccccc-0000-0000-0000-0000000000a1","quantidade":350},{"item_id":"cccccccc-0000-0000-0000-0000000000a2","quantidade":0}]');
select pg_temp.confere((select count(*) = 1 and sum(quantidade) = 350 from terc_medicao_itens where medicao_id = 'cccccccc-0000-0000-0000-0000000000b1'), 'gravar de novo substitui as quantidades e tira a que ficou em zero');
select pg_temp.deve_falhar($$select terc_medicao_gravar('cccccccc-0000-0000-0000-0000000000b1', '[{"item_id":"00000000-0000-0000-0000-000000000000","quantidade":5}]')$$, 'item inexistente não apaga as quantidades');
select pg_temp.confere((select sum(quantidade) = 350 from terc_medicao_itens where medicao_id = 'cccccccc-0000-0000-0000-0000000000b1'), 'depois da falha a medição continua como estava');
rollback;
\echo ACEITE REVISÃO 4 (PLANEJAMENTO, PRODUÇÃO, FICHAS, MEDIÇÕES): TODOS OS TESTES PASSARAM
