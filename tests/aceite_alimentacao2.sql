-- Teste de aceite: alimentação, complementos (exceção do dia, pedido diário, rateio por serviço e trava da nota) · DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
update folha_parametros set exemplo = false where ano = 2026;
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fornecedores (id, razao) values ('55555555-5555-5555-5555-555555555555', 'Restaurante de exemplo'), ('66666666-6666-6666-6666-666666666666', 'Marmitaria de exemplo');
delete from ponto_dias where data >= '2026-12-07';
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida, almoco) select obra_id, id, d, 'T', '07:00', '16:00', true from ids, (values ('2026-12-07'::date), ('2026-12-08'), ('2026-12-09')) v(d);
update ponto_dias set tipo = 'F', entrada = null, saida = null, almoco = false where data = '2026-12-09' and colaborador_id = (select id from ids where chapa = 'EX-03');

select pg_temp.como('2');
insert into alim_contratos (obra_id, fornecedor_id, refeicao, preco, inicio, modalidade, sigla) values ((select id from o), '55555555-5555-5555-5555-555555555555', 'almoco', 20, '2026-11-01', 'mesa', 'REX');
select pg_temp.deve_falhar('insert into alim_excecoes (obra_id, data, refeicao, fornecedor_id, preco, motivo) values ((select id from o), ''2026-12-08'', ''almoco'', ''66666666-6666-6666-6666-666666666666'', 30, '' '')', 'exceção sem motivo');
insert into alim_excecoes (obra_id, data, refeicao, fornecedor_id, preco, motivo) values ((select id from o), '2026-12-08', 'almoco', '66666666-6666-6666-6666-666666666666', 30, 'Restaurante fechado no dia');
select pg_temp.confere((select sum(qtd) filter (where fornecedor = 'Marmitaria de exemplo') = 3 and sum(valor) filter (where fornecedor = 'Marmitaria de exemplo') = 90
    and sum(qtd) filter (where fornecedor = 'Restaurante de exemplo') = 5 and sum(valor) filter (where fornecedor = 'Restaurante de exemplo') = 100
  from alim_mapa((select id from o), '2026-12-07', '2026-12-09')), 'exceção do dia 08/12: 3 almoços da outra empresa a R$ 30; nos demais dias vale a regra (5 × R$ 20)');
select pg_temp.confere((select count(*) = 1 and bool_and(qtd = 2 and sigla = 'REX' and modalidade = 'mesa' and refeicao = 'almoco') from alim_pedido((select id from o), '2026-12-09')),
  'pedido do dia 09/12: 2 almoços (quem tem falta lançada fica fora), com sigla e modalidade do fornecedor');
select pg_temp.confere((select count(*) = 1 and bool_and(qtd = 3 and fornecedor = 'Restaurante de exemplo') from alim_pedido((select id from o), '2026-12-10')), 'dia ainda sem ponto: pedido pelo efetivo ativo (3)');
select pg_temp.confere((select sum(qtd) = 8 and sum(valor) = 190 and sum(pct) = 100 from alim_rateio((select id from o), '2026-12-07', '2026-12-09')), 'rateio do período por serviço soma 100% (8 refeições, R$ 190)');
select pg_temp.como('c'); select pg_temp.deve_falhar('insert into alim_excecoes (obra_id, data, refeicao, fornecedor_id, preco, motivo) values ((select id from o), ''2026-12-09'', ''almoco'', ''66666666-6666-6666-6666-666666666666'', 30, ''x'')', 'controller criar exceção');

-- trava: nota acima do apurado no ponto
reset role; select set_config('request.jwt.claim.sub','',false);
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777777', (select id from o), '55555555-5555-5555-5555-555555555555', '901', '2026-12-10', 'aguardando_diretor', 'Refeições de 07 a 09/12');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777777', 'Almoço', 1, 130, 'SER.PAV', 'CC0003');
insert into alim_nf (compra_id, obra_id, ini, fim) values ('77777777-7777-7777-7777-777777777777', (select id from o), '2026-12-07', '2026-12-09');
select pg_temp.como('d');
select pg_temp.deve_falhar('select compra_transicao(''77777777-7777-7777-7777-777777777777'', ''aprovar'')', 'aprovar nota de R$ 130 com R$ 100 apurados (tolerância de 5%)');
select pg_temp.como('2'); update alim_nf set justificativa = 'Inclui 1 dia de visitantes da fiscalização';
select pg_temp.como('d'); select pg_temp.confere(compra_transicao('77777777-7777-7777-7777-777777777777', 'aprovar') = 'aprovada', 'com justificativa registrada a nota é aprovada');
-- trava: nota abaixo do apurado também pede justificativa (a diferença vale para os dois lados)
reset role; select set_config('request.jwt.claim.sub','',false);
delete from alim_nf; update compras set status = 'cancelada' where id = '77777777-7777-7777-7777-777777777777';
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777778', (select id from o), '55555555-5555-5555-5555-555555555555', '902', '2026-12-10', 'aguardando_diretor', 'Refeições de 07 a 09/12');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777778', 'Almoço', 1, 60, 'SER.PAV', 'CC0003');
insert into alim_nf (compra_id, obra_id, ini, fim) values ('77777777-7777-7777-7777-777777777778', (select id from o), '2026-12-07', '2026-12-09');
select pg_temp.como('d');
select pg_temp.deve_falhar('select compra_transicao(''77777777-7777-7777-7777-777777777778'', ''aprovar'')', 'aprovar nota de R$ 60 com R$ 100 apurados: abaixo do apurado também trava');
select pg_temp.como('2'); update alim_nf set justificativa = 'Fornecedor faturou só a primeira quinzena';
select pg_temp.como('d'); select pg_temp.confere(compra_transicao('77777777-7777-7777-7777-777777777778', 'aprovar') = 'aprovada', 'nota abaixo do apurado é aprovada com a justificativa');
\echo ACEITE ALIMENTAÇÃO COMPLEMENTOS: TODOS OS TESTES PASSARAM
