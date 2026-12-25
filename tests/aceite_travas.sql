\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- 1. fornecedor e anexo do lançamento aparecem no detalhe do custo
select pg_temp.como('c');
insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, fornecedor_id, anexo_path, vencimento) select (select id from o), '2026-12-05', 'SER.PAV', 'CC0045', 'terceiro', 'Serviço de terceiro de exemplo', 800, id, 'x/terceiros/recibo.pdf', '2027-01-10' from fornecedores limit 1;
select pg_temp.confere((select fornecedor is not null and anexo_path = 'x/terceiros/recibo.pdf' from v_custos where descricao = 'Serviço de terceiro de exemplo'), 'detalhe do RD mostra fornecedor e documento do lançamento de terceiro');

-- 2. insumo de estoque sem destino físico não segue
create temp table cp as select compra_gravar(null, (select id from o), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', 'EST-1', 'serie', '1', 'data_emissao', '2026-12-06', 'obs', 'Nota de exemplo'),
    jsonb_build_array(jsonb_build_object('insumo_id', (select id from insumos where estoque limit 1), 'descricao', 'Material de estoque', 'quantidade', 1, 'unidade', 'un', 'valor_unit', 500, 'servico', 'SER.PAV', 'cc', 'CC0045')),
    jsonb_build_array(jsonb_build_object('numero', 1, 'vencimento', '2027-01-10', 'valor', 500))) id;
reset role; set session_replication_role = replica; update compras set anexo_path = 'x/nf.pdf' where id = (select id from cp); set session_replication_role = origin; grant select on cp to authenticated; select pg_temp.como('c');
select pg_temp.deve_falhar('select compra_transicao((select id from cp), ''enviar'')', 'enviar compra de insumo de estoque sem depósito nem equipamento');
reset role; set session_replication_role = replica; update compra_itens set deposito_id = (select id from depositos where obra_id = (select id from o) limit 1) where compra_id = (select id from cp); set session_replication_role = origin; select pg_temp.como('c');
select compra_transicao((select id from cp), 'enviar');
select pg_temp.confere((select status = 'aguardando_engenheiro' from compras where id = (select id from cp)), 'com o depósito informado a compra segue');

-- 3. impostos: vigência não alcança mês fechado
select pg_temp.como('d');
insert into imp_municipios (obra_id, municipio, iss_aliquota, vigencia_ini) select id, 'Município A', 5, '2026-01-01' from o;
create temp table pc as select imposto_pct((select id from o), '2026-11-15') nov; grant select on pc to authenticated;
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from o), '2026-11-01', servico, cc, 'Desvio conferido' from rd_pendencias((select id from o), '2026-11-01');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');
select pg_temp.deve_falhar('insert into imp_municipios (obra_id, municipio, iss_aliquota, vigencia_ini) select id, ''Município B'', 3, ''2026-11-01'' from o', 'nova alíquota com vigência em mês fechado');
select pg_temp.deve_falhar('update imp_municipios set iss_aliquota = 2', 'alterar alíquota já usada em mês fechado');
select pg_temp.deve_falhar('delete from imp_municipios', 'excluir alíquota já usada em mês fechado');
select pg_temp.deve_falhar('update imp_municipios set vigencia_fim = ''2026-10-31''', 'encerrar a vigência antes do fim do mês fechado');
update imp_municipios set vigencia_fim = '2026-11-30';
insert into imp_municipios (obra_id, municipio, iss_aliquota, vigencia_ini) select id, 'Município A', 3, '2026-12-01' from o;
select pg_temp.confere((select imposto_pct((select id from o), '2026-11-15') = nov from pc) and imposto_pct((select id from o), '2026-12-15') <> (select nov from pc), 'encerrar a antiga e cadastrar a nova muda só o mês em aberto');
select pg_temp.deve_falhar('insert into imp_retencoes (cliente, tributo, aliquota, vigencia_ini) values (''Cliente de exemplo'', ''iss'', 5, ''2026-06-01'')', 'retenção com vigência em mês fechado');

-- 4. título avulso: cancelamento com motivo, sem exclusão
select pg_temp.como('3');
insert into fin_avulsos (obra_id, tipo, categoria, descricao, vencimento, valor) select id, 'pagar', 'guia', 'Guia de exemplo', '2027-01-20', 100 from o;
select pg_temp.deve_falhar('update fin_avulsos set cancelado = true', 'cancelar título avulso sem motivo');
delete from fin_avulsos; select pg_temp.confere((select count(*) = 1 from fin_avulsos), 'título avulso não é excluído');
update fin_avulsos set cancelado = true, cancelado_motivo = 'Lançado em duplicidade';
select pg_temp.confere((select cancelado and cancelado_por = 'Fin Teste' and cancelado_em is not null from fin_avulsos), 'cancelamento registra motivo, quem e quando');

-- 5. auditoria nas tabelas que faltavam
reset role;
select pg_temp.confere((select count(*) = 3 from pg_trigger where tgname = 'trg_audit' and tgrelid in ('equip_alocacoes'::regclass, 'fin_extrato'::regclass, 'chk_fotos'::regclass)), 'alocações, extrato e fotos de checklist passam a ser auditados');
select 'ACEITE TRAVAS E RASTREIO: TODOS OS TESTES PASSARAM' as resultado;
