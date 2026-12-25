-- Teste de aceite: fichas de controle que movimentam o estoque. A ficha de saídas de óleo de queima baixa do depósito e a de
-- retirada de areia dá entrada, com a ficha como origem; reabrir a conferência desfaz; sem insumo e depósito a ficha continua
-- só de controle; as outras fichas não aceitam esse movimento direto.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000a','apontador','Apontador Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into insumos (id, codigo, descricao, unidade, estoque) values ('aaaaaaaa-0000-0000-0000-000000000001', 'T-OLEOQ', 'Óleo de queima', 'L', true), ('aaaaaaaa-0000-0000-0000-000000000002', 'T-AREIA', 'Areia lavada', 'm³', true),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'T-SEMEST', 'Material sem controle de estoque', 'un', false);
insert into depositos (id, obra_id, nome, tipo) select 'bbbbbbbb-0000-0000-0000-000000000001', id, 'Tanque de óleo da usina', 'Tanque' from o;
insert into depositos (id, obra_id, nome, tipo) select 'bbbbbbbb-0000-0000-0000-000000000002', id, 'Pátio de areia', 'Pátio' from o;
insert into obras (id, codigo, nome) values ('cccccccc-0000-0000-0000-000000000001', 'OUTRA-1', 'Outra obra');
insert into depositos (id, obra_id, nome, tipo) values ('bbbbbbbb-0000-0000-0000-000000000009', 'cccccccc-0000-0000-0000-000000000001', 'Depósito de outra obra', 'Pátio');

select pg_temp.como('c');
-- 1) óleo de queima: saída
insert into fichas (id, obra_id, tipo, data, servico) select 'dddddddd-0000-0000-0000-000000000001', id, 'oleo_queima', hoje_br(), 'SER.CBUQ' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-000000000001', 1, '{"placa":"ABC1D23","litros":200}'), ('dddddddd-0000-0000-0000-000000000001', 2, '{"placa":"DEF4G56","litros":150}');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000001', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000001","deposito_id":"bbbbbbbb-0000-0000-0000-000000000001","quantidade":350}]}')$$, 'óleo de queima com quantidade positiva (seria entrada)');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000001', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000001","deposito_id":"bbbbbbbb-0000-0000-0000-000000000009","quantidade":-350}]}')$$, 'depósito de outra obra');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000001', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000003","deposito_id":"bbbbbbbb-0000-0000-0000-000000000001","quantidade":-350}]}')$$, 'insumo que não é controlado em estoque');
select pg_temp.confere((select not conferida from fichas where id = 'dddddddd-0000-0000-0000-000000000001'), 'as recusas não deixam a ficha conferida pela metade');
select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000001', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000001","deposito_id":"bbbbbbbb-0000-0000-0000-000000000001","quantidade":-350}]}');
select pg_temp.confere((select conferida and producao_id is null from fichas where id = 'dddddddd-0000-0000-0000-000000000001'), 'ficha de óleo de queima conferida, sem lançamento na produção');
select pg_temp.confere((select count(*) = 1 and min(quantidade) = -350 and min(tipo) = 'ficha' and min(data) = hoje_br() from est_mov where ficha_id = 'dddddddd-0000-0000-0000-000000000001'), 'saída de 350 L gravada com a ficha como origem');
select pg_temp.confere((select saldo = -350 from v_estoque_saldo where deposito_id = 'bbbbbbbb-0000-0000-0000-000000000001' and insumo_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'saldo do tanque reflete a saída');
select pg_temp.confere((select count(*) = 1 from v_estoque_mov where origem = 'ficha' and quantidade = -350 and documento like 'Ficha de saídas de óleo de queima%'), 'o movimento aparece no extrato do estoque com a origem “ficha”');
-- reabrir desfaz
select ficha_reabrir('dddddddd-0000-0000-0000-000000000001');
select pg_temp.confere((select count(*) = 0 from est_mov where ficha_id = 'dddddddd-0000-0000-0000-000000000001'), 'reabrir a conferência desfaz o movimento de estoque');
select pg_temp.confere((select coalesce(sum(saldo), 0) = 0 from v_estoque_saldo where insumo_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'e o saldo volta ao que era');
-- sem insumo e depósito: só controle, como antes
select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000001', 0, 'un', null, '{}');
select pg_temp.confere((select conferida from fichas where id = 'dddddddd-0000-0000-0000-000000000001') and (select count(*) = 0 from est_mov where tipo = 'ficha'), 'sem insumo e depósito a ficha é só de controle');

-- 2) areia: entrada
insert into fichas (id, obra_id, tipo, data, servico) select 'dddddddd-0000-0000-0000-000000000002', id, 'areia', hoje_br(), 'SER.PAV' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-000000000002', 1, '{"ticket":"TK-1","volume":12.5}');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000002', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000002","deposito_id":"bbbbbbbb-0000-0000-0000-000000000002","quantidade":-12.5}]}')$$, 'areia com quantidade negativa (seria saída)');
select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000002', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000002","deposito_id":"bbbbbbbb-0000-0000-0000-000000000002","quantidade":12.5}]}');
select pg_temp.confere((select saldo = 12.5 from v_estoque_saldo where deposito_id = 'bbbbbbbb-0000-0000-0000-000000000002' and insumo_id = 'aaaaaaaa-0000-0000-0000-000000000002'), 'entrada de 12,5 m³ de areia no pátio');

-- 3) as outras fichas não movimentam o estoque direto
insert into fichas (id, obra_id, tipo, data, servico) select 'dddddddd-0000-0000-0000-000000000003', id, 'pesagem', hoje_br(), 'SER.PAV' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-000000000003', 1, '{"placa":"ABC1D23","bruto":30,"tara":12}');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000003', 0, 'un', null, '{"estoque":[{"insumo_id":"aaaaaaaa-0000-0000-0000-000000000002","deposito_id":"bbbbbbbb-0000-0000-0000-000000000002","quantidade":18}]}')$$, 'ficha de pesagem com movimento direto de estoque');

-- 4) quem não confere ficha não movimenta o estoque por ela; e ninguém grava direto na tabela
select pg_temp.como('a');
select pg_temp.deve_falhar($$select ficha_conferir_ext('dddddddd-0000-0000-0000-000000000003', 0, 'un', null, '{}')$$, 'apontador conferir ficha');
select pg_temp.como('c');
select pg_temp.deve_falhar($$insert into est_mov (obra_id, deposito_id, insumo_id, tipo, quantidade) select id, 'bbbbbbbb-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000002', 'ficha', 5 from o$$, 'gravar movimento de estoque direto na tabela');
-- ficha conferida não é excluída sem reabrir; reaberta, o movimento sai e a ficha pode ser excluída
select pg_temp.deve_falhar($$select excluir_com_motivo('fichas', 'dddddddd-0000-0000-0000-000000000002', 'teste de aceite')$$, 'excluir ficha conferida que movimentou o estoque');
select ficha_reabrir('dddddddd-0000-0000-0000-000000000002');
select excluir_com_motivo('fichas', 'dddddddd-0000-0000-0000-000000000002', 'teste de aceite');
select pg_temp.confere((select count(*) = 0 from est_mov where tipo = 'ficha'), 'depois de reabrir e excluir, não sobra movimento de estoque da ficha');
\echo ACEITE FICHAS ESTOQUE: TODOS OS TESTES PASSARAM
