-- Teste de aceite da revisão contra a especificação, seção 6: prazo de validação do checklist conta do envio ao dono,
-- consumo de veículo por odômetro em km/L (igual ao padrão do cadastro) e última medição com o checklist de saída. Tudo em transação com rollback.
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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
select pg_temp.root();
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
update obras set chk_prazo_dias = 5, consumo_desvio_pct = 10 where id = (select id from o);

select pg_temp.como('d');
insert into equipamentos (codigo, descricao, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc, locador, medidor, consumo_padrao) values
  ('RV-CAM','Caminhão de exemplo','alugado',100,'hora',0,(select id from o),'SER.PAV','CC0033','Locadora de exemplo','odometro',3),
  ('RV-BOM','Caminhão econômico','alugado',100,'hora',0,(select id from o),'SER.PAV','CC0033','Locadora de exemplo','odometro',3),
  ('RV-ESC','Escavadeira de exemplo','alugado',150,'hora',0,(select id from o),'SER.PAV','CC0033','Locadora de exemplo','horimetro',20);
select pg_temp.root();
update equip_alocacoes set de = '2026-10-01' where equipamento_id in (select id from equipamentos where codigo like 'RV-%');
set session_replication_role = replica;
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque, validacao, enviado_em, finalizado_em)
  select obra_id, id, 'entrada', '2026-10-01 12:00+00', 100, 'finalizado', '1/4', 'pendente', now() - interval '30 days', now() - interval '30 days' from equipamentos where codigo like 'RV-%';
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque, validacao, enviado_em, finalizado_em)
  select obra_id, id, 'saida', '2026-10-20 12:00+00', 5000, 'finalizado', '1/4', 'pendente', now() - interval '10 days', now() - interval '10 days' from equipamentos where codigo = 'RV-ESC';
set session_replication_role = origin;

-- 1) checklist finalizado e nunca enviado: continua aguardando, mesmo com o prazo vencido
select pg_temp.confere((select bool_and(chk_situacao(c, 5) = 'pendente') from chk c where c.equipamento_id in (select id from equipamentos where codigo like 'RV-%')), 'checklist finalizado há mais de 5 dias e nunca enviado ao dono não vira “validado por falta de resposta”');
-- registrar o envio faz o prazo correr a partir dele
select pg_temp.como('a');
select chk_registrar_envio(id) from chk where tipo = 'entrada' and equipamento_id = (select id from equipamentos where codigo = 'RV-CAM');
select pg_temp.confere((select chk_situacao(c, 5) = 'pendente' and c.link_enviado_em is not null and c.enviado_em > now() - interval '1 minute' from chk c where c.tipo = 'entrada' and c.equipamento_id = (select id from equipamentos where codigo = 'RV-CAM')), 'registrado o envio, o prazo começa a contar da data do envio');
select pg_temp.root();
update chk set enviado_em = now() - interval '6 days', link_enviado_em = now() - interval '6 days' where tipo = 'entrada' and equipamento_id = (select id from equipamentos where codigo = 'RV-CAM');
select pg_temp.confere((select chk_situacao(c, 5) = 'sem_resposta' from chk c where c.tipo = 'entrada' and c.equipamento_id = (select id from equipamentos where codigo = 'RV-CAM')), 'enviado há 6 dias sem resposta: validado por falta de resposta');
select pg_temp.confere((select chk_situacao(c, 7) = 'pendente' from chk c where c.tipo = 'entrada' and c.equipamento_id = (select id from equipamentos where codigo = 'RV-CAM')), 'com prazo de 7 dias, o mesmo checklist ainda aguarda o dono');

-- 2) consumo do veículo por odômetro em km/L, comparável com o padrão do cadastro (3 km/L)
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, km, litros, abast_origem) select (select id from o), id, '2026-10-05', 'SER.PAV', 8, 500, 250, 'posto' from equipamentos where codigo = 'RV-CAM';   -- 2 km/L: gasta mais que o padrão
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, km, litros, abast_origem) select (select id from o), id, '2026-10-05', 'SER.PAV', 8, 700, 200, 'posto' from equipamentos where codigo = 'RV-BOM';   -- 3,5 km/L: dentro
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, litros, abast_origem) select (select id from o), id, '2026-10-05', 'SER.PAV', 10, 250, 'posto' from equipamentos where codigo = 'RV-ESC';        -- 25 L/h: acima de 20
select pg_temp.como('d');
select pg_temp.confere((select consumo = 2 and consumo_padrao = 3 from rel_equipamentos((select id from o), '2026-10-01', '2026-10-31') where codigo = 'RV-CAM'), 'caminhão: 500 km ÷ 250 L = 2 km/L, na unidade do padrão (3 km/L)');
select pg_temp.confere((select consumo = 3.5 from rel_equipamentos((select id from o), '2026-10-01', '2026-10-31') where codigo = 'RV-BOM'), 'caminhão econômico: 700 km ÷ 200 L = 3,5 km/L');
select pg_temp.confere((select consumo = 25 from rel_equipamentos((select id from o), '2026-10-01', '2026-10-31') where codigo = 'RV-ESC'), 'escavadeira continua em L/h: 250 L ÷ 10 h = 25');
select pg_temp.confere((select (rel_painel((select id from o), '2026-10-01', '2026-10-31')->'pendencias'->>'consumo_acima')::int = 2), 'pendência “consumo fora do padrão”: conta o caminhão de 2 km/L e a escavadeira de 25 L/h, não o econômico');

-- 3) última medição: o checklist de saída vai ao dono antes de fechar
select pg_temp.como('a'); select equip_fechar_medicao((select id from o), '2026-10-01'); select equip_medicao_gerar((select id from o), '2026-10-01');
select pg_temp.confere((select chk_saida is not null from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-ESC')), 'a medição do equipamento que saiu aponta o checklist de saída');
update equip_medicoes set documento = 'FAT 9', anexo_path = 'x/locacao/y/fat.pdf' where status = 'rascunho' and equipamento_id in (select id from equipamentos where codigo in ('RV-ESC','RV-CAM'));
select pg_temp.confere(pg_temp.msg($$select equip_medicao_transicao(id, 'enviar') from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-ESC')$$) like 'Esta é a última medição do equipamento na obra: envie antes o checklist de saída%', 'última medição não segue enquanto o checklist de saída não foi enviado ao dono');
select pg_temp.confere(pg_temp.msg($$select equip_medicao_transicao(id, 'enviar') from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-CAM')$$) = 'sem erro', 'medição de equipamento que continua na obra segue normalmente');
select chk_registrar_envio(id) from chk where tipo = 'saida' and equipamento_id = (select id from equipamentos where codigo = 'RV-ESC');
select pg_temp.confere(pg_temp.msg($$select equip_medicao_transicao(id, 'enviar') from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-ESC')$$) = 'sem erro', 'enviado o checklist ao dono, a última medição segue para aprovação');
-- o dono contesta: o diretor só aprova registrando como a contestação foi tratada
select pg_temp.root();
select chk_responder((select token from chk where tipo = 'saida' and equipamento_id = (select id from equipamentos where codigo = 'RV-ESC')), false, 'O pneu traseiro saiu da obra cortado.');
select pg_temp.como('e'); select equip_medicao_transicao(id, 'aprovar') from equip_medicoes where status = 'aguardando_engenheiro' and equipamento_id = (select id from equipamentos where codigo = 'RV-ESC');
select pg_temp.como('d');
select pg_temp.confere(pg_temp.msg($$select equip_medicao_transicao(id, 'aprovar') from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-ESC')$$) like 'O dono contestou o checklist de saída%', 'checklist de saída contestado: o diretor não aprova a última medição sem justificar');
select equip_medicao_transicao(id, 'aprovar', 'Pneu descontado na fatura, de acordo com o locador.') from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-ESC');
select pg_temp.confere((select status = 'aprovada' and motivo = 'Checklist de saída contestado: Pneu descontado na fatura, de acordo com o locador.' from equip_medicoes where equipamento_id = (select id from equipamentos where codigo = 'RV-ESC')), 'com a justificativa, a medição é aprovada e o registro fica na medição');
rollback;
\echo ACEITE REVISÃO EQUIPAMENTOS: TODOS OS TESTES PASSARAM
