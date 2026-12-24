-- Teste de aceite da seção 13 (etapas seguintes) sobre a obra fictícia DEMO-001:
-- lançamento em campo sem internet (envio que não duplica) e integrações com sistemas de abastecimento e de balança.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),
  ('00000000-0000-0000-0000-00000000000b','apontador@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-00000000000f','adm@teste');
grant usage on schema public, auth to authenticated, anon;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.fora() returns void language sql as $$ select set_config('role','anon',false), set_config('request.jwt.claim.sub','',false) $$;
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
select id as forn from fornecedores limit 1 \gset
select id as mat from insumos limit 1 \gset
select id as patio from depositos limit 1 \gset
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000b','apontador','Apontador Um', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000f','adm','Administrativo Sem Obra', '{}');
reset role;
-- tanque de diesel fictício, para o abastecimento
insert into insumos (id, codigo, descricao, unidade, combustivel) values ('99999999-9999-9999-9999-999999999901', 'DIESEL-DEMO', 'Diesel demonstrativo', 'L', true);
insert into depositos (id, obra_id, nome, tipo, insumo_id) values ('99999999-9999-9999-9999-999999999902', :'obra', 'Tanque demonstrativo', 'Tanque', '99999999-9999-9999-9999-999999999901');
insert into est_mov (obra_id, deposito_id, insumo_id, data, tipo, quantidade, obs) values (:'obra', '99999999-9999-9999-9999-999999999902', '99999999-9999-9999-9999-999999999901', '2026-12-01', 'inventario', 5000, 'Saldo inicial do teste');

-- 13.1 Lançamento sem internet: o aparelho cria o registro com identificador próprio e reenviar não duplica
select pg_temp.como('b');
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) values ('13131313-0000-0000-0000-000000000001', :'obra', 'viagens', '2026-12-22', 'SER.TERRA', '{"material":"Solo"}') on conflict (id) do nothing;
insert into ficha_linhas (ficha_id, ordem, dados) values ('13131313-0000-0000-0000-000000000001', 1, '{"viagens":"3"}');
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) values ('13131313-0000-0000-0000-000000000001', :'obra', 'viagens', '2026-12-22', 'SER.TERRA', '{"material":"Outro"}') on conflict (id) do nothing;
select pg_temp.confere((select count(*) = 1 and min(cabecalho ->> 'material') = 'Solo' from fichas where id = '13131313-0000-0000-0000-000000000001'), 'ficha reenviada pelo aparelho não duplica nem sobrescreve');
select sinc_registrar('13131313-0000-0000-0000-000000000001', 'ficha', now() - interval '3 hours', 'Celular do apontador');
select sinc_registrar('13131313-0000-0000-0000-000000000001', 'ficha', now(), 'Outro aparelho');
select pg_temp.confere((select count(*) = 1 and min(aparelho) = 'Celular do apontador' and min(por) = 'Apontador Um' and bool_and(digitado_em < recebido_em - interval '2 hours') from sinc_envios where id = '13131313-0000-0000-0000-000000000001'),
  'o envio fica registrado uma vez só, com a hora em que foi digitado no aparelho');
select sinc_registrar('13131313-0000-0000-0000-000000000001', 'ficha', now() + interval '2 days', 'Relógio adiantado');
select pg_temp.deve_falhar('select sinc_registrar(''13131313-0000-0000-0000-000000000099'', ''ficha'', now(), null)', 'registrar envio de lançamento que não existe');
select pg_temp.deve_falhar('select sinc_registrar(''13131313-0000-0000-0000-000000000001'', ''folha'', now(), null)', 'registrar envio de tipo que não é de campo');
select pg_temp.caminho('/rpc/sinc_registrar'); select fn_pre_requisicao();
select pg_temp.caminho('/sinc_envios'); select fn_pre_requisicao();
select pg_temp.caminho('/requisicoes'); select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador pedir a tabela de requisições');
select pg_temp.caminho('/rpc/integracao_caixa'); select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador abrir a caixa de integrações');
select pg_temp.caminho('');
-- requisição e abastecimento digitados sem internet pelo ADM de equipamentos
select pg_temp.como('a');
insert into requisicoes (id, obra_id, data, tipo, fornecedor_id, descricao, valor, servico, cc) values ('13131313-0000-0000-0000-000000000002', :'obra', '2026-12-22', 'fornecimento', :'forn', 'Filtro de ar (lançado sem internet)', 180.5, 'SER.PAV', (select codigo from centros_custo order by ordem limit 1));
select pg_temp.deve_falhar(format('insert into requisicoes (id, obra_id, data, tipo, fornecedor_id, descricao, valor, servico, cc) values (''13131313-0000-0000-0000-000000000002'', %L, ''2026-12-22'', ''fornecimento'', %L, ''Repetida'', 1, ''SER.PAV'', (select codigo from centros_custo order by ordem limit 1))', :'obra', :'forn'),
  'a mesma requisição enviada duas vezes (o aparelho trata como já enviada)');
select sinc_registrar('13131313-0000-0000-0000-000000000002', 'requisicao', now() - interval '1 hour', 'Tablet da obra');
insert into equip_apontamentos (id, obra_id, equipamento_id, data, servico, litros, medidor_abast, abast_origem, deposito_id, horas_trab, horas_paradas)
  values ('13131313-0000-0000-0000-000000000003', :'obra', :'eq', '2026-12-22', 'SER.PAV', 120, 1510, 'tanque', '99999999-9999-9999-9999-999999999902', 0, 0);
select sinc_registrar('13131313-0000-0000-0000-000000000003', 'abastecimento', now() - interval '30 minutes', 'Tablet da obra');
select pg_temp.confere((select count(*) from sinc_envios) = 2, 'cada um vê os próprios envios feitos sem internet');
select pg_temp.confere((select status = 'solicitada' and solicitado_por = 'Campo Teste' from requisicoes where id = '13131313-0000-0000-0000-000000000002'), 'a requisição que veio do aparelho entra para aprovação como qualquer outra');
select pg_temp.como('c'); select pg_temp.confere((select count(*) from sinc_envios) = 3 and (select string_agg(distinct ref_tabela, ',' order by ref_tabela) from sinc_envios) = 'equip_apontamentos,fichas,requisicoes', 'o controller vê tudo o que chegou dos aparelhos');
select pg_temp.como('f'); select pg_temp.confere((select count(*) from sinc_envios) = 0, 'quem não tem a obra não vê os envios');
select pg_temp.deve_falhar('select sinc_registrar(''13131313-0000-0000-0000-000000000002'', ''requisicao'', now(), null)', 'registrar envio em obra sem vínculo');
select pg_temp.fora(); select pg_temp.deve_falhar('select sinc_registrar(''13131313-0000-0000-0000-000000000002'', ''requisicao'', now(), null)', 'registrar envio sem estar logado');

-- 13.2 Integrações: chaves por obra, criadas pelo diretor ou engenheiro e mostradas uma única vez
select pg_temp.como('c'); select pg_temp.deve_falhar(format('select integracao_chave_criar(%L, ''Bomba'', array[''abastecimento''], ''{}'')', :'obra'), 'controller criar chave de integração');
select pg_temp.como('d');
select integracao_chave_criar(:'obra', 'Sistema de bomba fictício', array['abastecimento'], '{}') as chave_ab \gset
select integracao_chave_criar(:'obra', 'Balança fictícia', array['pesagem'], jsonb_build_object('deposito_id', :'patio', 'servico', 'SER.PAV')) as chave_ba \gset
select pg_temp.confere(:'chave_ab' like 'ear\_%' and length(:'chave_ab') = 68 and :'chave_ab' <> :'chave_ba', 'cada integração recebe uma chave própria');
select pg_temp.confere((select count(*) = 2 and bool_and(final = right(case when nome like 'Sistema%' then :'chave_ab' else :'chave_ba' end, 4)) from integracao_chaves), 'a lista mostra só o final da chave');
select pg_temp.deve_falhar('select hash from integracao_chaves', 'ler o resumo guardado da chave');
select pg_temp.deve_falhar(format('select integracao_chave_criar(%L, '' '', array[''abastecimento''], ''{}'')', :'obra'), 'chave sem nome');
select pg_temp.deve_falhar(format('select integracao_chave_criar(%L, ''X'', array[''folha''], ''{}'')', :'obra'), 'chave para tipo que não existe');

-- o sistema externo chama sem login, só com a chave
select pg_temp.fora();
select pg_temp.deve_falhar('select integracao_receber(''ear_chave_que_nao_existe_000000000000'', ''abastecimento'', ''[{"data":"2026-12-22","equipamento":"EQ-DEMO","litros":10}]'')', 'chave inválida');
select pg_temp.deve_falhar(format('select integracao_receber(%L, ''pesagem'', ''[{"data":"2026-12-22","ticket":"1","liquido":10}]'')', :'chave_ab'), 'chave de abastecimento enviando pesagem');
select pg_temp.deve_falhar(format('select integracao_receber(%L, ''abastecimento'', ''{"data":"2026-12-22"}'')', :'chave_ab'), 'corpo que não é uma lista');
select pg_temp.deve_falhar('select count(*) from integracao_recebidos', 'ler a caixa de entrada sem login');
select integracao_receber(:'chave_ab', 'abastecimento', '[
  {"id":"AB-1001","Data":"22/12/2026 07:40","Prefixo":"eq-demo","Litros":"85,5","Horímetro":"1.530,5","Bomba":"Tanque demonstrativo","Frentista":"Colaborador A","Encerrante Inicial":"10.000","Encerrante Final":"10.085,5"},
  {"id":"AB-1002","data":"2026-12-22","hora":"15:10","equipamento":"CAM-99","litros":60},
  {"id":"AB-1003","data":"2026-12-22","equipamento":"EQ-DEMO","litros":0},
  {"id":"AB-1004","data":"31/02/2026","equipamento":"EQ-DEMO","litros":30},
  {"id":"AB-1005","equipamento":"EQ-DEMO","litros":30,"data":"2099-01-01"},
  {"id":"AB-1006","data":"2026-12-22","litros":30}]'::jsonb) as r1 \gset
select pg_temp.confere((:'r1'::jsonb ->> 'recebidos')::int = 2 and (:'r1'::jsonb ->> 'repetidos')::int = 0 and jsonb_array_length(:'r1'::jsonb -> 'recusados') = 4 and (:'r1'::jsonb ->> 'lancados_sozinhos')::int = 0,
  'abastecimentos válidos entram na caixa; os inválidos voltam com o motivo, linha a linha');
select pg_temp.confere(:'r1'::jsonb -> 'recusados' @> '[{"linha":3},{"linha":4},{"linha":5},{"linha":6}]' and :'r1'::jsonb::text ~ 'litros' and :'r1'::jsonb::text ~ 'data futura' and :'r1'::jsonb::text ~ 'sem equipamento', 'motivos da recusa: litros, data inválida, data futura e sem equipamento');
select integracao_receber(:'chave_ab', 'abastecimento', '[{"id":"AB-1001","data":"2026-12-22","equipamento":"EQ-DEMO","litros":85.5}]'::jsonb) as r2 \gset
select pg_temp.confere((:'r2'::jsonb ->> 'recebidos')::int = 0 and (:'r2'::jsonb ->> 'repetidos')::int = 1, 'registro reenviado pelo sistema externo não duplica');
select integracao_receber(:'chave_ba', 'pesagem', '[
  {"Ticket":"TK-501","Data":"2026-12-22","Hora":"09:15","Placa":"abc-1d23","Peso Bruto":"41.250","Tara":"15.100","Material":"Material demonstrativo","CNPJ":"00.000.000/0000-00","Motorista":"Colaborador B"},
  {"ticket":"TK-502","data":"2026-12-22","placa":"ABC1D23","liquido":"26,4","unidade":"t","material":"Brita que não existe","fornecedor":"Pedreira Sem Cadastro"},
  {"ticket":"TK-503","data":"2026-12-22","hora":"10:02","placa":"XYZ9A88","bruto":39800,"tara":14200,"sentido":"saída","transportador":"Transportadora Fictícia"},
  {"ticket":"TK-504","data":"2026-12-22","bruto":10,"tara":12}]'::jsonb) as r3 \gset
select pg_temp.confere((:'r3'::jsonb ->> 'recebidos')::int = 3 and jsonb_array_length(:'r3'::jsonb -> 'recusados') = 1, 'pesagens entram na caixa; peso líquido negativo é recusado');
reset role;
select pg_temp.confere((select dados ->> 'liquido' = '26.150' and dados ->> 'bruto' = '41.250' and dados ->> 'placa' = 'ABC1D23' and dados ->> 'hora' = '09:15' and dados ->> 'sentido' = 'entrada' from integracao_recebidos where dados ->> 'ticket' = 'TK-501'),
  'peso em kg vira tonelada, placa e hora ficam no padrão do sistema');
select pg_temp.confere((select dados ->> 'liquido' = '25.600' and dados ->> 'sentido' = 'saida' from integracao_recebidos where dados ->> 'ticket' = 'TK-503'), 'pesagem de saída é reconhecida e calculada por bruto menos tara');
select pg_temp.confere((select dados ->> 'litros' = '85.5' and dados ->> 'medidor' = '1530.5' and dados ->> 'encerrante_fim' = '10085.5' and dados ->> 'hora' = '07:40' and dados ->> 'data' = '2026-12-22' from integracao_recebidos where chave_externa = 'AB-1001'),
  'números com vírgula e ponto de milhar e data brasileira são lidos certo');
select pg_temp.confere((select recebidos = 2 and ultimo_uso is not null from integracao_chaves where nome like 'Sistema%'), 'a chave registra o último uso e quantos registros trouxe');

-- conferência humana: a caixa sugere o que casa com os cadastros e só lança quando a pessoa confirma
select pg_temp.como('a');
select pg_temp.confere((select count(*) = 5 and count(*) filter (where pode_lancar) = 5 from integracao_caixa(:'obra')), 'o ADM de equipamentos vê abastecimentos e pesagens pendentes');
select pg_temp.confere((select sugestao ->> 'equipamento_id' = :'eq' and sugestao ->> 'deposito_id' = '99999999-9999-9999-9999-999999999902' and sugestao ->> 'servico' = 'SER.PAV' and (sugestao ->> 'completo')::boolean and sugestao ->> 'alerta' is null
  from integracao_caixa(:'obra') where dados ->> 'id_externo' = 'AB-1001'), 'abastecimento: equipamento, tanque e serviço sugeridos pelo cadastro');
select pg_temp.confere((select sugestao ->> 'equipamento_id' is null and not (sugestao ->> 'completo')::boolean from integracao_caixa(:'obra') where dados ->> 'id_externo' = 'AB-1002'), 'equipamento que não está no cadastro fica para a pessoa escolher');
select pg_temp.confere((select sugestao ->> 'fornecedor_id' = :'forn' and sugestao ->> 'insumo_id' = :'mat' and sugestao ->> 'deposito_id' = :'patio' and (sugestao ->> 'completo')::boolean from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-501'),
  'pesagem: fornecedor pelo CNPJ, material pelo nome, depósito e serviço pelos padrões da chave');
select pg_temp.confere((select sugestao ->> 'fornecedor_id' is null and sugestao ->> 'insumo_id' is null and not (sugestao ->> 'completo')::boolean from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-502'), 'fornecedor e material sem cadastro não são inventados');
select pg_temp.deve_falhar(format('select integracao_lancar(%L)', (select id from integracao_recebidos where chave_externa = 'AB-1002')), 'lançar abastecimento sem equipamento do cadastro');
select id as i1 from integracao_caixa(:'obra') where dados ->> 'id_externo' = 'AB-1001' \gset
select integracao_lancar(:'i1', (select sugestao - 'completo' - 'equipamento' from integracao_caixa(:'obra') where id = :'i1')) as ap1 \gset
select pg_temp.confere((select litros = 85.5 and medidor_abast = 1530.5 and abast_origem = 'tanque' and deposito_id = '99999999-9999-9999-9999-999999999902' and encerrante_fim = 10085.5 and abast_hora = '07:40' and abast_resp = 'Colaborador A' and obs like 'Recebido por integração:%'
  from equip_apontamentos where id = :'ap1'), 'abastecimento confirmado vira lançamento com litros, medidor, encerrantes e tanque');
select pg_temp.confere((select count(*) = 1 and sum(quantidade) = -85.5 from est_mov where apontamento_id = :'ap1'), 'o abastecimento da integração baixa o estoque do tanque');
select pg_temp.confere((select situacao = 'lancado' and ref_tabela = 'equip_apontamentos' and ref_id = :'ap1' and tratado_por = 'Campo Teste' and not automatico from integracao_recebidos where id = :'i1'), 'a caixa guarda quem conferiu e qual lançamento nasceu');
select pg_temp.deve_falhar(format('select integracao_lancar(%L)', :'i1'), 'lançar duas vezes o mesmo registro');
select pg_temp.deve_falhar(format('select integracao_reabrir(%L)', :'i1'), 'reabrir registro cujo lançamento ainda existe');
select pg_temp.deve_falhar(format('select integracao_ignorar(%L, '' '')', (select id from integracao_recebidos where chave_externa = 'AB-1002')), 'ignorar registro sem dizer o motivo');
select integracao_ignorar((select id from integracao_recebidos where chave_externa = 'AB-1002'), 'Caminhão de outra obra');
select pg_temp.confere((select situacao = 'ignorado' and mensagem = 'Caminhão de outra obra' from integracao_recebidos where chave_externa = 'AB-1002'), 'registro ignorado guarda o motivo');
select integracao_reabrir((select id from integracao_recebidos where chave_externa = 'AB-1002'));
select pg_temp.confere((select situacao = 'pendente' from integracao_recebidos where chave_externa = 'AB-1002'), 'registro ignorado pode voltar para a conferência');
-- pesagem de entrada: vira entrada de material por ticket
select id as i2 from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-501' \gset
select integracao_lancar(:'i2', (select sugestao - 'completo' from integracao_caixa(:'obra') where id = :'i2')) as en1 \gset
select pg_temp.confere((select ticket = 'TK-501' and quantidade = 26.15 and fornecedor_id = :'forn' and insumo_id = :'mat' and deposito_id = :'patio' and servico = 'SER.PAV' and placa = 'ABC1D23' and motorista = 'Colaborador B' and por = 'Campo Teste'
  from entradas_material where id = :'en1'), 'pesagem de entrada confirmada vira entrada de material por ticket, em toneladas');
select pg_temp.confere((select sugestao ->> 'alerta' like 'Já existe entrada%' from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-502') is not true, 'ticket diferente não levanta alerta de repetido');
-- a pessoa corrige o que o sistema não casou e ajusta a quantidade antes de lançar
select id as i3 from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-502' \gset
select pg_temp.deve_falhar(format('select integracao_lancar(%L, ''{"servico":"SER.PAV"}'')', :'i3'), 'lançar pesagem sem fornecedor, material e depósito');
select integracao_lancar(:'i3', jsonb_build_object('destino', 'entrada', 'fornecedor_id', :'forn', 'insumo_id', :'mat', 'deposito_id', :'patio', 'servico', 'SER.PAV', 'quantidade', '26,1')) as en2 \gset
select pg_temp.confere((select quantidade = 26.1 and ticket = 'TK-502' from entradas_material where id = :'en2'), 'a quantidade ajustada na conferência é a que vale');
-- pesagem de saída: o ticket entra na ficha de usina do dia, que continua aberta para o controller conferir
select id as i4 from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-503' \gset
select pg_temp.confere((select sugestao ->> 'destino' = 'usina' and sugestao ->> 'servico' = 'SER.PAV' from integracao_caixa(:'obra') where id = :'i4'), 'pesagem de saída é sugerida para a ficha de usina');
select integracao_lancar(:'i4', '{"destino":"usina","servico":"SER.CBUQ"}') as fu1 \gset
select pg_temp.como('c');
select pg_temp.confere((select tipo = 'usina' and data = '2026-12-22' and servico = 'SER.CBUQ' and not conferida and criado_por = 'Campo Teste' from fichas where id = :'fu1'), 'a ficha de usina do dia é aberta pela integração, sem conferência');
select pg_temp.confere((select count(*) = 1 and min(dados ->> 'ticket') = 'TK-503' and min(dados ->> 'bruto') = '39.800' and min(dados ->> 'tara') = '14.200' and min(dados ->> 'placa') = 'XYZ9A88' and min(dados ->> 'hora') = '10:02' from ficha_linhas where ficha_id = :'fu1'),
  'o ticket vira uma linha da ficha, com bruto e tara em toneladas');
select pg_temp.fora();
select integracao_receber(:'chave_ba', 'pesagem', '[{"ticket":"TK-505","data":"2026-12-22","bruto":"40,0","tara":"14,0","unidade":"t","sentido":"saida"},{"ticket":"TK-503","data":"2026-12-23","liquido":25.6,"sentido":"saida"}]'::jsonb) as r4 \gset
select pg_temp.como('a');
select integracao_lancar((select id from integracao_recebidos where dados ->> 'ticket' = 'TK-505'), '{"destino":"usina","servico":"SER.CBUQ"}') as fu2 \gset
select pg_temp.como('c');
select pg_temp.confere(:'fu2' = :'fu1' and (select count(*) = 2 and max(ordem) = 2 from ficha_linhas where ficha_id = :'fu1'), 'o segundo ticket do dia entra na mesma ficha, na linha seguinte');
select pg_temp.confere((select count(*) = 1 and bool_and(not pode_lancar) from integracao_caixa(:'obra') where tipo = 'abastecimento'), 'o controller vê os abastecimentos recebidos, mas quem lança é o ADM de equipamentos');
select pg_temp.deve_falhar(format('select integracao_lancar(%L, ''{}'')', (select id from integracao_recebidos where chave_externa = 'AB-1002')), 'controller lançar abastecimento recebido');
select pg_temp.como('f'); select pg_temp.confere((select count(*) from integracao_caixa(:'obra')) = 0 and (select count(*) from integracao_recebidos) = 0, 'quem não tem a obra não vê a caixa de integrações');
select pg_temp.como('b'); select pg_temp.confere((select count(*) from integracao_recebidos) = 0, 'o apontador não vê a caixa de integrações');

-- arquivo exportado do sistema, enviado por quem está logado: mesmo caminho, mesma conferência
select pg_temp.como('a');
select integracao_importar(:'obra', 'abastecimento', '[{"data":"21/12/2026","placa":"EQ-DEMO","quantidade":"40","km":"1.480"},{"data":"21/12/2026","placa":"EQ-DEMO","quantidade":"40","km":"1.480"}]'::jsonb, 'bomba_dezembro.csv') as r5 \gset
select pg_temp.confere((:'r5'::jsonb ->> 'recebidos')::int = 1 and (:'r5'::jsonb ->> 'repetidos')::int = 1, 'arquivo importado: a linha repetida no próprio arquivo entra uma vez só');
select pg_temp.confere((select origem = 'Arquivo: bomba_dezembro.csv' and recebido_por = 'Campo Teste' and chave_id is null from integracao_recebidos where dados ->> 'litros' = '40'), 'o registro do arquivo guarda o nome do arquivo e quem importou');
select pg_temp.como('c'); select pg_temp.deve_falhar(format('select integracao_importar(%L, ''abastecimento'', ''[{"data":"21/12/2026","placa":"EQ-DEMO","quantidade":"1"}]'', ''x.csv'')', :'obra'), 'controller importar arquivo de abastecimento');
select integracao_importar(:'obra', 'pesagem', '[{"numero":"TK-600","data":"20/12/2026","peso":"12,5","produto":"MAT-DEMO","emitente":"Fornecedor Fictício Ltda"}]'::jsonb, 'balanca.csv') as r6 \gset
select pg_temp.confere((select sugestao ->> 'fornecedor_id' = :'forn' and sugestao ->> 'insumo_id' = :'mat' and sugestao ->> 'deposito_id' is null from integracao_caixa(:'obra') where dados ->> 'ticket' = 'TK-600'), 'arquivo de balança: fornecedor pelo nome e material pelo código; depósito fica para a pessoa');

-- regra da empresa: lançar sozinho o que chega completo (desligada por padrão)
reset role; insert into regras (chave, obra_id, valor) values ('integracao_lancar_sozinho', null, 'true');
select pg_temp.fora();
select integracao_receber(:'chave_ab', 'abastecimento', '[
  {"id":"AB-2001","data":"2026-12-23","hora":"08:00","equipamento":"EQ-DEMO","litros":70,"medidor":1545,"tanque":"Tanque demonstrativo"},
  {"id":"AB-2002","data":"2026-12-23","equipamento":"NAO-EXISTE","litros":20},
  {"id":"AB-2003","data":"2026-12-22","equipamento":"EQ-DEMO","litros":85.5}]'::jsonb) as r7 \gset
select pg_temp.confere((:'r7'::jsonb ->> 'recebidos')::int = 3 and (:'r7'::jsonb ->> 'lancados_sozinhos')::int = 1, 'com a regra ligada, só o registro completo e sem alerta é lançado sozinho');
reset role;
select pg_temp.confere((select situacao = 'lancado' and automatico and tratado_por like 'Lançado sozinho%' and exists (select 1 from equip_apontamentos a where a.id = ref_id and a.litros = 70 and a.medidor_abast = 1545) from integracao_recebidos where chave_externa = 'AB-2001'),
  'o lançado sozinho fica marcado como automático');
select pg_temp.confere((select situacao = 'pendente' from integracao_recebidos where chave_externa = 'AB-2002') and (select situacao = 'pendente' from integracao_recebidos where chave_externa = 'AB-2003'),
  'equipamento desconhecido e possível repetido continuam esperando a conferência');
select pg_temp.como('a');
select pg_temp.confere((select sugestao ->> 'alerta' like 'Já existe abastecimento%' from integracao_caixa(:'obra') where dados ->> 'id_externo' = 'AB-2003'), 'a caixa avisa quando já existe abastecimento igual');
-- mês fechado: nem o lançamento sozinho (sem pessoa logada) nem a conferência entram em mês fechado
reset role; insert into fechamentos (obra_id, competencia, status, fechado_por, fechado_em) values (:'obra', '2026-10-01', 'fechado', 'Diretor Teste', now());
select pg_temp.fora();
select integracao_receber(:'chave_ab', 'abastecimento', '[{"id":"AB-3001","data":"2026-10-15","equipamento":"EQ-DEMO","litros":33,"medidor":1200,"tanque":"Tanque demonstrativo"}]'::jsonb) as r8 \gset
select pg_temp.confere((:'r8'::jsonb ->> 'recebidos')::int = 1 and (:'r8'::jsonb ->> 'lancados_sozinhos')::int = 0, 'registro completo de mês fechado é recebido, mas não é lançado sozinho');
reset role;
select pg_temp.confere((select situacao = 'pendente' from integracao_recebidos where chave_externa = 'AB-3001') and not exists (select 1 from equip_apontamentos where litros = 33 and data = '2026-10-15'), 'nada entrou no mês fechado');
select pg_temp.como('a');
select pg_temp.confere((select sugestao ->> 'alerta' like 'O mês deste registro está fechado%' from integracao_caixa(:'obra') where dados ->> 'id_externo' = 'AB-3001'), 'a caixa avisa que o mês do registro está fechado');
select pg_temp.deve_falhar($$select integracao_lancar((select id from integracao_recebidos where chave_externa = 'AB-3001'), '{}'::jsonb)$$, 'conferir e lançar em mês fechado');
reset role; delete from fechamentos where obra_id = :'obra' and competencia = '2026-10-01'; delete from integracao_recebidos where chave_externa = 'AB-3001';
reset role; delete from regras where chave = 'integracao_lancar_sozinho';
-- limite diário por chave e revogação
insert into regras (chave, obra_id, valor) values ('integracao_itens_dia', null, '5');
select pg_temp.fora(); select pg_temp.deve_falhar(format('select integracao_receber(%L, ''abastecimento'', ''[{"id":"AB-3001","data":"2026-12-23","equipamento":"EQ-DEMO","litros":1}]'')', :'chave_ab'), 'passar do limite diário de registros da integração');
reset role; delete from regras where chave = 'integracao_itens_dia';
select pg_temp.como('c'); select pg_temp.deve_falhar(format('select integracao_chave_alterar(%L, null, false)', (select id from integracao_chaves where nome like 'Sistema%')), 'controller revogar chave');
select pg_temp.como('d'); select integracao_chave_alterar((select id from integracao_chaves where nome like 'Sistema%'), null, false);
select pg_temp.confere((select not ativa and revogada_por is not null and revogada_em is not null from integracao_chaves where nome like 'Sistema%'), 'a chave revogada guarda quem revogou');
select pg_temp.deve_falhar(format('select integracao_chave_alterar(%L, null, true)', (select id from integracao_chaves where nome like 'Sistema%')), 'reativar chave revogada');
select pg_temp.fora(); select pg_temp.deve_falhar(format('select integracao_receber(%L, ''abastecimento'', ''[{"id":"AB-3002","data":"2026-12-23","equipamento":"EQ-DEMO","litros":1}]'')', :'chave_ab'), 'usar chave revogada');
-- excluído o lançamento, o registro pode voltar para a conferência
select pg_temp.como('d');
delete from entradas_material where id = :'en2';
select integracao_reabrir(:'i3');
select pg_temp.confere((select situacao = 'pendente' and ref_id is null from integracao_recebidos where id = :'i3'), 'excluído o lançamento, o registro volta para a conferência');
-- auditoria: o tratamento de cada registro e as chaves ficam registrados
reset role;
select pg_temp.confere((select count(*) from auditoria where tabela = 'integracao_recebidos' and acao = 'UPDATE') >= 6 and (select count(*) from auditoria where tabela = 'integracao_chaves') >= 3, 'tratamento dos registros e mudanças nas chaves ficam na auditoria');
select pg_temp.confere((select count(*) from auditoria where tabela = 'integracao_chaves' and (antes::text ~ 'ear_[0-9a-f]{20}' or depois::text ~ 'ear_[0-9a-f]{20}')) = 0, 'a chave em si nunca é gravada, nem na auditoria');
\echo 'ACEITE SEÇÃO 13: TODOS OS TESTES PASSARAM'
