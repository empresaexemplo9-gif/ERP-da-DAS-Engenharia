-- Teste de aceite da seção 12 (acesso, controle e leitura por foto) sobre a obra fictícia DEMO-001:
-- perfil apontador, travas de cadastro incompleto, registro das leituras por foto e painel de divergências.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),
  ('00000000-0000-0000-0000-00000000000b','apontador@teste'),('00000000-0000-0000-0000-00000000000f','apontador2@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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
create or replace function pg_temp.caminho(p text) returns void language sql as $$ select set_config('request.path', p, false) $$;
select id as obra from obras limit 1 \gset
select id as eq from equipamentos limit 1 \gset
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000b','apontador','Apontador Um', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000f','apontador','Apontador Dois', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));

-- 12.1 Perfil apontador: digita e anexa a ficha, não confere e não enxerga valores
select pg_temp.como('b');
select pg_temp.confere(meu_perfil()::text = 'apontador' and sou_apontador(), 'perfil apontador reconhecido');
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) values ('77777777-7777-7777-7777-777777777701', :'obra', 'aplicacao', '2026-12-20', 'SER.CBUQ', '{"faixa":"C"}');
insert into ficha_linhas (ficha_id, ordem, dados) values ('77777777-7777-7777-7777-777777777701', 1, '{"ticket":"T9","peso":"25,5","estaca_ini":"10","estaca_fim":"12"}');
update fichas set obs = 'chuva à tarde' where id = '77777777-7777-7777-7777-777777777701';
select pg_temp.confere((select criado_por = 'Apontador Um' and not conferida and obs = 'chuva à tarde' from fichas where id = '77777777-7777-7777-7777-777777777701'), 'apontador cria e completa a ficha do dia');
select pg_temp.deve_falhar('update fichas set conferida = true', 'apontador marcar a ficha como conferida');
select pg_temp.deve_falhar('select ficha_conferir_ext(''77777777-7777-7777-7777-777777777701'', 25.5, ''t'', null, null)', 'apontador conferir e lançar na produção');
select pg_temp.deve_falhar(format('insert into fichas (obra_id, tipo, data, servico, conferida) values (%L, ''aplicacao'', ''2026-12-20'', ''SER.CBUQ'', true)', :'obra'), 'apontador criar ficha já conferida');
select ficha_anexar('77777777-7777-7777-7777-777777777701', :'obra' || '/fichas/77777777-7777-7777-7777-777777777701/1-foto.jpg');
select pg_temp.confere((select anexo_path is not null from fichas where id = '77777777-7777-7777-7777-777777777701'), 'apontador anexa a foto da ficha');
select pg_temp.deve_falhar(format('select ficha_anexar(''77777777-7777-7777-7777-777777777701'', %L)', :'obra' || '/compras/x.jpg'), 'apontador anexar fora da pasta de fichas');
select pg_temp.confere((select count(*) from contrato_itens) = 0 and (select count(*) from compras) = 0 and (select count(*) from equipamentos) = 0 and (select count(*) from veiculos_terceiros) = 0 and (select count(*) from producao) = 0,
  'apontador não lê contrato, compras, frota, veículos nem produção');
select pg_temp.confere((select string_agg(k, ',' order by k) from jsonb_object_keys(campo_contexto()) k) = 'depositos,equipamentos,insumos,materiais,obras,servicos,veiculos', 'contexto de campo traz só os cadastros da ficha');
select pg_temp.confere(campo_contexto()::text !~* 'preco|valor|iss|desagio|pix|banco|cnpj', 'contexto de campo não traz preço, valor nem dado de fornecedor');
select pg_temp.confere(jsonb_typeof(campo_parametros(:'obra', '2026-12-20')) = 'object', 'parâmetros técnicos do planejamento chegam à ficha');
-- barreira de pedidos: fora da lista do apontador, o pedido nem chega à tabela
select pg_temp.caminho('/fichas'); select fn_pre_requisicao();
select pg_temp.caminho('/rpc/campo_contexto'); select fn_pre_requisicao();
select pg_temp.caminho('/producao'); select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador pedir a tabela de produção');
select pg_temp.caminho('/fornecedores'); select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador pedir a tabela de fornecedores');
select pg_temp.caminho('/rpc/rel_painel'); select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador pedir o painel de relatórios');
select pg_temp.como('c'); select fn_pre_requisicao();
select pg_temp.confere(campo_contexto() is null, 'a barreira não afeta os outros perfis e o contexto de campo é só do apontador');
-- apontador sem obra vinculada e a regra "só as próprias"
select pg_temp.como('f');
select pg_temp.confere((select count(*) from fichas) = 0 and jsonb_array_length(campo_contexto() -> 'obras') = 0, 'apontador sem obra vinculada não vê ficha nem obra');
select pg_temp.deve_falhar(format('insert into fichas (obra_id, tipo, data, servico) values (%L, ''aplicacao'', ''2026-12-20'', ''SER.CBUQ'')', :'obra'), 'apontador lançar ficha em obra sem vínculo');
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000f','apontador','Apontador Dois', array(select id from obras));
select pg_temp.como('f'); select pg_temp.confere((select count(*) from fichas where id = '77777777-7777-7777-7777-777777777701') = 1, 'por padrão o apontador vê as fichas abertas da obra');
reset role; insert into regras (chave, obra_id, valor) values ('apontador_so_proprias', null, 'true');
select pg_temp.como('f'); select pg_temp.confere((select count(*) from fichas where id = '77777777-7777-7777-7777-777777777701') = 0, 'com a regra ligada, o apontador vê só as próprias fichas');
reset role; delete from regras where chave = 'apontador_so_proprias';
-- depois de conferida pelo controller, o apontador não altera, não exclui e não troca a foto
select pg_temp.como('c'); select ficha_conferir_ext('77777777-7777-7777-7777-777777777701', null, null, null, null);
select pg_temp.como('b');
update fichas set obs = 'depois' where id = '77777777-7777-7777-7777-777777777701';
delete from fichas where id = '77777777-7777-7777-7777-777777777701';
select pg_temp.confere((select conferida and obs = 'chuva à tarde' from fichas where id = '77777777-7777-7777-7777-777777777701'), 'ficha conferida fica fora do alcance do apontador');
select pg_temp.deve_falhar(format('select ficha_anexar(''77777777-7777-7777-7777-777777777701'', %L)', :'obra' || '/fichas/77777777-7777-7777-7777-777777777701/2.jpg'), 'apontador trocar a foto de ficha conferida');
insert into fichas (id, obra_id, tipo, data, servico) values ('77777777-7777-7777-7777-777777777702', :'obra', 'usina', '2026-12-20', 'SER.CBUQ');
select excluir_com_motivo('fichas', '77777777-7777-7777-7777-777777777702', 'lançada por engano');
select pg_temp.confere((select count(*) from fichas where id = '77777777-7777-7777-7777-777777777702') = 0, 'apontador exclui com motivo a própria ficha ainda não conferida');

-- 12.2 Travas para cadastro incompleto
select pg_temp.como('c');
select pg_temp.deve_falhar('insert into fornecedores (razao) values (''Fornecedor Sem Documento'')', 'fornecedor novo sem CNPJ ou CPF');
insert into fornecedores (id, razao, cnpj) values ('88888888-8888-8888-8888-888888888801', 'Fornecedor Completo Fictício', '11.222.333/0001-81');
select pg_temp.deve_falhar('update fornecedores set cnpj = '''' where id = ''88888888-8888-8888-8888-888888888801''', 'apagar o CNPJ de um fornecedor');
select pg_temp.como('d');
select pg_temp.deve_falhar(format('insert into obra_trechos (obra_id, nome) values (%L, ''Trecho sem estaca'')', :'obra'), 'trecho ativo sem estacas nem km');
insert into obra_trechos (obra_id, nome, km_ini, km_fim) values (:'obra', 'Trecho por km', 1, 2);
select pg_temp.deve_falhar(format('insert into equipamentos (codigo, descricao, propriedade, valor, valor_unidade, medidor, obra_id, modelo_id) values (''AL-1'', ''Alugado sem locador'', ''alugado'', 100, ''hora'', ''horimetro'', %L, (select id from chk_modelos limit 1))', :'obra'), 'equipamento alugado sem locador');
select pg_temp.deve_falhar(format('insert into equipamentos (codigo, descricao, propriedade, valor, valor_unidade, medidor, obra_id, locador, modelo_id) values (''AL-2'', ''Alugado sem valor'', ''alugado'', 0, ''hora'', ''horimetro'', %L, ''Locadora Fictícia'', (select id from chk_modelos limit 1))', :'obra'), 'equipamento alugado sem valor');
insert into equipamentos (codigo, descricao, propriedade, valor, valor_unidade, medidor, obra_id, locador, modelo_id) values ('AL-3', 'Alugado completo', 'alugado', 90, 'hora', 'horimetro', :'obra', 'Locadora Fictícia', (select id from chk_modelos limit 1));
-- fornecedor antigo, cadastrado antes da trava: continua editável, mas não entra em compra nova e aparece nas pendências
reset role; set session_replication_role = replica;
insert into fornecedores (id, razao) values ('88888888-8888-8888-8888-888888888802', 'Antigo Sem Documento');
insert into compras (obra_id, fornecedor_id, tipo_doc, numero, data_emissao, obs) values (:'obra', '88888888-8888-8888-8888-888888888802', 'NF', '0', '2026-12-01', 'Compra antiga de exemplo');
set session_replication_role = origin;
select pg_temp.como('c');
select pg_temp.deve_falhar(format('insert into compras (obra_id, fornecedor_id, tipo_doc, numero, data_emissao, obs) values (%L, ''88888888-8888-8888-8888-888888888802'', ''NF'', ''1'', ''2026-12-20'', ''Reposição'')', :'obra'), 'compra com fornecedor sem CNPJ ou CPF');
update fornecedores set prazo_dias = 28 where id = '88888888-8888-8888-8888-888888888802';
select pg_temp.confere((select prazo_dias = 28 from fornecedores where id = '88888888-8888-8888-8888-888888888802'), 'fornecedor antigo sem documento continua editável');
select pg_temp.confere(exists (select 1 from cadastro_pendencias(:'obra') where gravidade = 'trava' and grupo = 'Fornecedores' and item = 'Antigo Sem Documento'), 'pendências listam o fornecedor em uso sem documento');
select pg_temp.como('b'); select pg_temp.confere((select count(*) from cadastro_pendencias(:'obra')) = 0, 'apontador não recebe a lista de pendências');
reset role; insert into regras (chave, obra_id, valor) values ('trava_cadastro_incompleto', null, 'false');
select pg_temp.como('c'); insert into fornecedores (razao) values ('Sem Documento Com Regra Desligada');
select pg_temp.confere(exists (select 1 from fornecedores where razao = 'Sem Documento Com Regra Desligada'), 'com a regra desligada o cadastro incompleto é aceito');
reset role; delete from regras where chave = 'trava_cadastro_incompleto';

-- 12.3 Leitura por foto: o registro da leitura fica no banco; só a função de leitura e o próprio usuário mexem nele
select pg_temp.como('b');
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) values ('77777777-7777-7777-7777-777777777703', :'obra', 'aplicacao', '2026-12-21', 'SER.CBUQ', '{"faixa":"C","esp_projeto":"5"}');
insert into ficha_linhas (ficha_id, ordem, dados) values ('77777777-7777-7777-7777-777777777703', 1, '{"ticket":"T1","peso":"25,5","placa":"ABC1D23"}'), ('77777777-7777-7777-7777-777777777703', 2, '{"ticket":"T2","peso":"24"}');
select pg_temp.deve_falhar(format('select leitura_ia_iniciar(%L, ''nota'', null, ''{}'', null)', :'obra'), 'apontador ler nota por foto');
select leitura_ia_iniciar(:'obra', 'ficha', 'Aplicação de CBUQ', '{"peso":"Peso (t)","ticket":"Ticket","faixa":"Faixa"}', 'x/fichas/y.jpg') as l1 \gset
select leitura_ia_concluir(:'l1', '{"campos":{"faixa":"C","esp_projeto":"5,0"},"linhas":[{"ticket":"T1","peso":"26,5","placa":"abc-1d23"},{"ticket":"T2","peso":"24,0"},{"ticket":"T3","peso":"10"}]}', '{"duvidas":["3.peso"]}', 'modelo-teste', 1200, 300);
select pg_temp.confere((select situacao = 'lida' and modelo = 'modelo-teste' and tokens_entrada = 1200 and por = 'Apontador Um' from leituras_ia where id = :'l1'), 'leitura concluída guarda o que foi lido, o modelo e o uso');
select leitura_ia_aplicar(:'l1', '{"campos":{"faixa":"C"},"linhas":[{"ticket":"T1","peso":"25,5"},{"ticket":"T2","peso":"24"},{"ticket":"T3","peso":"12"}]}', 'fichas', '77777777-7777-7777-7777-777777777703');
select pg_temp.confere((select situacao = 'aplicada' and ref_tabela = 'fichas' from leituras_ia where id = :'l1'), 'leitura conferida fica ligada ao lançamento');
select pg_temp.deve_falhar(format('insert into leituras_ia (obra_id, tipo) values (%L, ''ficha'')', :'obra'), 'gravar leitura direto na tabela');
select pg_temp.deve_falhar('update leituras_ia set lido = ''{}''', 'alterar o que foi lido direto na tabela');
select pg_temp.como('f'); select pg_temp.confere((select count(*) from leituras_ia) = 0, 'um apontador não vê a leitura do outro');
select pg_temp.deve_falhar(format('select leitura_ia_aplicar(%L, ''{}'', ''fichas'', ''77777777-7777-7777-7777-777777777703'')', :'l1'), 'aplicar a leitura de outro usuário');
select pg_temp.como('a');
select pg_temp.deve_falhar(format('select leitura_ia_iniciar(%L, ''ficha'', null, ''{}'', null)', :'obra'), 'ADM de equipamentos ler ficha por foto');
select leitura_ia_iniciar(:'obra', 'abastecimento', null, '{"litros":"Litros","medidor_abast":"Medidor","posto":"Posto"}', null) as l2 \gset
select leitura_ia_concluir(:'l2', '{"campos":{"litros":"120","medidor_abast":"1500","posto":"Posto Fictício"}}');
reset role;
insert into equip_apontamentos (id, obra_id, equipamento_id, data, servico, horas_trab, horas_paradas, horas_disposicao, horas_manutencao, motivo_parada, litros, medidor_abast, medidor_ini, medidor_fim, encerrante_ini, encerrante_fim)
  values ('99999999-9999-9999-9999-999999999901', :'obra', :'eq', '2026-12-21', 'SER.CBUQ', 8, 1, 0, 0, 'Chuva', 102, 1500, 9000, 9006, 5000, 5120);
select pg_temp.como('a'); select leitura_ia_aplicar(:'l2', null, 'equip_apontamentos', '99999999-9999-9999-9999-999999999901');
reset role; insert into regras (chave, obra_id, valor) values ('ia_leituras_dia', null, '2');
select pg_temp.como('a'); select pg_temp.deve_falhar(format('select leitura_ia_iniciar(%L, ''abastecimento'', null, ''{}'', null)', :'obra'), 'leitura acima do limite diário da obra');
reset role; update regras set chave = 'ia_leitura_ativa', valor = 'false' where chave = 'ia_leituras_dia';
select pg_temp.como('a'); select pg_temp.deve_falhar(format('select leitura_ia_iniciar(%L, ''abastecimento'', null, ''{}'', null)', :'obra'), 'leitura com a regra desligada');
reset role; delete from regras where chave = 'ia_leitura_ativa';

-- 12.4 Divergências: foto × lançamento × valor calculado
set session_replication_role = replica;
insert into producao (obra_id, data, servico, quantidade, unidade, estaca_ini, estaca_fim, largura, espessura, conferido) values
  (:'obra', '2026-12-21', 'SER.PAV', 400, 'm³', 0, 10, 7, 0.15, true), (:'obra', '2026-12-21', 'SER.PAV', 215, 'm³', 10, 20, 7, 0.15, true), (:'obra', '2026-12-21', 'SER.COMPL', 1000, 'm²', 0, 10, 7, null, true);
insert into fichas (id, obra_id, tipo, data, servico, cabecalho, conferida) values ('77777777-7777-7777-7777-777777777704', :'obra', 'usina', '2026-12-21', 'SER.CBUQ', '{}', true);
insert into ficha_linhas (ficha_id, ordem, dados) values ('77777777-7777-7777-7777-777777777704', 1, '{"ticket":"T1","bruto":"40","tara":"15"}'), ('77777777-7777-7777-7777-777777777704', 2, '{"ticket":"T2","bruto":"39","tara":"15"}');
set session_replication_role = origin;
select pg_temp.como('c');
create temp table d as select * from divergencias(:'obra', '2026-12-01', '2026-12-31');
grant select on d to authenticated;
select pg_temp.confere(exists (select 1 from d where tipo = 'Ficha: foto × digitado' and campo like 'Linha 1 · Peso%' and lancado = '25,5' and comparado = '26,5' and comparado_com = 'foto · ajustado ao conferir a leitura'), 'ficha: valor ajustado na conferência da leitura aparece como divergência da foto');
-- o período filtra pela data do lançamento (a ficha é de 21/12), não pelo dia em que a foto foi lida
select pg_temp.confere(exists (select 1 from divergencias(:'obra', '2026-12-21', '2026-12-21') where tipo = 'Ficha: foto × digitado' and campo like 'Linha 1 · Peso%'), 'período só com o dia da ficha: a divergência da foto aparece');
select pg_temp.confere(not exists (select 1 from divergencias(:'obra', '2026-12-22', greatest(date '2026-12-31', current_date)) where tipo = 'Ficha: foto × digitado' and data = '2026-12-21'), 'período que só contém o dia da leitura: a ficha de 21/12 não aparece');
select pg_temp.confere(exists (select 1 from d where tipo = 'Ficha: foto × digitado' and campo like 'Linha 3 · Peso%' and comparado_com = 'foto · alterado depois da leitura'), 'ficha: linha lida que não está mais lançada aparece como alterada depois da leitura');
select pg_temp.confere(not exists (select 1 from d where tipo = 'Ficha: foto × digitado' and (campo like 'Linha 2%' or campo like '%Placa%' or campo like '%placa%' or campo ilike '%esp%')), 'ficha: diferença só de formato (vírgula, hífen, maiúscula) não vira divergência');
select pg_temp.confere(exists (select 1 from d where tipo = 'Abastecimento: foto × lançado' and campo = 'Litros' and lancado::numeric = 102 and comparado = '120'), 'abastecimento: litros da foto × litros lançados');
select pg_temp.confere(not exists (select 1 from d where tipo = 'Abastecimento: foto × lançado' and campo in ('Posto', 'posto', 'Medidor')), 'abastecimento: campo igual ou que não existe no lançamento fica fora da comparação');
select pg_temp.confere(exists (select 1 from d where tipo = 'Litros × encerrante' and lancado::numeric = 102 and comparado::numeric = 120), 'litros lançados × diferença do encerrante');
select pg_temp.confere(exists (select 1 from d where tipo = 'Horas × horímetro' and lancado::numeric = 8 and comparado::numeric = 6), 'horas trabalhadas × avanço do horímetro');
select pg_temp.confere(exists (select 1 from d where tipo = 'Aplicado × pesagem da usina' and lancado::numeric = 25.5 and comparado::numeric = 25), 'peso aplicado × pesagem do mesmo ticket na usina');
select pg_temp.confere((select count(*) from d where tipo = 'Quantidade × dimensões do lançamento') = 2, 'quantidade × dimensões: aponta os dois lançamentos fora da tolerância e poupa o que está dentro');
select pg_temp.confere(not exists (select 1 from d where tipo = 'Horas do dia × jornada'), 'sem jornada configurada, as horas do dia não são conferidas');
select pg_temp.deve_falhar(format('select divergencia_revisar(%L, %L, ''  '')', :'obra', (select chave from d where tipo = 'Litros × encerrante')), 'marcar divergência como revisada sem nota');
select divergencia_revisar(:'obra', (select chave from d where tipo = 'Litros × encerrante'), 'Bomba aferida; lançamento corrigido no dia seguinte.');
select pg_temp.confere((select revisada and revisao_por = 'Controller Teste' and revisao_nota like 'Bomba aferida%' from divergencias(:'obra', '2026-12-01', '2026-12-31') where tipo = 'Litros × encerrante'), 'divergência revisada guarda a nota e quem revisou');
select divergencia_reabrir(:'obra', (select chave from d where tipo = 'Litros × encerrante'));
select pg_temp.confere((select count(*) filter (where revisada) from divergencias(:'obra', '2026-12-01', '2026-12-31')) = 0, 'divergência reaberta volta para a lista');
select pg_temp.deve_falhar(format('select * from divergencias(%L, ''2026-12-31'', ''2026-12-01'')', :'obra'), 'período invertido');
reset role; insert into regras (chave, obra_id, valor) values ('equip_jornada_h', null, '8'), ('divergencia_tolerancia_pct', null, '1');
select pg_temp.como('c');
select pg_temp.confere(exists (select 1 from divergencias(:'obra', '2026-12-01', '2026-12-31') where tipo = 'Horas do dia × jornada' and lancado::numeric = 9 and comparado::numeric = 8), 'com a jornada configurada, horas do dia que não fecham aparecem');
select pg_temp.confere((select count(*) from divergencias(:'obra', '2026-12-01', '2026-12-31') where tipo = 'Quantidade × dimensões do lançamento') = 3, 'tolerância menor passa a apontar o lançamento que antes ficava dentro');
select pg_temp.como('b');
select pg_temp.confere((select count(*) from divergencias(:'obra', '2026-12-01', '2026-12-31')) = 0, 'apontador não recebe divergências');
select pg_temp.deve_falhar(format('select divergencia_revisar(%L, ''x'', ''nota'')', :'obra'), 'apontador marcar divergência como revisada');
-- estaca fora dos limites da obra entra nas divergências (revisar estacas)
reset role;
update obras set estaca_ini = 0, estaca_fim = 500 where id = :'obra';
insert into producao (obra_id, data, servico, quantidade, unidade, estaca_ini, estaca_fim) values (:'obra', '2026-12-20', 'SER.PAV', 10, 't', 480, 520), (:'obra', '2026-12-20', 'SER.PAV', 10, 't', 100, 120);
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 1 and bool_and(lancado = '480 a 520' and comparado = '0 a 500' and diferenca = 20 and tela = 'producao') from divergencias(:'obra', '2026-12-20', '2026-12-20') where tipo = 'Estacas fora dos limites da obra'),
  'produção com estaca 520 numa obra que vai até a 500 aparece nas divergências; a que está dentro dos limites não');
reset role;
select pg_temp.confere((select count(distinct tabela) from auditoria where tabela in ('leituras_ia', 'divergencia_revisoes')) = 2, 'leituras e revisões de divergência ficam na auditoria');
select 'ACEITE SEÇÃO 12: TODOS OS TESTES PASSARAM' as resultado;
