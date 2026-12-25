-- Teste de aceite: o fechamento do mês cobra a justificativa da sobra de material (comprado diferente do aplicado).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_fichas_pesagem_cbuq.sql
\o
-- situação: a ficha de pesagem do teste anterior ficou só de controle; gera de novo as entradas (33 t de brita compradas, nada aplicado)
select pg_temp.como('c');
select ficha_reabrir('dddddddd-0000-0000-0000-0000000000b1');
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000b1', 0, 'un', null, '{"ticket_cab":{"fornecedor_id":"55555555-5555-5555-5555-555555555555","insumo_id":"aaaaaaaa-0000-0000-0000-0000000000b1","deposito_id":"bbbbbbbb-0000-0000-0000-0000000000b1"},"tickets":[{"ticket":"T-501","quantidade":18},{"ticket":"T-502","quantidade":15}]}');
select pg_temp.confere((select count(*) = 1 and bool_and(codigo = 'T-BRITA1' and comprado = 33 and aplicado = 0) from est_sem_justificativa((select id from o), hoje_br()) where codigo = 'T-BRITA1'), 'brita comprada e não aplicada aparece sem justificativa');
select pg_temp.confere(exists (select 1 from unnest(fechar_pendencias((select id from o), hoje_br())) x where x like 'Material comprado diferente do aplicado%T-BRITA1%'), 'o fechamento do mês lista a sobra de material sem justificativa');
-- justificada, a pendência some
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select id, date_trunc('month', hoje_br())::date, 'aaaaaaaa-0000-0000-0000-0000000000b1', 'Estoque de segurança de brita para a próxima frente.' from o;
select pg_temp.confere((select count(*) = 0 from est_sem_justificativa((select id from o), hoje_br()) where codigo = 'T-BRITA1'), 'com a justificativa, o material sai da lista');
select pg_temp.confere(not exists (select 1 from unnest(fechar_pendencias((select id from o), hoje_br())) x where x like '%T-BRITA1%'), 'e o fechamento deixa de cobrar esse material');
-- regra desligada: o fechamento não olha o estoque
reset role; delete from est_justificativas where insumo_id = 'aaaaaaaa-0000-0000-0000-0000000000b1';
select pg_temp.como('d');
select pg_temp.confere(exists (select 1 from unnest(fechar_pendencias((select id from o), hoje_br())) x where x like 'Material comprado%'), 'sem a justificativa a cobrança volta');
insert into regras (chave, obra_id, valor) select 'fechar_cobra_sobra_material', id, 'false'::jsonb from o;
select pg_temp.confere(not exists (select 1 from unnest(fechar_pendencias((select id from o), hoje_br())) x where x like 'Material comprado%'), 'regra desligada para a obra: o fechamento não cobra a sobra de material');
-- perfil sem acesso não vê a lista
select pg_temp.como('a');
select pg_temp.confere((select count(*) = 0 from est_sem_justificativa((select id from o), hoje_br())), 'apontador não lê a lista de materiais sem justificativa');
reset role;
\echo ACEITE FECHAMENTO E SOBRA DE MATERIAL: TODOS OS TESTES PASSARAM
