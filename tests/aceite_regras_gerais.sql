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
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from o), '2026-11-01', servico, cc, 'Desvio conferido' from rd_pendencias((select id from o), '2026-11-01');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');

-- 1. diretor em mês fechado, com justificativa
select pg_temp.deve_falhar('insert into producao (obra_id, data, servico, quantidade, unidade) select id, ''2026-11-20'', ''SER.PAV'', 3, ''un'' from o', 'diretor lançar direto em mês fechado, sem justificativa');
select pg_temp.deve_falhar('select diretor_mes_fechado(''producao'', ''incluir'', null, jsonb_build_object(''obra_id'', (select id from o), ''data'', ''2026-11-20'', ''servico'', ''SER.PAV'', ''quantidade'', 3, ''unidade'', ''un''), ''curto'')', 'justificativa curta demais');
select pg_temp.deve_falhar('select diretor_mes_fechado(''compras'', ''excluir'', gen_random_uuid(), ''{}'', ''justificativa suficiente'')', 'tabela fora da lista');
create temp table np as select diretor_mes_fechado('producao', 'incluir', null, jsonb_build_object('obra_id', (select id from o), 'data', '2026-11-20', 'servico', 'SER.PAV', 'quantidade', 3, 'unidade', 'un'), 'Produção do dia 20 não tinha sido lançada') id; grant select on np to authenticated;
select pg_temp.confere((select quantidade = 3 and data = '2026-11-20' from producao where id = (select id from np)), 'diretor inclui produção em mês fechado pela função com justificativa');
select diretor_mes_fechado('producao', 'alterar', (select id from np), '{"quantidade": 4, "id": "00000000-0000-0000-0000-000000000000"}', 'Quantidade correta era 4, conferida na ficha');
select pg_temp.confere((select quantidade = 4 from producao where id = (select id from np)), 'e altera, sem conseguir trocar o identificador');
reset role;
select pg_temp.confere((select count(*) = 2 and bool_and(motivo like 'Mês fechado, pelo diretor: %') from auditoria where tabela = 'producao' and registro_id = (select id::text from np)), 'as duas alterações ficam na auditoria com a justificativa');
select pg_temp.confere((select status = 'fechado' from fechamentos where competencia = '2026-11-01'), 'o mês continua fechado');
select pg_temp.como('e');
select pg_temp.deve_falhar('select diretor_mes_fechado(''producao'', ''excluir'', (select id from np), ''{}'', ''justificativa suficiente'')', 'engenheiro usar a função do diretor');
select pg_temp.como('d'); select diretor_mes_fechado('producao', 'excluir', (select id from np), '{}', 'Lançamento desfeito a pedido da obra');
select pg_temp.confere((select count(*) = 0 from producao where id = (select id from np)), 'diretor exclui em mês fechado com justificativa');

-- 2. exclusão com motivo nas demais tabelas
select pg_temp.como('c');
insert into alojamentos (id, obra_id, descricao, fornecedor_id, valor_mensal, dia_vencimento, inicio, servico, cc) select 'a1a1a1a1-0000-0000-0000-000000000001', id, 'Casa de exemplo', (select id from fornecedores limit 1), 1500, 10, '2026-12-01', 'C.INDIRETO', 'CC0016' from o;
select pg_temp.deve_falhar('delete from alojamentos where id = ''a1a1a1a1-0000-0000-0000-000000000001''', 'excluir alojamento sem motivo');
select excluir_com_motivo('alojamentos', 'a1a1a1a1-0000-0000-0000-000000000001', 'Cadastrado em duplicidade');
reset role;
select pg_temp.confere((select count(*) = 0 from alojamentos) and (select motivo = 'Exclusão: Cadastrado em duplicidade' from auditoria where tabela = 'alojamentos' and acao = 'DELETE'), 'alojamento excluído com motivo, registrado na auditoria');
select pg_temp.confere((select count(*) >= 9 from pg_trigger where tgname = 'trg_excl_motivo'), 'pelo menos nove tabelas exigem motivo para excluir');

-- 3. retenções por NF
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 1 and bool_and(valor_nf = 60000 and liquido = valor_nf - iss_ret - inss_ret - ir_ret - pcc_ret - glosa) from retencoes_nf('2026-01-01', '2027-12-31')), 'relatório de retenções por NF para a contabilidade');
select pg_temp.como('e'); select pg_temp.confere((select count(*) = 0 from retencoes_nf('2026-01-01', '2027-12-31')), 'engenheiro não vê o relatório de retenções');
reset role;
select 'ACEITE REGRAS GERAIS: TODOS OS TESTES PASSARAM' as resultado;
