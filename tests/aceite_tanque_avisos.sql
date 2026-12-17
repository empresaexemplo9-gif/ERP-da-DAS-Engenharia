-- Teste de aceite: tanque de diesel como estoque e avisos a quem precisa agir (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table e as select id from equipamentos where codigo = 'EQ-DEMO'; grant select on e to authenticated;
insert into insumos (id, codigo, descricao, unidade, combustivel, estoque) values ('99999999-9999-9999-9999-999999999991', 'DIESEL-EX', 'Diesel S10 de exemplo', 'L', true, true);
insert into depositos (id, obra_id, nome, tipo, insumo_id, minimo) values ('99999999-9999-9999-9999-9999999999d1', (select id from o), 'Tanque de exemplo', 'Tanque', '99999999-9999-9999-9999-999999999991', 2000),
  ('99999999-9999-9999-9999-9999999999d2', (select id from o), 'Depósito sem combustível', 'Almoxarifado', null, null);
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777771', (select id from o), (select id from fornecedores limit 1), 'D-1', '2026-12-01', 'aprovada', 'Carga de diesel');
insert into compra_itens (compra_id, insumo_id, descricao, quantidade, valor_unit, servico, cc, deposito_id) values ('77777777-7777-7777-7777-777777777771', '99999999-9999-9999-9999-999999999991', 'Diesel', 5000, 6, 'SER.PAV', 'CC0026', '99999999-9999-9999-9999-9999999999d1');

-- tanque
select pg_temp.como('a');
insert into equip_apontamentos (id, obra_id, equipamento_id, data, servico, horas_trab, litros, deposito_id, abast_origem, medidor_abast)
  values ('aaaaaaaa-0000-0000-0000-0000000000a1', (select id from o), (select id from e), '2026-12-02', 'SER.PAV', 8, 300, '99999999-9999-9999-9999-9999999999d1', 'comboio', 1010);
select pg_temp.confere((select saldo = 4700 from v_estoque_saldo where deposito_id = '99999999-9999-9999-9999-9999999999d1'), 'carga de 5.000 L − abastecimento de 300 L = 4.700 L no tanque');
update equip_apontamentos set litros = 3200 where id = 'aaaaaaaa-0000-0000-0000-0000000000a1';
select pg_temp.confere((select saldo = 1800 from v_estoque_saldo where deposito_id = '99999999-9999-9999-9999-9999999999d1') and (select count(*) = 1 from est_mov where tipo = 'abastecimento'), 'corrigir os litros do apontamento corrige a baixa (sem duplicar)');
select pg_temp.confere((select s.saldo < d.minimo from v_estoque_saldo s join depositos d on d.id = s.deposito_id where d.id = '99999999-9999-9999-9999-9999999999d1'), 'saldo de 1.800 L abaixo do mínimo de 2.000 L: hora de pedir carga');
reset role;
select pg_temp.confere((select count(*) = 1 and bool_and(perfil = 'adm_equip' and corpo like '%saldo de 1800 L, mínimo de 2000 L') from notificacoes where titulo = 'Tanque abaixo do mínimo: pedir carga'), 'tanque abaixo do mínimo avisa o ADM de equipamentos, uma vez só');
select pg_temp.como('a');
insert into diesel_pedidos (obra_id, deposito_id, litros, obs) values ((select id from o), '99999999-9999-9999-9999-9999999999d1', 5000, 'Carga para a semana');
select pg_temp.confere((select status = 'pedido' and pedido_por is not null from diesel_pedidos), 'pedido de carga registrado com quem pediu');
select pg_temp.deve_falhar('insert into diesel_pedidos (obra_id, deposito_id, litros) values ((select id from o), ''99999999-9999-9999-9999-9999999999d1'', 0)', 'pedido de carga sem litros');
update diesel_pedidos set status = 'atendido', atendido_em = current_date;
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, litros, deposito_id) values ((select id from o), (select id from e), ''2026-12-03'', ''SER.PAV'', 8, 50, ''99999999-9999-9999-9999-9999999999d2'')', 'abastecer de depósito sem combustível definido');
select excluir_com_motivo('equip_apontamentos', 'aaaaaaaa-0000-0000-0000-0000000000a1', 'Abastecimento lançado por engano');
select pg_temp.confere((select saldo = 5000 from v_estoque_saldo where deposito_id = '99999999-9999-9999-9999-9999999999d1'), 'excluir o apontamento devolve o diesel ao tanque');
select pg_temp.como('2'); select pg_temp.confere((select saldo = 5000 from v_estoque_saldo where deposito_id = '99999999-9999-9999-9999-9999999999d1'), 'o ADM da obra enxerga o mesmo saldo do tanque');

-- avisos da compra
select pg_temp.como('c');
create temp table cp as select compra_gravar(null, (select id from o), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'N-1', 'serie', '1', 'data_emissao', current_date, 'obs', 'Teste'),
  jsonb_build_array(jsonb_build_object('insumo_id', '', 'descricao', 'Item', 'quantidade', 1, 'unidade', 'un', 'valor_unit', 1234.5, 'servico', 'SER.PAV', 'cc', 'CC0045', 'deposito_id', '')),
  jsonb_build_array(jsonb_build_object('vencimento', current_date + 30, 'valor', 1234.5))) id; grant select on cp to authenticated;
update compras set anexo_path = 'x/y.pdf' where id = (select id from cp);
select compra_transicao((select id from cp), 'enviar');
select pg_temp.confere((select count(*) = 0 from notificacoes), 'o controller não vê aviso destinado ao engenheiro');
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 1 and bool_and(titulo = 'Compra aguardando a sua aprovação' and corpo like 'NF-e N-1 · % · R$ 1.234,50' and tela = 'compras') from notificacoes), 'engenheiro recebe o aviso da compra a aprovar, com documento e valor');
select notif_ler(); select pg_temp.confere((select bool_and(auth.uid() = any (lida_por)) from notificacoes), 'aviso marcado como lido');
select compra_transicao((select id from cp), 'devolver', 'Falta o centro de custo correto');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 1 and bool_and(titulo = 'Compra devolvida para correção' and corpo like '%Falta o centro de custo correto') from notificacoes), 'quem lançou recebe o aviso da devolução, com o motivo');
select compra_transicao((select id from cp), 'enviar'); select pg_temp.como('e'); select compra_transicao((select id from cp), 'aprovar');
select pg_temp.como('d'); select pg_temp.confere((select count(*) = 1 from notificacoes where titulo like '%aprovação do diretor'), 'diretor recebe o aviso do 2º nível');
select compra_transicao((select id from cp), 'aprovar');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 1 and bool_and(tela = 'financeiro') from notificacoes), 'financeiro recebe o aviso da compra aprovada');
select pg_temp.deve_falhar('insert into notificacoes (titulo) values (''x'')', 'criar aviso direto na tabela');
select pg_temp.deve_falhar('select notificar(''diretor'', null, null, ''x'', ''y'', ''z'')', 'chamar a rotina interna de aviso');
-- checklist contestado
reset role; select set_config('request.jwt.claim.sub','',false);
update chk set validacao = 'contestado', validacao_comentario = 'Pneu já estava careca' where id = (select id from chk limit 1);
select pg_temp.como('a'); select pg_temp.confere((select count(*) = 1 and bool_and(corpo like 'EQ-DEMO%Pneu já estava careca') from notificacoes where titulo like 'Checklist contestado%'), 'ADM de equipamentos é avisado do checklist contestado');
\echo ACEITE TANQUE E AVISOS: TODOS OS TESTES PASSARAM
