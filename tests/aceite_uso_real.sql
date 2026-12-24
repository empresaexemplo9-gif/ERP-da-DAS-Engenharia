-- Teste de aceite do início do uso real: a limpeza tira tudo o que é de demonstração e, a partir do banco vazio,
-- a presidência (acesso total) e cada setor conseguem alimentar a plataforma nas suas tabelas.
\set ON_ERROR_STOP 1
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
grant usage on schema public, auth to authenticated, anon;

-- antes da limpeza: a primeira conta vira acesso total; contas de demonstração e um pouco de histórico
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-00000000000d','presidencia@teste', '{"nome":"Presidente Teste"}');
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000e1','engenheiro@demo.ear'), ('00000000-0000-0000-0000-0000000000e2','apontador@demo.ear');
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-0000000000e1','engenheiro','Engenheiro de demonstração', array(select id from obras));
update obras set municipio = 'Município de exemplo 2' where codigo = 'DEMO-001';
reset role;
select pg_temp.confere((select count(*) from auditoria) > 0 and (select count(*) from obras where codigo = 'DEMO-001') = 1, 'antes: há obra de demonstração e histórico de auditoria');

\ir ../supabase/implantacao/limpar_demonstracao.sql

select pg_temp.confere((select count(*) from obras) = 0, 'limpeza: nenhuma obra');
select pg_temp.confere((select (select count(*) from fornecedores) + (select count(*) from insumos) + (select count(*) from equipamentos) + (select count(*) from colaboradores) + (select count(*) from funcoes)
  + (select count(*) from equipes) + (select count(*) from depositos) + (select count(*) from producao) + (select count(*) from equip_apontamentos) + (select count(*) from compras) + (select count(*) from medicoes)
  + (select count(*) from planejamentos) + (select count(*) from contrato_itens) + (select count(*) from ponto_dias) + (select count(*) from lancamentos_custo) + (select count(*) from est_mov)) = 0,
  'limpeza: nenhum cadastro fictício nem lançamento');
select pg_temp.confere((select count(*) from auth.users where email like '%@demo.ear') = 0 and (select count(*) from perfis where email like '%@demo.ear') = 0, 'limpeza: contas de demonstração removidas');
select pg_temp.confere((select perfil = 'diretor' from perfis where email = 'presidencia@teste'), 'limpeza: a conta real continua, com acesso total');
select pg_temp.confere((select count(*) from servicos) >= 16 and (select count(*) from centros_custo) >= 48 and (select count(*) from ctb_contas) > 0 and (select count(*) from folha_faixas) > 0
  and (select count(*) from folha_rubricas) > 0 and (select count(*) from chk_modelos) > 0 and (select count(*) from imp_federais) > 0 and (select count(*) from feriados) > 0,
  'limpeza: serviços, centros de custo, plano de contas, tabelas da folha, tributos, feriados e modelos de checklist ficam');
select pg_temp.confere((select count(*) = 1 and bool_and(motivo like 'Início do uso real%') from auditoria), 'limpeza: a auditoria recomeça com o registro da limpeza');
select pg_temp.confere(not exists (select 1 from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal and t.tgenabled = 'D'),
  'limpeza: todas as travas do banco voltam ligadas');
\ir ../supabase/implantacao/limpar_demonstracao.sql
select pg_temp.confere((select count(*) = 1 from auditoria) and (select count(*) from perfis) = 1, 'rodar a limpeza de novo não muda nada');

-- contas novas: ficam aguardando e quem tem acesso total é avisado
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-00000000000e','eng@teste','{"nome":"Engenheiro Teste"}'), ('00000000-0000-0000-0000-00000000000c','controller@teste','{}'),
  ('00000000-0000-0000-0000-00000000000a','equip@teste','{}'), ('00000000-0000-0000-0000-000000000002','adm@teste','{}'), ('00000000-0000-0000-0000-000000000003','fin@teste','{}'),
  ('00000000-0000-0000-0000-000000000001','dp@teste','{}'), ('00000000-0000-0000-0000-00000000000b','apontador@teste','{}'), ('00000000-0000-0000-0000-000000000009','socio@teste','{"nome":"Sócio Teste"}');
select pg_temp.confere((select count(*) = 8 from perfis where perfil = 'pendente'), 'conta nova nasce aguardando liberação');
select pg_temp.confere((select count(*) = 8 and bool_and(perfil = 'diretor' and tela = 'usuarios') from notificacoes where titulo = 'Nova conta aguardando liberação')
  and exists (select 1 from notificacoes where corpo like 'Engenheiro Teste criou a conta%') and exists (select 1 from notificacoes where corpo like 'controller@teste criou a conta%'),
  'cada conta nova avisa quem tem acesso total, com o nome ou o e-mail');

-- presidência: acesso total, cargo, empresa, primeira obra e liberação dos setores
select pg_temp.como('d');
select pg_temp.confere((select (implantacao_situacao() ->> 'obras')::int = 0 and (implantacao_situacao() ->> 'pendentes')::int = 8 and not (implantacao_situacao() ->> 'empresa')::boolean), 'primeiros passos: nada feito, 8 contas aguardando');
select usuario_definir('00000000-0000-0000-0000-00000000000d', 'diretor', 'Presidente Teste', '{}', 'Presidente (CEO)');
select pg_temp.confere((select cargo = 'Presidente (CEO)' and perfil = 'diretor' from perfis where user_id = '00000000-0000-0000-0000-00000000000d'), 'cargo “Presidente (CEO)” gravado, com acesso total');
select pg_temp.deve_falhar($$select usuario_definir('00000000-0000-0000-0000-00000000000d', 'engenheiro', 'Presidente Teste', '{}')$$, 'tirar o próprio acesso total');
update empresa set razao = 'Empresa de Teste S.A.', cnpj = '11.222.333/0001-81';
insert into obras (codigo, nome, cliente, contrato, data_inicio, prazo_dias) values ('OB-01', 'Primeira obra do teste', 'Cliente do teste', 'CT-01/2027', '2026-12-01', 360);
select id as obra from obras where codigo = 'OB-01' \gset
select usuario_definir('00000000-0000-0000-0000-00000000000e', 'engenheiro', 'Engenheiro Teste', array[:'obra'::uuid], 'Engenheiro residente');
select usuario_definir('00000000-0000-0000-0000-00000000000c', 'controller', 'Controller Teste', array[:'obra'::uuid]);
select usuario_definir('00000000-0000-0000-0000-00000000000a', 'adm_equip', 'Equipamentos Teste', array[:'obra'::uuid]);
select usuario_definir('00000000-0000-0000-0000-000000000002', 'adm', 'Administrativo Teste', array[:'obra'::uuid]);
select usuario_definir('00000000-0000-0000-0000-000000000003', 'financeiro', 'Financeiro Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-000000000001', 'dp', 'DP Teste', array[:'obra'::uuid]);
select usuario_definir('00000000-0000-0000-0000-00000000000b', 'apontador', 'Apontador Teste', array[:'obra'::uuid]);
select usuario_definir('00000000-0000-0000-0000-000000000009', 'diretor', 'Sócio Teste', '{}', 'Diretor');
select pg_temp.confere((select cargo = 'Engenheiro residente' from perfis where user_id = '00000000-0000-0000-0000-00000000000e') and (select cargo is null from perfis where user_id = '00000000-0000-0000-0000-00000000000c'), 'cargo é opcional e fica por pessoa');
select usuario_definir('00000000-0000-0000-0000-00000000000e', 'engenheiro', 'Engenheiro Teste', array[:'obra'::uuid]);
select pg_temp.confere((select cargo = 'Engenheiro residente' from perfis where user_id = '00000000-0000-0000-0000-00000000000e'), 'redefinir o acesso sem informar cargo mantém o cargo');
select pg_temp.confere((select (s ->> 'obras')::int = 1 and (s ->> 'pendentes')::int = 0 and (s ->> 'usuarios')::int = 9 and (s ->> 'empresa')::boolean and (s ->> 'sem_obra')::int = 0
  and (s -> 'por_perfil' ->> 'diretor')::int = 2 and (s -> 'por_perfil' ->> 'apontador')::int = 1 from (select implantacao_situacao() s) x), 'primeiros passos: empresa, obra e 9 pessoas liberadas, 2 com acesso total');
-- duas pessoas com acesso total: uma pode deixar de ter; a última, não
select usuario_definir('00000000-0000-0000-0000-000000000009', 'engenheiro', 'Sócio Teste', array[:'obra'::uuid]);
select pg_temp.como('9');
select pg_temp.deve_falhar($$select usuario_definir('00000000-0000-0000-0000-00000000000b', 'diretor', 'Apontador Teste', '{}')$$, 'quem não tem acesso total liberar acesso');
select pg_temp.confere((select implantacao_situacao() is null), 'a situação da implantação só aparece para quem tem acesso total');

-- cada setor alimenta as suas tabelas na obra nova
select pg_temp.como('e');
insert into contrato_itens (obra_id, codigo, descricao, unidade, preco_unit, grupo_reajuste, servico) values (:'obra', '1.1', 'Base de brita graduada', 'm3', 180, 'pav', 'SER.PAV');
insert into contrato_revisoes (obra_id, numero, nome) values (:'obra', 0, 'Projeto original');
insert into contrato_qtd select r.id, i.id, 5000 from contrato_revisoes r, contrato_itens i where r.obra_id = :'obra' and i.obra_id = :'obra';
select pg_temp.confere((select count(*) = 1 from contrato_qtd q join contrato_itens i on i.id = q.item_id where i.obra_id = :'obra'), 'engenharia: contrato da obra (item, revisão e quantidade)');
select pg_temp.como('2');
insert into fornecedores (razao, cnpj, tipo, prazo_dias) values ('Pedreira do Teste Ltda', '11.444.777/0001-61', 'Fornecedor de material', 28);
select pg_temp.confere((select count(*) = 1 from fornecedores), 'administrativo: fornecedor');
select pg_temp.como('c');
insert into insumos (codigo, descricao, unidade, cc, estoque) values ('BGS', 'Brita graduada simples', 't', 'CC0045', true);
insert into depositos (obra_id, nome, tipo) values (:'obra', 'Pátio da usina', 'Pátio');
insert into producao (obra_id, data, servico, item_id, frente, quantidade, unidade) select :'obra', '2026-12-02', 'SER.PAV', id, 'Frente 1', 120, 'm3' from contrato_itens where obra_id = :'obra';
select pg_temp.confere((select count(*) from insumos) = 1 and (select count(*) from depositos) = 1 and (select count(*) from producao) = 1, 'controladoria: insumo, depósito e produção do dia');
select pg_temp.como('a');
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, consumo_padrao, obra_id, servico) values ('RC-01', 'Rolo compactador liso', 'Rolo compactador', 'proprio', 0, 'hora', 12, :'obra', 'SER.PAV');
select pg_temp.deve_falhar(format($$insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas) select %L, id, '2026-12-02', 'SER.PAV', 8, 0 from equipamentos where codigo = 'RC-01'$$, :'obra'), 'apontar equipamento sem checklist de entrada');
reset role; select set_config('request.jwt.claim.sub', '', false);   -- o checklist de entrada (com fotos) tem aceite próprio; aqui ele entra pronto
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status) select obra_id, id, 'entrada', '2026-12-01 07:00', 0, 'finalizado' from equipamentos where codigo = 'RC-01';
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas) select :'obra', id, '2026-12-02', 'SER.PAV', 8, 0 from equipamentos where codigo = 'RC-01';
select pg_temp.confere((select count(*) from equipamentos) = 1 and (select count(*) from equip_apontamentos) = 1, 'equipamentos: cadastro da frota e apontamento diário');
select id as rc from equipamentos where codigo = 'RC-01' \gset
select pg_temp.como('1');
insert into funcoes (nome, salario_ref, tipo) values ('Operador de rolo', 3100, 'direto');
insert into colaboradores (obra_id, nome, funcao_id, tipo, servico, admissao) select :'obra', 'Pessoa do Teste', id, 'direto', 'SER.PAV', '2026-12-01' from funcoes;
select pg_temp.confere((select count(*) from funcoes) = 1 and (select count(*) from colaboradores) = 1, 'departamento pessoal: função e admissão de colaborador (nasce em levantamento)');
select pg_temp.como('3');
insert into fin_contas (nome, banco, agencia, conta) values ('Conta movimento', 'Banco do Teste', '0001', '12345-6');
select pg_temp.confere((select count(*) from fin_contas where nome = 'Conta movimento') = 1, 'financeiro: conta bancária');
select pg_temp.como('b');
insert into fichas (obra_id, tipo, data, servico, cabecalho) values (:'obra', 'usina', '2026-12-02', 'SER.CBUQ', '{}');
select pg_temp.confere((select count(*) from fichas) = 1, 'apontador: ficha de campo');
-- cada setor fica no que é seu
select pg_temp.deve_falhar($$insert into fornecedores (razao, cnpj, tipo) values ('Outro Ltda', '22.333.444/0001-81', 'Fornecedor de material')$$, 'apontador cadastrar fornecedor');
select pg_temp.como('1');
select pg_temp.deve_falhar(format($$insert into producao (obra_id, data, servico, frente, quantidade, unidade) values (%L, '2026-12-03', 'SER.PAV', 'Frente 1', 10, 'm3')$$, :'obra'), 'departamento pessoal lançar produção');
select pg_temp.como('3');
select pg_temp.deve_falhar(format($$insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas) values (%L, %L, '2026-12-03', 'SER.PAV', 8, 0)$$, :'obra', :'rc'), 'financeiro lançar apontamento de equipamento');

-- presidência: lança em qualquer setor
select pg_temp.como('d');
insert into fornecedores (razao, cnpj, tipo, prazo_dias) values ('Transportadora do Teste Ltda', '33.555.888/0001-10', 'Transportador', 30);
insert into insumos (codigo, descricao, unidade, cc, estoque) values ('CAP', 'Cimento asfáltico', 't', 'CC0045', true);
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, consumo_padrao, obra_id, servico) values ('VB-01', 'Vibroacabadora', 'Vibroacabadora', 'proprio', 300, 'hora', 18, :'obra', 'SER.CBUQ');
reset role; select set_config('request.jwt.claim.sub', '', false);
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status) select obra_id, id, 'entrada', '2026-12-01 07:00', 0, 'finalizado' from equipamentos where codigo = 'VB-01';
 select pg_temp.como('d');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_paradas) select :'obra', id, '2026-12-02', 'SER.CBUQ', 8, 0 from equipamentos where codigo = 'VB-01';
insert into funcoes (nome, salario_ref, tipo) values ('Encarregado de pavimentação', 4200, 'direto');
insert into colaboradores (obra_id, nome, funcao_id, tipo, servico, admissao) select :'obra', 'Outra Pessoa do Teste', id, 'direto', 'SER.PAV', '2026-12-01' from funcoes where nome like 'Encarregado%';
insert into producao (obra_id, data, servico, item_id, frente, quantidade, unidade) select :'obra', '2026-12-03', 'SER.PAV', id, 'Frente 1', 90, 'm3' from contrato_itens where obra_id = :'obra';
insert into fichas (obra_id, tipo, data, servico, cabecalho) values (:'obra', 'viagens', '2026-12-03', 'SER.TERRA', '{}');
insert into fin_contas (nome, banco) values ('Conta aplicação', 'Banco do Teste');
insert into contrato_itens (obra_id, codigo, descricao, unidade, preco_unit, grupo_reajuste, servico) values (:'obra', '1.2', 'Imprimação', 'm2', 6, 'pav', 'SER.PAV');
select pg_temp.confere((select count(*) from fornecedores) = 2 and (select count(*) from insumos) = 2 and (select count(*) from equipamentos) = 2 and (select count(*) from equip_apontamentos) = 2 and (select count(*) from funcoes) = 2
  and (select count(*) from colaboradores) = 2 and (select count(*) from producao) = 2 and (select count(*) from fichas) = 2 and (select count(*) from fin_contas where nome like 'Conta%') = 2 and (select count(*) from contrato_itens) = 2,
  'presidência (acesso total): lança nas tabelas de todos os setores');
select pg_temp.confere((select (s ->> 'fornecedores')::int = 2 and (s ->> 'equipamentos')::int = 2 and (s ->> 'colaboradores')::int = 2 and (s ->> 'contratos')::int = 1 and (s ->> 'bancos')::int >= 2 and (s ->> 'lancamentos')::int = 6
  from (select implantacao_situacao() s) x), 'primeiros passos acompanham o que os setores lançaram');
reset role;
select pg_temp.confere((select count(*) > 10 and bool_or(usuario_nome = 'Presidente Teste') and bool_or(usuario_nome = 'Apontador Teste') from auditoria where em > now() - interval '1 hour' and usuario is not null),
  'a auditoria nova registra quem lançou cada coisa');
\echo 'ACEITE USO REAL: TODOS OS TESTES PASSARAM'
