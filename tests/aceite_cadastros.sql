-- Teste de aceite: cadastros complementares e perfis (seções 2.2 e 3 da especificação), obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000002','adm@teste'),
 ('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- empresa: uma linha só, alterada pelo diretor
update empresa set razao = 'Empresa de exemplo Ltda', cnpj = '00.000.000/0001-91', regime_padrao = 'Lucro presumido';
select pg_temp.confere((select count(*) = 1 and bool_and(razao = 'Empresa de exemplo Ltda') from empresa), 'empresa cadastrada pelo diretor');
select pg_temp.deve_falhar('insert into empresa (id, razao) values (true, ''Outra'')', 'segunda linha de empresa');
update obras set engenheiro_id = '00000000-0000-0000-0000-00000000000e', processo = 'PROC-EX-1' where id = (select id from o);
update contrato_itens set dt_licitada = 4.6, taxa_licitada = 1.2 where obra_id = (select id from o);
select pg_temp.confere((select engenheiro_id is not null and processo = 'PROC-EX-1' from obras where id = (select id from o)) and (select bool_and(dt_licitada = 4.6) from contrato_itens), 'obra com engenheiro responsável e processo; item do contrato com DT e taxa licitadas');
select pg_temp.como('c'); update empresa set razao = 'x';
select pg_temp.confere((select razao = 'Empresa de exemplo Ltda' from empresa), 'controller lê a empresa, mas não altera');

-- histórico de obra e serviço do equipamento
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 1 and bool_and(ate is null) from equip_alocacoes), 'equipamento existente entra no histórico com a obra atual');
update equipamentos set servico = 'C.INDIRETO', modelo = 'Modelo de exemplo', locacao_ini = '2026-01-01', locacao_fim = '2026-12-31' where codigo = 'EQ-DEMO';
select pg_temp.confere((select count(*) = 2 and count(*) filter (where ate is null) = 1 from equip_alocacoes)
  and (select servico = 'C.INDIRETO' from equip_alocacoes where ate is null), 'troca de serviço fecha a alocação anterior e abre a nova');
update equipamentos set descricao = descricao where codigo = 'EQ-DEMO';
select pg_temp.confere((select count(*) = 2 from equip_alocacoes), 'alterar outro campo não gera histórico');
select pg_temp.deve_falhar('update equipamentos set locacao_fim = ''2025-01-01'' where codigo = ''EQ-DEMO''', 'fim da locação antes do início');

-- preços praticados vêm das compras aprovadas
select pg_temp.confere((select count(*) >= 1 and bool_and(valor_unit > 0) from v_insumo_precos), 'histórico de preços do insumo sai das compras aprovadas');

-- ADM: lança caixa da obra, e só caixa
select pg_temp.como('2');
insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, anexo_path) values ((select id from o), current_date, 'C.INDIRETO', 'CC0019', 'caixa', 'Despesa miúda', 50, 'x/caixa/cupom.jpg');
select pg_temp.deve_falhar('insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor) values ((select id from o), current_date, ''C.INDIRETO'', ''CC0019'', ''ajuste'', ''x'', 50)', 'ADM lançar ajuste');
select pg_temp.confere((select count(*) = 1 from lancamentos_custo where origem = 'caixa' and descricao = 'Despesa miúda') and (select count(*) = 0 from lancamentos_custo where origem = 'folha'), 'ADM lança o caixa da obra e continua sem ver folha');

-- ADM de equipamentos: compra de peças
select pg_temp.como('a');
create temp table cp as select compra_gravar(null, (select id from o), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'PECA-1', 'serie', '1', 'data_emissao', current_date, 'obs', 'Peça de reposição'),
  jsonb_build_array(jsonb_build_object('insumo_id', '', 'descricao', 'Filtro', 'quantidade', 1, 'unidade', 'un', 'valor_unit', 120, 'servico', 'SER.PAV', 'cc', 'CC0034', 'deposito_id', '')),
  jsonb_build_array(jsonb_build_object('vencimento', current_date + 30, 'valor', 120))) id;
update compras set anexo_path = 'x/y.pdf' where id = (select id from cp);
select pg_temp.confere(compra_transicao((select id from cp), 'enviar') = 'aguardando_engenheiro', 'ADM de equipamentos lança e envia compra de peças');
select pg_temp.deve_falhar('select compra_transicao((select id from cp), ''aprovar'')', 'ADM de equipamentos aprovar a própria compra');

-- controller lê a projeção, sem criar
select pg_temp.como('e'); create temp table pj as select projecao_nova((select id from o), 2026) id; grant select on pj to authenticated;
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 1 from projecoes) and (select count(*) > 0 from projecao_meses), 'controller consulta a projeção da sua obra');
select pg_temp.deve_falhar('select projecao_nova((select id from o), 2026)', 'controller criar projeção');
select pg_temp.confere((select count(*) >= 1 from equipes), 'controller enxerga as equipes para escolher a frente na produção');
\echo ACEITE CADASTROS E PERFIS: TODOS OS TESTES PASSARAM
