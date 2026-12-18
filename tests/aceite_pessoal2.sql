-- Teste de aceite: complementos de pessoal (DGP com documento e encargos, limite do sábado, CPF/CNH, demissão pedida, transferência, painel) · DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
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
insert into obras (id, codigo, nome) values ('0b0a0000-0000-0000-0000-000000000002', 'DEMO-002', 'Segunda obra fictícia');
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras where codigo = 'DEMO-001'));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
delete from ponto_dias where data >= '2026-12-05';

-- limite de hora extra do sábado
select pg_temp.como('2');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, '2026-12-05', 'T', '07:00', '15:00' from ids where chapa = 'EX-01';
select pg_temp.confere((select he50 = 3 and he50_acima = 1 from ponto_dias where data = '2026-12-05'), 'sábado de 7 h: 3 h extras, 1 h acima do limite geral de 2 h');
select pg_temp.como('1'); update ponto_config set limite_he_sabado = 4;
select pg_temp.como('2'); update ponto_dias set saida = '15:00' where data = '2026-12-05';
select pg_temp.confere((select he50 = 3 and he50_acima = 0 from ponto_dias where data = '2026-12-05'), 'com limite próprio de 4 h no sábado, nada fica acima');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, d, 'T', '07:00', '20:00' from ids, (values ('2026-12-08'::date), ('2026-12-15')) v(d) where chapa = 'EX-01';
select pg_temp.confere((select dias = 2 and horas = 4 and maior_dia = 2 and semanas = 2 and reincidente from he_acima_painel((select id from o), '2026-12-06', '2026-12-31') where chapa = 'EX-01'),
  'painel: 2 dias acima do limite (4 h), em 2 semanas → reincidente');

-- DGP: documento obrigatório e encargos
select pg_temp.deve_falhar('insert into dgp (obra_id, colaborador_id, competencia_ref, tipo, quantidade, motivo) select obra_id, id, ''2026-11-01'', ''he50'', 2, ''sem documento'' from ids where chapa = ''EX-01''', 'abrir DGP sem documento anexado');
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, quantidade, motivo, anexo_path) select '33333333-3333-3333-3333-333333333333', obra_id, id, '2026-11-01', 'he50', 2, '2 h não digitadas', 'x/dgp/ponto.pdf' from ids where chapa = 'EX-01';
select pg_temp.como('e'); select dgp_transicao('33333333-3333-3333-3333-333333333333', 'aprovar');
select pg_temp.como('1'); select dgp_transicao('33333333-3333-3333-3333-333333333333', 'programar');
select pg_temp.confere((select valor_calculado = 34.44 and encargos_calculado = 19.37 from dgp), 'DGP de 2 h a 50% = R$ 34,44 com DSR, mais R$ 19,37 de encargos e provisões (56,24%)');
reset role;
select pg_temp.confere((select count(*) = 2 and sum(valor) = 53.81 and bool_or(cc = 'CC0032') from lancamentos_custo where ref like 'DGP %'), 'custo do DGP no mês do erro: valor na mão de obra e encargos no centro de custo de encargos');

-- admissão: CPF e CNH
insert into funcoes (id, nome, exige_cnh) values ('f0000000-0000-0000-0000-000000000001', 'Motorista (exemplo)', true);
select pg_temp.como('2');
insert into colaboradores (id, obra_id, nome, tipo, servico, funcao_id) select '22222222-2222-2222-2222-222222222222', id, 'Colaborador D', 'direto', 'SER.PAV', 'f0000000-0000-0000-0000-000000000001' from o;
insert into colaborador_privado (colaborador_id, salario) values ('22222222-2222-2222-2222-222222222222', 2000);
insert into admissao_docs select '22222222-2222-2222-2222-222222222222', d, case when d <> 12 then 'x/y/doc' || d end, d = 12 from generate_series(1, 14) d;
select pg_temp.deve_falhar('select colaborador_transicao(''22222222-2222-2222-2222-222222222222'', ''enviar'')', 'enviar admissão sem CPF');
update colaborador_privado set cpf = '000.000.000-00', ctps_numero = '0000000', ctps_serie = '000-0' where colaborador_id = '22222222-2222-2222-2222-222222222222';
select pg_temp.deve_falhar('select colaborador_transicao(''22222222-2222-2222-2222-222222222222'', ''enviar'')', 'motorista com CNH marcada como "não se aplica"');
update admissao_docs set path = 'x/y/cnh', nao_aplica = false where colaborador_id = '22222222-2222-2222-2222-222222222222' and doc = 12;
select pg_temp.confere(colaborador_transicao('22222222-2222-2222-2222-222222222222', 'enviar') = 'enviada_dp', 'com CPF e CNH a admissão segue para o DP');

-- demissão pedida pela obra e transferência com data
select pg_temp.deve_falhar('select colaborador_transicao((select id from ids where chapa = ''EX-02''), ''desligar'', ''{"demissao":"2026-12-20"}'')', 'ADM da obra desligar colaborador');
select colaborador_transicao((select id from ids where chapa = 'EX-02'), 'pedir_demissao', '{"motivo":"Fim da frente de serviço"}');
select pg_temp.como('1');
select pg_temp.confere((select demissao_pedida_motivo = 'Fim da frente de serviço' and demissao_pedida_por = 'ADM Teste' and situacao = 'ativo' from colaboradores where chapa = 'EX-02')
  and (select count(*) = 1 from notificacoes where titulo = 'Demissão pedida pela obra'), 'obra pede a demissão com motivo; o DP é avisado e o colaborador segue ativo');
select pg_temp.deve_falhar('select colaborador_transicao((select id from ids where chapa = ''EX-01''), ''transferir'', ''{"obra_id":"0b0a0000-0000-0000-0000-000000000002","data":"2026-12-10"}'')', 'transferir com ponto lançado depois da data');
select pg_temp.deve_falhar('select colaborador_transicao((select id from ids where chapa = ''EX-01''), ''transferir'', jsonb_build_object(''obra_id'', ''0b0a0000-0000-0000-0000-000000000002'', ''data'', current_date + 5))', 'transferir com data futura');
select pg_temp.deve_falhar('select colaborador_transicao((select id from ids where chapa = ''EX-01''), ''transferir'', jsonb_build_object(''obra_id'', ''0b0a0000-0000-0000-0000-000000000002'', ''data'', ''2026-12-16'', ''equipe_id'', (select id from equipes limit 1)))', 'transferir para equipe que não é da obra de destino');
select colaborador_transicao((select id from ids where chapa = 'EX-01'), 'transferir', '{"obra_id":"0b0a0000-0000-0000-0000-000000000002","data":"2026-12-16"}');
select pg_temp.confere((select obra_id = '0b0a0000-0000-0000-0000-000000000002' from colaboradores where chapa = 'EX-01')
  and (select count(*) = 1 and bool_and(data = '2026-12-16' and por = 'DP Teste') from colab_transferencias), 'transferência com data e histórico (de, para, quando, quem)');
\echo ACEITE PESSOAL COMPLEMENTOS: TODOS OS TESTES PASSARAM
