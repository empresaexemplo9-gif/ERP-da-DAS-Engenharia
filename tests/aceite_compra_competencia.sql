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
create or replace function pg_temp.grava(p_num text, p_emissao date, p_comp text) returns uuid language sql as $$
  select compra_gravar(null, (select id from obras where codigo = 'DEMO-001'), jsonb_build_object('fornecedor_id', (select id from fornecedores limit 1), 'tipo_doc', 'NF-e', 'numero', p_num, 'serie', '1', 'data_emissao', p_emissao, 'obs', 'Nota de exemplo', 'competencia', p_comp),
    jsonb_build_array(jsonb_build_object('descricao', 'Material de exemplo', 'quantidade', 1, 'unidade', 'un', 'valor_unit', 500, 'servico', 'SER.PAV', 'cc', 'CC0045')),
    jsonb_build_array(jsonb_build_object('numero', 1, 'vencimento', '2027-01-10', 'valor', 500))) $$;
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from o), '2026-11-01', servico, cc, 'Desvio conferido' from rd_pendencias((select id from o), '2026-11-01');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');
select pg_temp.como('c');
select pg_temp.deve_falhar('select pg_temp.grava(''TARDIA-1'', ''2026-11-25'', null)', 'lançar nota de novembro com o mês já fechado, sem informar o mês de custo');
create temp table cp as select pg_temp.grava('TARDIA-1', '2026-11-25', '2026-12-01') id; grant select on cp to authenticated;
reset role; select set_config('request.jwt.claim.sub','',false); update compras set status = 'aprovada' where id = (select id from cp); select pg_temp.como('c');
select pg_temp.confere((select bool_and(competencia = '2026-12-01' and data = '2026-11-25') from v_custos where compra_id = (select id from cp)), 'nota emitida em novembro entra no custo de dezembro (mês em aberto), mantendo a data do documento');
create temp table c2 as select pg_temp.grava('DEZ-1', '2026-12-05', null) id; grant select on c2 to authenticated;
reset role; select set_config('request.jwt.claim.sub','',false); update compras set status = 'aprovada' where id = (select id from c2); select pg_temp.como('c');
select pg_temp.deve_falhar('select compra_competencia((select id from c2), ''2027-01-01'', '' '')', 'mudar o mês de custo sem justificativa');
select compra_competencia((select id from c2), '2027-01-01', 'Material só será aplicado em janeiro');
select pg_temp.confere((select bool_and(competencia = '2027-01-01') from v_custos where compra_id = (select id from c2)), 'compra de dezembro reclassificada para janeiro');
select pg_temp.deve_falhar('select compra_competencia((select id from c2), ''2026-11-01'', ''Voltar para novembro'')', 'controller mover custo para mês fechado');
select pg_temp.como('d'); select compra_competencia((select id from c2), '2026-12-01', 'Voltar ao mês da emissão');
reset role;
select pg_temp.confere((select competencia is null from compras where id = (select id from c2)) and (select count(*) >= 1 from auditoria where motivo like 'Mês de custo:%'), 'voltar ao mês da emissão limpa a reclassificação; a justificativa fica na auditoria');
\echo ACEITE MÊS DE CUSTO DA COMPRA: TODOS OS TESTES PASSARAM
