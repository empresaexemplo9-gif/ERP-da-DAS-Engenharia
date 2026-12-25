-- Teste de aceite da revisão contra a especificação, seções 7 e 8: pedido de transferência pela obra, avisos ao DP,
-- painel do DP de todas as obras, uso do alojamento e negociação de preço com aprovação do diretor por padrão. Tudo em transação com rollback.
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
grant usage on schema public, auth to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,true) $$;
create function pg_temp.root() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true) $$;
create function pg_temp.msg(q text) returns text language plpgsql as $$ begin execute q; return 'sem erro'; exception when others then return sqlerrm; end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
insert into obras (id, codigo, nome) values ('0b0a0000-0000-0000-0000-000000000002', 'DEMO-002', 'Segunda obra fictícia');
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras where codigo = 'DEMO-001'));
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras where codigo = 'DEMO-001'));
select pg_temp.root();
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table col as select id, nome from colaboradores where obra_id = (select id from o) and situacao = 'ativo' order by nome limit 1; grant select on col to authenticated;
delete from notificacoes;

-- 1) a obra pede a transferência; o DP é avisado e transfere
select pg_temp.como('2');
select pg_temp.confere(pg_temp.msg($$select colaborador_transicao((select id from col), 'pedir_transferencia', '{"obra_id":"0b0a0000-0000-0000-0000-000000000002"}')$$) = 'Informe o motivo do pedido de transferência.', 'pedido de transferência sem motivo é recusado');
select pg_temp.confere(pg_temp.msg($$select colaborador_transicao((select id from col), 'pedir_transferencia', jsonb_build_object('obra_id', (select id from o), 'motivo', 'x'))$$) like 'Escolha a obra de destino%', 'pedido para a própria obra é recusado');
select colaborador_transicao((select id from col), 'pedir_transferencia', '{"obra_id":"0b0a0000-0000-0000-0000-000000000002","motivo":"Frente de CBUQ encerrada nesta obra"}');
select pg_temp.confere(pg_temp.msg($$select colaborador_transicao((select id from col), 'transferir', '{"obra_id":"0b0a0000-0000-0000-0000-000000000002"}')$$) like 'Ação%não permitida%', 'o ADM pede, mas não transfere');
select pg_temp.root();
select pg_temp.confere((select transf_pedida_em is not null and transf_pedida_por = 'ADM Teste' and transf_pedida_obra = '0b0a0000-0000-0000-0000-000000000002' and obra_id = (select id from o) from colaboradores where id = (select id from col)), 'o pedido fica no cadastro e o colaborador segue na obra');
select pg_temp.confere((select count(*) = 1 from notificacoes where perfil = 'dp' and titulo = 'Transferência pedida pela obra' and corpo like '%DEMO-002%Frente de CBUQ%'), 'o DP é avisado do pedido de transferência');

-- 2) painel do DP de todas as obras
select pg_temp.como('1');
select pg_temp.confere((select count(*) = 2 from dp_painel('2026-12-01')), 'o DP vê as duas obras no painel');
select pg_temp.confere((select transf_pedidas = 1 and ativos >= 1 and ponto_status = 'aberto' from dp_painel('2026-12-15') where codigo = 'DEMO-001'), 'painel: 1 transferência pedida na DEMO-001, ponto em digitação');
select pg_temp.como('2'); select pg_temp.confere((select count(*) = 0 from dp_painel('2026-12-01')), 'o ADM da obra não vê o painel de todas as obras');
select pg_temp.como('1');
delete from ponto_dias where colaborador_id = (select id from col) and data >= current_date;
select colaborador_transicao((select id from col), 'transferir', '{"obra_id":"0b0a0000-0000-0000-0000-000000000002"}');
select pg_temp.confere((select transf_pedida_em is null and transf_pedida_obra is null and obra_id = '0b0a0000-0000-0000-0000-000000000002' from colaboradores where id = (select id from col)), 'feita a transferência, o pedido sai do cadastro');
select pg_temp.confere((select transf_pedidas = 0 from dp_painel('2026-12-01') where codigo = 'DEMO-001'), 'painel: pedido atendido não aparece mais');

-- 3) avisos ao DP: ponto aprovado pela obra e DGP aprovado pelo engenheiro
select pg_temp.root();
insert into ponto_periodos (obra_id, competencia, status) values ((select id from o), '2026-07-01', 'aberto');
update ponto_periodos set status = 'enviado' where obra_id = (select id from o) and competencia = '2026-07-01';
select pg_temp.confere((select count(*) = 1 from notificacoes where perfil = 'engenheiro' and titulo = 'Ponto do mês enviado para aprovação' and corpo like '%07/2026%'), 'ponto enviado: aviso ao engenheiro');
update ponto_periodos set status = 'aprovado' where obra_id = (select id from o) and competencia = '2026-07-01';
select pg_temp.confere((select count(*) = 1 from notificacoes where perfil = 'dp' and titulo = 'Ponto do mês aprovado pela obra' and corpo like '%07/2026%' and tela = 'folha'), 'ponto aprovado: aviso ao DP');
select pg_temp.como('1'); select pg_temp.confere((select ponto_status = 'aprovado' from dp_painel('2026-07-10') where codigo = 'DEMO-001'), 'painel mostra o ponto aprovado na competência');
select pg_temp.root();
set session_replication_role = replica;
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, valor, motivo, anexo_path, status) select 'dddddddd-0000-0000-0000-0000000000a1', (select id from o), c.id, '2026-06-01', 'valor', 10, 'teste de aviso', 'x', 'aguardando_engenheiro' from colaboradores c where c.obra_id = (select id from o) and c.situacao = 'ativo' limit 1;
set session_replication_role = origin;
update dgp set status = 'aguardando_dp' where id = 'dddddddd-0000-0000-0000-0000000000a1';
select pg_temp.confere((select count(*) = 1 from notificacoes where perfil = 'dp' and titulo = 'DGP aprovado pelo engenheiro' and tela = 'dgp'), 'DGP aprovado pelo engenheiro: aviso ao DP');
select pg_temp.como('1'); select pg_temp.confere((select dgp_aguardando = 1 from dp_painel('2026-07-10') where codigo = 'DEMO-001'), 'painel conta o DGP aguardando o DP');

-- 4) alojamento com o uso do imóvel
select pg_temp.como('d');
insert into alojamentos (obra_id, descricao, fornecedor_id, valor_mensal, inicio, uso) values ((select id from o), 'Casa de exemplo', (select id from fornecedores order by razao limit 1), 1500, '2026-07-01', 'Alojamento');
select pg_temp.confere((select uso = 'Alojamento' from alojamentos where descricao = 'Casa de exemplo'), 'o contrato do imóvel guarda o uso');

-- 5) negociação de preço: pelo padrão, só vale depois da aprovação do diretor
select pg_temp.como('e');
insert into negociacoes_preco (id, obra_id, descricao, preco_negociado, aplica) values ('ae000000-0000-0000-0000-0000000000b1', (select id from o), 'Frete de agregado', 12, 'planejamento');
select pg_temp.confere(pg_temp.msg($$select negociacao_aplicar('ae000000-0000-0000-0000-0000000000b1', gen_random_uuid())$$) like 'Pela regra da empresa, a negociação precisa da aprovação do diretor%', 'sem a aprovação do diretor, o preço negociado não é aplicado (padrão)');
select pg_temp.como('d'); select negociacao_aprovar('ae000000-0000-0000-0000-0000000000b1');
select pg_temp.como('e');
select pg_temp.confere(pg_temp.msg($$select negociacao_aplicar('ae000000-0000-0000-0000-0000000000b1', gen_random_uuid())$$) like 'Escolha um recurso%', 'aprovada pelo diretor, a negociação passa a poder ser aplicada');
rollback;
\echo ACEITE REVISÃO PESSOAL: TODOS OS TESTES PASSARAM
