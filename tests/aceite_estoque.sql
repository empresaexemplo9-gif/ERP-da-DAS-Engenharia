-- Teste de aceite do estoque físico sobre a obra fictícia DEMO-001 (80 un de material compradas no depósito de demonstração).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select pg_temp.como('c');
create temp table k as select (select id from depositos) dep, (select id from insumos where codigo = 'MAT-DEMO') ins, (select id from obras) obra; grant select on k to authenticated;
select pg_temp.confere((select saldo = 80 from v_estoque_saldo), 'compra com depósito de destino dá entrada no estoque físico (80 un)');
-- produção aplica material: saída
insert into producao (obra_id, data, servico, quantidade, unidade, insumo_id, material_qtd, deposito_id) select obra, '2026-12-01', 'SER.PAV', 5, 'un', ins, 30, dep from k;
select pg_temp.confere(est_saldo((select dep from k), (select ins from k)) = 50, 'material aplicado na produção dá baixa (saldo 50)');
select pg_temp.deve_falhar('select est_movimentar(''requisicao'', (select dep from k), (select ins from k), 60, ''teste'')', 'requisição maior que o saldo');
select pg_temp.deve_falhar('select est_movimentar(''requisicao'', (select dep from k), (select ins from k), 5, '''')', 'requisição sem dizer para quê');
select est_movimentar('requisicao', (select dep from k), (select ins from k), 5, 'Reparo do canteiro');
insert into depositos (id, obra_id, nome) select '66666666-6666-6666-6666-666666666666', obra, 'Usina' from k;
select pg_temp.deve_falhar('select est_movimentar(''transferencia'', (select dep from k), (select ins from k), 10, null, (select dep from k))', 'transferir para o mesmo depósito');
select est_movimentar('transferencia', (select dep from k), (select ins from k), 10, 'Para a usina', '66666666-6666-6666-6666-666666666666');
select pg_temp.confere(est_saldo((select dep from k), (select ins from k)) = 35 and est_saldo('66666666-6666-6666-6666-666666666666', (select ins from k)) = 10 and (select sum(saldo) = 45 from v_estoque_saldo),
  'transferência sai de um depósito e entra no outro; o total da obra não muda');
select pg_temp.deve_falhar('select est_movimentar(''inventario'', (select dep from k), (select ins from k), 33, '''')', 'diferença de inventário sem justificativa');
select pg_temp.confere(est_movimentar('inventario', (select dep from k), (select ins from k), 33, 'Perda no manuseio') = -2, 'inventário grava a diferença para a contagem (−2), com justificativa');
select pg_temp.confere(est_saldo((select dep from k), (select ins from k)) = 33, 'saldo passa a ser o da contagem');
select pg_temp.deve_falhar('insert into est_mov (obra_id, deposito_id, insumo_id, tipo, quantidade) select obra, dep, ins, ''requisicao'', 999 from k', 'gravar movimento direto na tabela');
-- conversão de unidade: 10 m³ comprados com fator 1,5 entram como 15 t
update insumos set fator_conversao = 1.5, unidade_consumo = 't' where codigo = 'MAT-DEMO';
select compra_gravar(null, (select obra from k), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'E-1', 'serie', '', 'data_emissao', '2026-12-10', 'obs', 'teste'),
  jsonb_build_array(jsonb_build_object('insumo_id', (select ins from k), 'descricao', 'Material', 'quantidade', 10, 'unidade', 'm³', 'valor_unit', 100, 'servico', 'SER.PAV', 'cc', 'CC0045', 'deposito_id', '66666666-6666-6666-6666-666666666666')), '[{"vencimento":"2027-01-10","valor":1000}]');
select pg_temp.confere(est_saldo('66666666-6666-6666-6666-666666666666', (select ins from k)) = 10, 'compra em rascunho ainda não entra no estoque');
update compras set anexo_path = 'x/y/nf.pdf' where numero = 'E-1'; select compra_transicao((select id from compras where numero = 'E-1'), 'enviar');
select pg_temp.confere(est_saldo('66666666-6666-6666-6666-666666666666', (select ins from k)) = 25, 'compra enviada entra convertida pela unidade de consumo (10 m³ × 1,5 = 15 t)');
select pg_temp.como('1'); select pg_temp.confere((select count(*) = 0 from v_estoque_mov) and (select count(*) = 0 from depositos), 'perfil sem relação com materiais não vê o estoque');
reset role;
select 'ACEITE ESTOQUE: TODOS OS TESTES PASSARAM' as resultado;
