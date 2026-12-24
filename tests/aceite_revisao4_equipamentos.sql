-- Teste de aceite da revisão 4: equipamentos, medição de locação, cartão combustível e compras (DEMO-001). Tudo em transação com rollback.
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-00000000000b','adm@teste');
grant usage on schema public, auth to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,true) $$;
create function pg_temp.root() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true) $$;
create function pg_temp.msg(q text) returns text language plpgsql as $$ begin execute q; return 'sem erro'; exception when others then return sqlerrm; end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000b','adm','Adm Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select pg_temp.root();
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table s2 as select codigo from servicos where codigo <> 'SER.PAV' order by 1 limit 1; grant select on s2 to authenticated;

-- equipamentos fictícios: alugado por hora (garantia 200 h, franquia 0), próprio mensal e alugado com checklist noturno
select pg_temp.como('d');
insert into equipamentos (codigo, descricao, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc, parada_franquia_h, locador) values ('R4-HOR','Escavadeira de exemplo','alugado',150,'hora',200,(select id from o),'SER.PAV','CC0033',0,'Locadora de exemplo');
insert into equipamentos (codigo, descricao, propriedade, valor, valor_unidade, obra_id, servico, cc, locador) values ('R4-MES','Rolo de exemplo','proprio',30000,'mes',(select id from o),'SER.PAV','CC0033',null),
  ('R4-SAI','Rolo que sai','proprio',30000,'mes',(select id from o),'SER.PAV','CC0033',null), ('R4-TZ','Rolo do turno da noite','alugado',100,'hora',(select id from o),'SER.PAV','CC0033','Locadora de exemplo');
select pg_temp.root();
update equip_alocacoes set de = '2026-10-01' where equipamento_id in (select id from equipamentos where codigo in ('R4-HOR','R4-SAI'));
-- R4-MES: entrou em 10/10 e trocou de serviço em 20/10 (o dia 20 aparece nas duas alocações)
update equip_alocacoes set de = '2026-10-10', ate = '2026-10-20' where equipamento_id = (select id from equipamentos where codigo = 'R4-MES');
insert into equip_alocacoes (equipamento_id, obra_id, servico, de) select id, obra_id, (select codigo from s2), '2026-10-20' from equipamentos where codigo = 'R4-MES';
set session_replication_role = replica;
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque) select obra_id, id, 'entrada', '2026-10-01 12:00+00', 100, 'finalizado', '1/4' from equipamentos where codigo in ('R4-HOR','R4-SAI');
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque) select obra_id, id, 'entrada', '2026-10-10 12:00+00', 100, 'finalizado', '1/4' from equipamentos where codigo = 'R4-MES';
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque) select obra_id, id, 'saida', '2026-10-15 12:00+00', 200, 'finalizado', 'cheio' from equipamentos where codigo = 'R4-SAI';
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque) select obra_id, id, 'entrada', '2026-10-03 22:30-03', 100, 'finalizado', '1/4' from equipamentos where codigo = 'R4-TZ';
set session_replication_role = origin;

-- 9. preço do alugado já cadastrado: só o diretor
select pg_temp.como('a');
select pg_temp.confere(pg_temp.msg($$update equipamentos set valor = 999 where codigo = 'R4-HOR'$$) like 'Valor, unidade, garantia%', 'ADM de equipamentos não muda o valor de locação do alugado já cadastrado');
select pg_temp.confere(pg_temp.msg($$update equipamentos set descricao = 'Escavadeira de exemplo 2' where codigo = 'R4-HOR'$$) = 'sem erro', 'os demais campos do alugado continuam livres');
-- 8. fuso: checklist de entrada às 22h30 de 03/10 vale para o apontamento do dia 03/10
select pg_temp.confere(pg_temp.msg($$insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select (select id from o), id, '2026-10-03', 'SER.PAV', 8 from equipamentos where codigo = 'R4-TZ'$$) = 'sem erro', 'checklist feito à noite libera o apontamento do mesmo dia (fuso de Brasília)');
-- 10. negativos e parada sem motivo
select pg_temp.confere(pg_temp.msg($$insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select (select id from o), id, '2026-10-04', 'SER.PAV', -5 from equipamentos where codigo = 'R4-TZ'$$) like '%violates check constraint%', 'horas negativas recusadas');
select pg_temp.confere(pg_temp.msg($$insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas) select (select id from o), id, '2026-10-04', 'SER.PAV', 2, 6 from equipamentos where codigo = 'R4-TZ'$$) like '%equip_apontamentos_parada_motivo%', 'parada sem motivo recusada');
-- apontamentos do alugado por hora: 120 h + 40 h com 20 h paradas por chuva e 6 h por manutenção
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select (select id from o), id, d::date, 'SER.PAV', 8 from equipamentos, generate_series('2026-10-01'::date, '2026-10-15', '1 day') d where codigo = 'R4-HOR';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas, motivo_parada) select (select id from o), id, d::date, (select codigo from s2), 8, 4, 'Chuva' from equipamentos, generate_series('2026-10-16'::date, '2026-10-20', '1 day') d where codigo = 'R4-HOR';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas, motivo_parada) select (select id from o), id, '2026-10-21', 'SER.PAV', 0, 6, 'Manutenção' from equipamentos where codigo = 'R4-HOR';
-- 4. saída em 15/10 pelo "Movimentar": a linha de saída não soma dia à obra
select pg_temp.como('d'); select equip_mover((select id from equipamentos where codigo = 'R4-SAI'), null, null, 200, '2026-10-15');
select pg_temp.confere((select count(*) = 1 and bool_and(obra_id is null) from equip_alocacoes where equipamento_id = (select id from equipamentos where codigo = 'R4-SAI') and de = ate), 'a saída fica no histórico sem obra');
select pg_temp.como('a'); select equip_fechar_medicao((select id from o), '2026-10-01');
select pg_temp.como('d');
select pg_temp.confere((select sum(valor) = round(30000 * round(15 / 31.0, 4), 2) from lancamentos_custo where ref = 'MED-EQ 10/2026' and descricao like 'R4-SAI%'), 'mensal de 01 a 15/10: 15 dias de 31 (o dia da saída não conta duas vezes)');
select pg_temp.confere((select sum(valor) = round(30000 * round(22 / 31.0, 4), 2) from lancamentos_custo where ref = 'MED-EQ 10/2026' and descricao like 'R4-MES%'), 'mensal de 10 a 31/10 com troca de serviço no dia 20: 22 dias de 31');
select pg_temp.confere((select sum(valor) = 30000 from lancamentos_custo where ref = 'MED-EQ 10/2026' and descricao like 'R4-HOR%'), 'por hora: 160 h trabalhadas, paga a garantia de 200 h × 150');
-- 1. sem medição de locação aprovada não há conta a pagar ao locador
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'locacao' and descricao like '%R4-HOR%'), 'custo gerado sem medição de locação: nenhuma conta a pagar ao locador');
select pg_temp.como('a'); select equip_medicao_gerar((select id from o), '2026-10-01');
-- 5. desconto só pelas horas de manutenção
select pg_temp.confere((select horas_paradas = 26 and desc_paradas = 900 and obs like 'Desconto por parada mecânica: 6 h%' from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'R4-HOR')), 'desconto sugerido: 6 h de manutenção × 150 (as 20 h de chuva não entram)');
select equip_medicao_transicao(id, 'cancelar', 'Teste de cancelamento') from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'R4-HOR');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'locacao' and descricao like '%R4-HOR%'), 'medição cancelada não libera a conta a pagar');
select pg_temp.como('a'); select equip_medicao_gerar((select id from o), '2026-10-01');
update equip_medicoes set documento = 'FAT 1', anexo_path = 'x/locacao/y/fat.pdf' where status = 'rascunho' and equipamento_id = (select id from equipamentos where codigo = 'R4-HOR');
select equip_medicao_transicao(id, 'enviar') from equip_medicoes where status = 'rascunho' and equipamento_id = (select id from equipamentos where codigo = 'R4-HOR');
select pg_temp.como('e'); select equip_medicao_transicao(id, 'aprovar') from equip_medicoes where status = 'aguardando_engenheiro';
select pg_temp.como('d'); select equip_medicao_transicao(id, 'aprovar') from equip_medicoes where status = 'aguardando_diretor';
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 1 and sum(valor) = 29100 from fin_titulos() where origem = 'locacao' and descricao like '%R4-HOR%'), 'aprovada, a conta a pagar sai pelo valor final (30.000 − 900)');
-- 2. custo da medição não é alterado à mão
select pg_temp.como('c');
select pg_temp.confere(pg_temp.msg($$update lancamentos_custo set valor = 1 where ref = 'MED-EQ 10/2026' and descricao like 'R4-HOR%'$$) like 'O custo de equipamentos vem da medição%', 'controller não altera o custo de locação');
select pg_temp.confere(pg_temp.msg($$update lancamentos_custo set cancelado = true, cancelado_motivo = 'x' where ref = 'MED-EQ 10/2026' and descricao like 'R4-HOR%'$$) like 'O custo de equipamentos vem da medição%', 'nem cancela');
-- 16. horas do comparativo pelo período da medição
select pg_temp.confere((select sum(horas_real) >= 168 from equip_plan_real((select id from o), '2026-10-01')), 'planejado × realizado soma as horas do período da medição');

-- 6 e 12. cartão × apontado e preço médio do diesel pela unidade de consumo
select pg_temp.root();
update insumos set combustivel = true, estoque = true, fator_conversao = 1000 where id = (select id from insumos order by codigo limit 1);
insert into depositos (obra_id, nome, insumo_id) values ((select id from o), 'Tanque de exemplo', (select id from insumos order by codigo limit 1));
insert into fornecedores (id, razao, cnpj) values ('66666666-6666-6666-6666-666666666604', 'Distribuidora de exemplo', '22.333.444/0001-81');
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777704', (select id from o), '66666666-6666-6666-6666-666666666604', 'D-1', '2026-10-02', 'aprovada', 'Diesel');
insert into compra_itens (compra_id, insumo_id, descricao, quantidade, unidade, valor_unit, servico, cc, deposito_id) values ('77777777-7777-7777-7777-777777777704', (select id from insumos order by codigo limit 1), 'Diesel', 5, 'm3', 6000, 'SER.PAV', 'CC0033', (select id from depositos where nome = 'Tanque de exemplo'));
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, litros, abast_origem, deposito_id) select (select id from o), id, '2026-10-22', 'SER.PAV', 0, 500, 'tanque', (select id from depositos where nome = 'Tanque de exemplo') from equipamentos where codigo = 'R4-HOR';
select comb_importar((select id from o), 'exemplo.csv', '[{"data":"2026-10-23","hora":"10:00","placa":"R4-HOR","litros":100,"valor":600,"chave":"r4-1"}]');
select comb_para_apontamento((select id from comb_cartao where chave = 'r4-1'));
select pg_temp.confere((select litros_cartao = 100 and litros_apontados = 100 and diferenca = 0 from comb_conferencia((select id from o), '2026-10-01', '2026-10-31') where equipamento like 'R4-HOR%'), 'conferência do cartão ignora os 500 L do tanque');
select pg_temp.confere((select preco_litro = 6 and preco_litro = diesel_preco((select id from o), '2026-10-31') from equip_custos((select id from o), '2026-10-01', '2026-10-31') where equipamento_id = (select id from equipamentos where codigo = 'R4-HOR')), 'preço médio do diesel em R$/L (5 m³ a 6.000 = 6,00), igual ao do acerto com o locador');

-- 17. histórico de movimentação só das obras do usuário
select pg_temp.root(); insert into obras (id, codigo, nome) values ('0b0a0000-0000-0000-0000-000000000004', 'DEMO-R4', 'Obra fictícia da revisão 4');
insert into equip_alocacoes (equipamento_id, obra_id, de) select id, '0b0a0000-0000-0000-0000-000000000004', '2026-01-01' from equipamentos where codigo = 'R4-TZ';
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from o));
select pg_temp.como('a'); select pg_temp.confere((select count(*) = 0 from equip_alocacoes where obra_id = '0b0a0000-0000-0000-0000-000000000004'), 'ADM de equipamentos não lê movimentação de obra a que não tem acesso');

-- 3 e 15. compras: rascunho em mês fechado e ADM de equipamentos
create function pg_temp.grava(p_id uuid, p_num text, p_comp text) returns uuid language sql as $$
  select compra_gravar(p_id, (select id from o), jsonb_build_object('fornecedor_id', '66666666-6666-6666-6666-666666666604', 'tipo_doc', 'NF-e', 'numero', p_num, 'serie', '1', 'data_emissao', '2026-09-25', 'obs', 'Nota de exemplo', 'competencia', p_comp),
    jsonb_build_array(jsonb_build_object('descricao', 'Material de exemplo', 'quantidade', 1, 'unidade', 'un', 'valor_unit', 500, 'servico', 'SER.PAV', 'cc', 'CC0045')),
    jsonb_build_array(jsonb_build_object('vencimento', '2027-01-10', 'valor', 500))) $$;
select pg_temp.como('b'); create temp table cp as select pg_temp.grava(null, 'R4-1', '') id; grant select on cp to authenticated;
update compras set anexo_path = 'x/y.pdf' where id = (select id from cp);
select pg_temp.root();
insert into fechamentos (obra_id, competencia, status) values ((select id from o), '2026-09-01', 'fechado');
create temp table antes as select coalesce(sum(valor), 0) v from v_custos where obra_id = (select id from o) and competencia = '2026-09-01'; grant select on antes to authenticated;
select pg_temp.como('a'); select pg_temp.confere(pg_temp.msg($$select compra_transicao((select id from cp), 'enviar')$$) = 'Compra não encontrada.', 'ADM de equipamentos não envia compra lançada por outra pessoa');
select pg_temp.como('b'); select pg_temp.confere(pg_temp.msg($$select compra_transicao((select id from cp), 'enviar')$$) like 'O mês de custo desta compra (09/2026) já está fechado%', 'rascunho com mês de custo fechado não é enviado');
select pg_temp.confere(pg_temp.msg($$select pg_temp.grava((select id from cp), 'R4-1', '2026-09-01')$$) like 'Mês fechado%', 'rascunho não pode ficar em mês fechado');
select pg_temp.grava((select id from cp), 'R4-1', '2026-12-01'); update compras set anexo_path = 'x/y.pdf' where id = (select id from cp);
select pg_temp.confere(compra_transicao((select id from cp), 'enviar') = 'aguardando_engenheiro', 'com o mês de custo em aberto, o rascunho é corrigido e enviado');
select pg_temp.como('d'); select pg_temp.confere((select coalesce(sum(valor), 0) = (select v from antes) from v_custos where obra_id = (select id from o) and competencia = '2026-09-01'), 'o custo do mês fechado não mudou');

-- 13. financeiro lê só a fatura da locação no bucket de equipamentos
select pg_temp.root();
select pg_temp.confere((select qual like '%financeiro%' and qual like '%locacao%' from pg_policies where schemaname = 'storage' and policyname = 'equip_sel'), 'policy do bucket libera ao financeiro a pasta da locação');
-- checklist de saída com leitura menor que a entrada
select pg_temp.confere((select pg_get_functiondef('chk_finalizar(uuid)'::regprocedure) like '%A leitura da saída é menor que a do checklist de entrada%'), 'checklist de saída confere a leitura com a da entrada');
rollback;
\echo ACEITE REVISÃO 4 · EQUIPAMENTOS E COMPRAS: TODOS OS TESTES PASSARAM
