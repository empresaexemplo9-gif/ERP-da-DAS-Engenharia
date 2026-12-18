-- Teste de aceite: regras configuráveis (segunda etapa obrigatória, nível do engenheiro, topografia, tipos de dia, alimentação,
-- "não se aplica" e custo desde o lançamento). Cenário de pessoal, DEMO-001.
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_pessoal2.sql
\o
select pg_temp.como('e'); select pg_temp.deve_falhar('insert into regras (chave, valor) values (''topografia_modo'', ''"bloqueia"'')', 'engenheiro gravar regra');
-- 1. segunda etapa obrigatória por perfil
select pg_temp.como('d');
select pg_temp.deve_falhar('insert into regras (chave, valor) values (''mfa_perfis'', ''["diretor"]'')', 'diretor exigir a segunda etapa do próprio perfil sem estar usando');
insert into regras (chave, valor) values ('mfa_perfis', '["engenheiro"]');
select pg_temp.como('e');
select pg_temp.confere(meu_perfil() = 'pendente' and (select count(*) = 0 from producao), 'engenheiro sem a segunda etapa fica sem acesso aos dados');
select pg_temp.confere(not acesso_obra((select id from o)) and not acesso_pessoal((select id from o)) and (select count(*) = 0 from he_acima_colab_mensal(array[(select id from o)], 2026)) and (select count(*) = 0 from ponto_dias) and (select count(*) = 0 from colaboradores), 'sem a segunda etapa, o acesso pela obra também fecha (ponto, pessoal e horas extras)');
select set_config('request.jwt.claims', '{"aal":"aal2"}', false);
select pg_temp.confere(meu_perfil() = 'engenheiro', 'com a segunda etapa feita, o perfil volta');
select set_config('request.jwt.claims', '', false);
select pg_temp.como('d'); delete from regras where chave = 'mfa_perfis';
-- 2. diretor aprovando o nível do engenheiro
reset role; set session_replication_role = replica;
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) select '7c7c7c7c-0000-0000-0000-000000000001', (select id from o), (select id from fornecedores limit 1), 'RC-1', '2026-12-10', 'aguardando_engenheiro', 'Compra de teste das regras';
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) select '7c7c7c7c-0000-0000-0000-000000000002', (select id from o), (select id from fornecedores limit 1), 'RC-2', '2026-12-11', 'rascunho', 'Rascunho de teste das regras';
insert into compra_itens (compra_id, descricao, quantidade, unidade, valor_unit, servico, cc) values ('7c7c7c7c-0000-0000-0000-000000000001', 'Material', 1, 'un', 100, 'SER.PAV', 'CC0045'), ('7c7c7c7c-0000-0000-0000-000000000002', 'Material', 1, 'un', 70, 'SER.PAV', 'CC0045');
set session_replication_role = origin;
select pg_temp.como('d'); insert into regras (chave, valor) values ('diretor_aprova_nivel_engenheiro', 'false');
do $$ begin
  begin perform compra_transicao('7c7c7c7c-0000-0000-0000-000000000001', 'aprovar'); exception when others then
    if sqlerrm like 'Pela regra da empresa, o nível do engenheiro%' then raise notice 'OK  com a regra desligada, o diretor não aprova o nível do engenheiro'; return; end if; raise; end;
  raise exception 'FALHA: diretor não deveria aprovar o nível do engenheiro';
end $$;
update regras set valor = 'true' where chave = 'diretor_aprova_nivel_engenheiro';
select pg_temp.confere(compra_transicao('7c7c7c7c-0000-0000-0000-000000000001', 'aprovar') is not null, 'com a regra ligada (padrão), o diretor aprova');
-- 3. custo desde o lançamento
select pg_temp.confere((select count(*) = 0 from v_custos where compra_id = '7c7c7c7c-0000-0000-0000-000000000002'), 'padrão: compra em rascunho não é custo');
insert into regras (chave, obra_id, valor) values ('custo_compra_desde_lancamento', (select id from o), 'true');
select pg_temp.confere((select count(*) = 1 and bool_and(pendente and valor = 70) from v_custos where compra_id = '7c7c7c7c-0000-0000-0000-000000000002'), 'com a regra, a compra em rascunho entra como custo pendente');
-- 4. topografia
insert into regras (chave, obra_id, valor) values ('topografia_modo', (select id from o), '"bloqueia"');
select pg_temp.como('e');
do $$ begin
  begin insert into producao (obra_id, data, servico, frente, quantidade, unidade) values ((select id from o), '2026-12-18', 'SER.PAV', 'Frente A', 10, 'm³'); exception when others then
    if sqlerrm like 'A topografia ainda não liberou%' then raise notice 'OK  produção em frente não liberada pela topografia é barrada'; return; end if; raise; end;
  raise exception 'FALHA: produção sem liberação deveria ser barrada';
end $$;
insert into frente_liberacoes (obra_id, servico, frente, data) values ((select id from o), 'SER.PAV', 'Frente A', '2026-12-17');
insert into producao (obra_id, data, servico, frente, quantidade, unidade) values ((select id from o), '2026-12-18', 'SER.PAV', 'Frente A', 10, 'm³');
select pg_temp.deve_falhar('insert into producao (obra_id, data, servico, frente, quantidade, unidade) values ((select id from o), ''2026-12-18'', ''SER.PAV'', ''Frente B'', 10, ''m³'')', 'outra frente continua sem liberação');
select pg_temp.como('2'); select pg_temp.deve_falhar('insert into frente_liberacoes (obra_id, servico, frente, data) values ((select id from o), ''SER.PAV'', ''Frente B'', ''2026-12-17'')', 'ADM registrar a liberação da topografia');
-- 5. ponto: tipo de dia restrito, teto de refeições, "não se aplica"
select pg_temp.como('d');
insert into regras (chave, valor) values ('ponto_tipos_restritos', '{"AB":["dp","diretor"]}'), ('alim_max_refeicoes_dia', '1'), ('admissao_na_perfis', '["dp"]');
create temp table pd as select d.id from ponto_dias d where d.obra_id = (select id from o) and d.tipo = 'T' and not ponto_travado(d.obra_id, d.data) order by d.data desc limit 1; grant select on pd to authenticated;
reset role; select pg_temp.confere((select count(*) = 1 from pd), 'cenário tem dia de ponto em período aberto');
select pg_temp.como('2');
select pg_temp.deve_falhar('update ponto_dias set tipo = ''AB'', entrada = null, saida = null where id = (select id from pd)', 'ADM lançar tipo de dia restrito ao DP');
select pg_temp.deve_falhar('update ponto_dias set cafe = true, almoco = true where id = (select id from pd)', 'duas refeições com teto de uma por dia');
update ponto_dias set cafe = false, almoco = true, lanche = false, jantar = false where id = (select id from pd);
select pg_temp.deve_falhar('insert into admissao_docs (colaborador_id, doc, nao_aplica) select id, 99, true from colaboradores where obra_id = (select id from o) limit 1', 'ADM marcar "não se aplica" quando a regra reserva ao DP');
-- 6. segunda parte: imposto próprio da obra, banco de horas por dia, pessoal para o controller, reequilíbrio e projetado pela projeção
select pg_temp.como('d');
create temp table ip as select imposto_pct((select id from o), '2026-12-01') v; grant select on ip to authenticated;
insert into regras (chave, obra_id, valor) values ('imposto_pct_obra', (select id from o), '7.25');
select pg_temp.confere(imposto_pct((select id from o), '2026-12-01') = 7.25, 'alíquota de imposto própria da obra vale sobre o módulo');
delete from regras where chave = 'imposto_pct_obra';
select pg_temp.confere(imposto_pct((select id from o), '2026-12-01') is not distinct from (select v from ip), 'sem a regra, volta o percentual de antes');
delete from regras where chave in ('alim_max_refeicoes_dia', 'ponto_tipos_restritos');
update ponto_config set banco_dias = '{0,1,1,1,1,1,0}' where obra_id = (select id from o);
select pg_temp.como('2');
update ponto_dias set entrada = '07:00', saida = '19:00', intervalo_min = 60, int_saida = null, int_volta = null where id = (select id from pd) and extract(dow from data) between 1 and 5;
reset role;
select pg_temp.confere((select extract(dow from data) not between 1 and 5 or (banco_h = 1 and he50 = horas_trab - 8 - 1) from ponto_dias where id = (select id from pd)), 'com a regra do dia da semana, a primeira hora extra vai para o banco e o resto é pago');
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000c','controller@teste') on conflict do nothing;
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from colaboradores), 'padrão: controller não vê o cadastro de pessoal');
select pg_temp.como('d'); insert into regras (chave, valor) values ('controller_ve_pessoal', 'true'), ('rd_projetado', '"projecao"');
select pg_temp.como('c'); select pg_temp.confere((select count(*) > 0 from colaboradores where obra_id = (select id from o)) and (select count(*) = 0 from colaborador_privado), 'com a regra, o controller vê o pessoal da obra, sem salário');
select pg_temp.confere((select count(*) >= 0 from rd_mes((select id from o), '2026-12-01')) and (select count(*) >= 0 from reequilibrio_simular((select id from o), '2027-06-01')), 'RD com projetado pela projeção e simulação de reequilíbrio respondem');
select pg_temp.como('3'); select pg_temp.deve_falhar('insert into negociacoes_preco (obra_id, descricao, preco_negociado) values ((select id from o), ''Brita'', 80)', 'financeiro registrar negociação de preço');
select pg_temp.como('e'); insert into negociacoes_preco (obra_id, descricao, preco_anterior, preco_negociado) values ((select id from o), 'Brita 1', 95, 88);
-- 7. fechamento: com a folha fechada, a pendência da folha some
select pg_temp.como('d');
select pg_temp.confere(array_to_string(fechar_pendencias((select id from o), '2026-12-01'), ' ') like '%folha%', 'ponto lançado e folha aberta: o fechamento aponta a folha');
reset role; set session_replication_role = replica;
insert into ponto_periodos (obra_id, competencia, status) values ((select id from o), '2026-12-01', 'folha_fechada') on conflict (obra_id, competencia) do update set status = 'folha_fechada';
set session_replication_role = origin;
select pg_temp.como('d');
select pg_temp.confere(coalesce(array_to_string(fechar_pendencias((select id from o), '2026-12-01'), ' '), '') not like '%folha%', 'folha fechada: o fechamento não pede mais ressalva por causa dela');
select pg_temp.como('a'); select pg_temp.confere((select count(*) = 0 from he_acima_colab_mensal(array[(select id from o)], 2026)) and (select count(*) = 0 from he_acima_mensal(array[(select id from o)], 2026)), 'perfil de equipamentos não vê horas extras por colaborador nem por equipe');
reset role;
select pg_temp.confere((select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'regra%' or p.proname in ('frente_liberada','fn_ponto_regras','fn_nivel_engenheiro')) and has_function_privilege('anon', p.oid, 'execute'))
  and (select count(*) = 0 from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity), 'regras fechadas a quem não entrou; toda tabela com controle de acesso');
\echo ACEITE REGRAS CONFIGURÁVEIS: TODOS OS TESTES PASSARAM
