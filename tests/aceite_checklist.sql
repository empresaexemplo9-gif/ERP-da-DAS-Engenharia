-- Teste de aceite do checklist de equipamento sobre a obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste');
grant usage on schema public, auth to authenticated, anon;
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
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','ADM Equip', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select pg_temp.confere((select count(*) = 6 from chk_modelos) and (select count(*) = 23 from chk_itens i join chk_modelos m on m.id = i.modelo_id where m.nome = 'Caminhão de apoio')
  and (select count(*) = 29 from chk_itens i join chk_modelos m on m.id = i.modelo_id where m.nome = 'Caminhão espargidor'), 'seis modelos dos anexos 24 a 29, com os itens de cada tipo');

select pg_temp.como('a');
insert into equipamentos (id, codigo, descricao, propriedade, valor, obra_id, servico, modelo_id, email_dono, locador)
  select '55555555-5555-5555-5555-555555555555', 'RP-01', 'Rolo de pneu alugado', 'alugado', 180, o.id, 'SER.PAV', m.id, 'dono@exemplo.com', 'Locadora de exemplo' from obras o, chk_modelos m where m.nome = 'Rolo compactador de pneu';
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, current_date, ''SER.PAV'', 8 from equipamentos where codigo = ''RP-01''', 'apontar horas sem checklist de entrada');
select pg_temp.deve_falhar('select chk_novo(''55555555-5555-5555-5555-555555555555'', (select id from obras), ''diario'')', 'checklist diário antes do de entrada');
create temp table c as select chk_novo('55555555-5555-5555-5555-555555555555', (select id from obras), 'entrada') id; grant select on c to authenticated, anon;
select pg_temp.confere((select count(*) = 23 from chk_respostas where chk_id = (select id from c)), 'checklist nasce com todos os itens do modelo do equipamento');
select pg_temp.deve_falhar('select chk_finalizar((select id from c))', 'finalizar com itens sem resposta');
update chk_respostas set resposta = 'ok' where chk_id = (select id from c);
update chk_respostas set resposta = 'nao_ok', obs = 'desgaste irregular' where chk_id = (select id from c) and descricao = 'Verificar conservação dos pneus';
select pg_temp.deve_falhar('select chk_finalizar((select id from c))', 'item NÃO OK sem foto');
update chk_respostas set foto_path = 'x/y/pneu.jpg' where chk_id = (select id from c) and resposta = 'nao_ok';
select pg_temp.deve_falhar('select chk_finalizar((select id from c))', 'finalizar sem horímetro');
update chk set medidor = 4512, tanque = '1/4', origem_destino = 'Pátio do locador' where id = (select id from c);
select pg_temp.deve_falhar('select chk_finalizar((select id from c))', 'finalizar sem as fotos obrigatórias');
insert into chk_fotos (chk_id, tipo, path) select (select id from c), t, 'x/y/' || t || '.jpg' from unnest(array['frente','traseira','lateral_esq','lateral_dir','painel','pneus','tanque']) t;
select pg_temp.deve_falhar('select chk_finalizar((select id from c))', 'finalizar a entrada sem as duas assinaturas');
update chk set assinatura_path = 'x/y/ass.png', assinatura_operador_path = 'x/y/ass_op.png' where id = (select id from c);
select chk_finalizar((select id from c));
select pg_temp.confere((select status = 'finalizado' and validacao = 'pendente' from chk where id = (select id from c)), 'checklist de entrada finalizado fica aguardando a validação do dono');
select pg_temp.confere((select count(*) = 1 and min(descricao) like 'Pneus: Verificar conservação dos pneus · desgaste irregular' from ocorrencias where chk_id = (select id from c)), 'item NÃO OK abre ocorrência mecânica automaticamente');
select pg_temp.deve_falhar('update chk set medidor = 1 where id = (select id from c)', 'alterar checklist finalizado');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, current_date, 'SER.PAV', 8 from equipamentos where codigo = 'RP-01';
select pg_temp.confere(true, 'com o checklist de entrada o equipamento recebe apontamento');
select pg_temp.deve_falhar('select chk_novo(''55555555-5555-5555-5555-555555555555'', (select id from obras), ''entrada'')', 'segundo checklist de entrada sem saída');

-- dono do equipamento, sem login, pelo link
select set_config('role', 'anon', false), set_config('request.jwt.claim.sub', '', false);
select pg_temp.confere((select count(*) from pg_tables where schemaname = 'public' and has_table_privilege('anon', schemaname || '.' || tablename, 'select')) = 0, 'visitante sem login não lê nenhuma tabela');
select pg_temp.confere(chk_publico(gen_random_uuid()) is null, 'link com código errado não mostra nada');
create temp table tk as select null::uuid token; reset role; update tk set token = (select token from chk where id = (select id from c)); grant select on tk to anon; select set_config('role', 'anon', false);
select pg_temp.confere((select j->>'validacao' = 'pendente' and jsonb_array_length(j->'nao_ok') = 1 and j->>'equipamento' like 'RP-01%' from (select chk_publico((select token from tk)) j) x), 'dono vê o resumo do checklist pelo link');
select pg_temp.deve_falhar('select chk_responder((select token from tk), false, '''')', 'contestar sem dizer o motivo');
select chk_responder((select token from tk), false, 'Pneu saiu do pátio em bom estado');
select pg_temp.deve_falhar('select chk_responder((select token from tk), true, null)', 'responder duas vezes');
select pg_temp.como('a');
select pg_temp.confere((select validacao = 'contestado' and validacao_comentario like 'Pneu saiu%' and lido_em is not null and respondido_em is not null from chk where id = (select id from c)), 'contestação registrada com leitura, resposta e comentário');

-- saída encerra o equipamento na obra
create temp table s as select chk_novo('55555555-5555-5555-5555-555555555555', (select id from obras), 'saida') id; grant select on s to authenticated;
update chk_respostas set resposta = 'ok' where chk_id = (select id from s);
update chk_respostas set resposta = 'nao_ok', obs = 'vidro trincado', foto_path = 'x/y/vidro.jpg' where chk_id = (select id from s) and item_id = (select item_id from chk_respostas where chk_id = (select id from s) and descricao <> 'Verificar conservação dos pneus' order by ordem limit 1);
update chk set medidor = 5180, tanque = 'vazio', origem_destino = 'Devolução ao locador', assinatura_path = 'x/y/ass2.png', assinatura_operador_path = 'x/y/ass_op2.png' where id = (select id from s);
insert into chk_fotos (chk_id, tipo, path) select (select id from s), t, 'x/y/' || t || '.jpg' from unnest(array['frente','traseira','lateral_esq','lateral_dir','painel','pneus','tanque']) t;
select chk_finalizar((select id from s));
select pg_temp.confere((select count(*) = 1 from ocorrencias where chk_id = (select id from s) and descricao like '%estava OK na entrada') and (select count(*) = 1 from ocorrencias where chk_id = (select id from s) and descricao = 'Diferença entrada × saída: tanque entrou 1/4 e saiu vazio'),
  'saída: item que estava OK na entrada e tanque mais baixo viram ocorrência');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, current_date + 1, ''SER.PAV'', 8 from equipamentos where codigo = ''RP-01''', 'apontar depois do checklist de saída');
select pg_temp.confere((select s.medidor - e.medidor = 668 from chk e, chk s where e.id = (select id from c) and s.id = (select id from s)), 'entrada × saída: 668 horas no horímetro');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 3 from chk) and true, 'controller consulta os checklists da obra');
select pg_temp.deve_falhar('select chk_novo(''55555555-5555-5555-5555-555555555555'', (select id from obras), ''entrada'')', 'controller abrir checklist');
-- 0132 · equipamento que já estava na obra antes do primeiro checklist: data real de entrada informada pela diretoria ou engenharia
select pg_temp.como('a');
insert into equipamentos (id, codigo, descricao, propriedade, valor, obra_id, servico, modelo_id, email_dono, locador)
  select '66666666-6666-6666-6666-666666666666', 'RP-02', 'Rolo que já estava na obra', 'alugado', 180, o.id, 'SER.PAV', m.id, 'dono@exemplo.com', 'Locadora de exemplo' from obras o, chk_modelos m where m.nome = 'Rolo compactador de pneu';
create temp table c2 as select chk_novo('66666666-6666-6666-6666-666666666666', (select id from obras), 'entrada') id; grant select on c2 to authenticated, anon;
select pg_temp.deve_falhar('select chk_data_real((select id from c2), current_date - 20, ''Equipamento já estava na obra.'')', 'ADM de equipamentos informar a data real de entrada');
select pg_temp.como('d');
select pg_temp.deve_falhar('select chk_data_real((select id from c2), current_date + 1, ''Equipamento já estava na obra.'')', 'data real de entrada no futuro');
select pg_temp.deve_falhar('select chk_data_real((select id from c2), current_date - 20, ''ok'')', 'data real de entrada sem motivo');
select pg_temp.deve_falhar('select chk_data_real((select id from c), current_date - 20, ''Equipamento já estava na obra.'')', 'data real em checklist já finalizado');
select chk_data_real((select id from c2), current_date - 20, 'Equipamento já estava na obra no início do uso do sistema.');
select pg_temp.confere((select dia_br(data_hora) = current_date - 20 and obs like '%Entrada real em%já estava na obra%' from chk where id = (select id from c2)), 'diretoria informa a data real de entrada, com o motivo gravado no checklist');
select pg_temp.confere((select count(*) >= 1 from auditoria where tabela = 'chk' and registro_id = (select id from c2)::text and acao = 'UPDATE'), 'a mudança da data fica na auditoria');
select pg_temp.como('a');
update chk_respostas set resposta = 'ok' where chk_id = (select id from c2);
update chk set medidor = 100, tanque = '1/2', origem_destino = 'Já na obra', assinatura_path = 'x/y/a.png', assinatura_operador_path = 'x/y/b.png' where id = (select id from c2);
insert into chk_fotos (chk_id, tipo, path) select (select id from c2), t, 'x/y/' || t || '.jpg' from unnest(array['frente','traseira','lateral_esq','lateral_dir','painel','pneus','tanque']) t;
select chk_finalizar((select id from c2));
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, current_date - 15, 'SER.PAV', 8 from equipamentos where codigo = 'RP-02';
select pg_temp.confere((select count(*) = 1 from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id where e.codigo = 'RP-02'), 'com a data real, o equipamento recebe apontamento dos dias anteriores ao checklist');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, current_date - 25, ''SER.PAV'', 8 from equipamentos where codigo = ''RP-02''', 'apontamento antes da data real de entrada');
reset role;
select 'ACEITE CHECKLIST: TODOS OS TESTES PASSARAM' as resultado;
