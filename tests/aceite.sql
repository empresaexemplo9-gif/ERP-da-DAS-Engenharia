-- Teste de aceite reproduzível (roda sobre a obra fictícia DEMO-001).
-- Cada bloco "deve falhar" levanta erro se a operação proibida passar.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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

select pg_temp.confere((select perfil = 'diretor' from perfis where email = 'diretor@teste'), 'primeiro usuário vira diretor');
select pg_temp.confere((select perfil = 'pendente' from perfis where email = 'eng@teste'), 'demais usuários ficam pendentes');

-- pendente não enxerga nada
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 0 from obras), 'pendente não vê obras');

select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));

-- 1. planejamento aprovado está congelado (até para o diretor)
select pg_temp.deve_falhar('update plan_servicos set quantidade = 999', 'editar planejamento aprovado');
select pg_temp.deve_falhar('update planejamentos set nome = ''x''', 'renomear planejamento aprovado');
select pg_temp.deve_falhar('delete from plan_recursos', 'excluir recurso de planejamento aprovado');

-- 2/3. saldos separados: 20 aguardando medição, 20 a executar
select pg_temp.como('c');
select pg_temp.confere((select executado = 80 and medido = 60 and aguardando_medicao = 20 and a_executar = 20 from v_saldo_itens),
  'contrato 100 · executado 80 · medido 60 → 20 aguardando medição e 20 a executar');

-- 4. compra: sem anexo não segue; fluxo engenheiro → diretor; custo pendente aparece
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, obs)
  select '11111111-1111-1111-1111-111111111111', o.id, f.id, 'T-1', '2026-11-20', 'teste' from obras o, fornecedores f;
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc)
  values ('11111111-1111-1111-1111-111111111111', 'Brita', 10, 50, 'SER.PAV', 'CC0044');
insert into compra_parcelas (compra_id, vencimento, valor) values ('11111111-1111-1111-1111-111111111111', '2026-12-20', 500);
select pg_temp.deve_falhar('select compra_transicao(''11111111-1111-1111-1111-111111111111'',''enviar'')', 'enviar compra sem anexo');
update compras set anexo_path = 'x/y/nf.pdf' where id = '11111111-1111-1111-1111-111111111111';
select compra_transicao('11111111-1111-1111-1111-111111111111','enviar');
select pg_temp.deve_falhar('select compra_transicao(''11111111-1111-1111-1111-111111111111'',''aprovar'')', 'controller aprovar compra');
select pg_temp.deve_falhar('update compras set status = ''aprovada''', 'mudar situação direto na tabela');
select pg_temp.confere((select pendente from v_custos where compra_id = '11111111-1111-1111-1111-111111111111'), 'compra enviada entra no custo como pendente');
select pg_temp.como('e'); select compra_transicao('11111111-1111-1111-1111-111111111111','aprovar');
select pg_temp.deve_falhar('select compra_transicao(''11111111-1111-1111-1111-111111111111'',''aprovar'')', 'engenheiro aprovar no nível do diretor');
select pg_temp.como('d'); select compra_transicao('11111111-1111-1111-1111-111111111111','aprovar');
select pg_temp.confere((select status = 'aprovada' from compras where numero = 'T-1'), 'compra aprovada em dois níveis');

-- 5. fechamento e correção depois do fechamento
select pg_temp.como('c');
select pg_temp.deve_falhar('select fechar_mes((select id from obras), ''2026-11-01'')', 'controller fechar o mês');
select pg_temp.como('e'); select pg_temp.deve_falhar('select fechar_mes((select id from obras), ''2026-11-01'')', 'fechar o mês com desvio sem justificativa');
insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from obras), '2026-11-01', servico, cc, 'Desvio conferido com a produção do mês' from rd_pendencias((select id from obras), '2026-11-01'); insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from obras), '2026-11-01');
select pg_temp.como('c');
select pg_temp.deve_falhar('insert into producao (obra_id, data, servico, quantidade) select id, ''2026-11-28'', ''SER.PAV'', 1 from obras', 'lançar produção em mês fechado');
select pg_temp.deve_falhar('select reclassificar_item((select id from compra_itens where descricao = ''Brita''), ''SER.PAV'', ''CC0045'', ''erro de CC'')', 'controller reclassificar em mês fechado');
select pg_temp.deve_falhar('insert into compras (obra_id, fornecedor_id, numero, data_emissao, obs) select o.id, f.id, ''T-2'', ''2026-11-25'', ''x'' from obras o, fornecedores f', 'nova compra com data em mês fechado');
select pg_temp.como('e');
select pg_temp.deve_falhar('select reabrir_mes((select id from obras), ''2026-11-01'', ''teste'')', 'engenheiro reabrir o mês');
select pg_temp.como('d');
select pg_temp.deve_falhar('update producao set quantidade = 1', 'diretor alterar mês fechado sem justificativa');
select pg_temp.deve_falhar('select reclassificar_item((select id from compra_itens where descricao = ''Brita''), ''SER.PAV'', ''CC0045'', '''')', 'reclassificar sem justificativa');
select reclassificar_item((select id from compra_itens where descricao = 'Brita'), 'SER.PAV', 'CC0045', 'CC lançado errado');
select pg_temp.confere((select motivo = 'CC lançado errado' and antes->>'cc' = 'CC0044' and depois->>'cc' = 'CC0045' and usuario_nome = 'diretor@teste'
  from auditoria where tabela = 'compra_itens' and acao = 'UPDATE' order by id desc limit 1), 'auditoria guarda quem, quando, por quê, valor anterior e novo');
select pg_temp.confere((select (snapshot->>'custo')::numeric = 67500 from fechamentos), 'versão fechada original preservada no fechamento');

-- 6. visão de acesso: usuário de campo não vê financeiro nem pessoal
select pg_temp.como('a');
select pg_temp.confere((select count(*) from equip_apontamentos) > 0, 'ADM de equipamentos vê apontamentos de equipamento');
select pg_temp.confere((select count(*) = 0 from compras) and (select count(*) = 0 from lancamentos_custo) and (select count(*) = 0 from v_custos)
  and (select count(*) = 0 from planejamentos) and (select count(*) = 0 from funcoes) and (select count(*) = 0 from medicoes)
  and (select count(*) = 0 from contrato_itens) and (select count(*) = 0 from auditoria) and (select count(*) = 0 from projecoes),
  'ADM de equipamentos não vê compras, custos, folha, planejamento, contrato, medição nem auditoria');
select pg_temp.confere(resultado_mes((select id from obras), '2026-11-01') is null, 'resultado do mês negado ao usuário de campo');

-- 7. projeção versionada
select pg_temp.como('e');
select projecao_nova((select id from obras), 2026);
select pg_temp.confere((select realizado and custo = 67500 from projecao_meses where mes = 11), 'mês fechado entra na projeção como realizado');
select pg_temp.deve_falhar('update projecao_meses set custo = 1 where mes = 11', 'editar mês realizado na projeção');
update projecao_meses set custo = 20000 where mes = 12;
select projecao_salvar((select id from projecoes where numero = 1));
select pg_temp.deve_falhar('update projecao_meses set custo = 1 where mes = 12', 'editar projeção salva');
select pg_temp.deve_falhar('update projecoes set consideracoes = ''x''', 'editar texto de projeção salva');
select projecao_nova((select id from obras), 2026);
select pg_temp.confere((select count(*) = 2 from projecoes), 'segunda projeção criada sem alterar a primeira');
reset role;
select 'ACEITE: TODOS OS TESTES PASSARAM' as resultado;
