-- Teste de aceite dos pontos menores da revisão 4 (obra fictícia DEMO-001). Roda numa transação e desfaz tudo no fim.
\set ON_ERROR_STOP 1
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),
  ('00000000-0000-0000-0000-00000000000f','fin@teste'),('00000000-0000-0000-0000-00000000000a','adm@teste') on conflict do nothing;
insert into perfis (user_id, nome, perfil) values ('00000000-0000-0000-0000-00000000000d','Dir Teste','diretor'),('00000000-0000-0000-0000-00000000000e','Eng Teste','engenheiro'),
  ('00000000-0000-0000-0000-00000000000c','Controller Teste','controller'),('00000000-0000-0000-0000-00000000000f','Fin Teste','financeiro'),('00000000-0000-0000-0000-00000000000a','Adm Teste','adm')
  on conflict (user_id) do update set perfil = excluded.perfil, nome = excluded.nome;
insert into usuario_obras select u, (select id from obras where codigo = 'DEMO-001') from unnest(array['00000000-0000-0000-0000-00000000000e','00000000-0000-0000-0000-00000000000c','00000000-0000-0000-0000-00000000000a']::uuid[]) u on conflict do nothing;
grant usage on schema public, auth to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,true), set_config('request.jwt.claims','{"aal":"aal2"}',true) $$;
create function pg_temp.raiz() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true), set_config('request.jwt.claims','',true) $$;
create function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
create temp table o on commit drop as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table t (k text primary key, id uuid) on commit drop; grant all on t to authenticated;


-- 1. estoque: inventário e saída com data passada usam o saldo na data (80 un entraram em 10/11/2026)
select pg_temp.como('c');
create temp table k on commit drop as select (select id from depositos limit 1) dep, (select id from insumos where codigo = 'MAT-DEMO') ins; grant select on k to authenticated;
select est_movimentar('requisicao', (select dep from k), (select ins from k), 30, 'Reparo do canteiro');
select pg_temp.confere(est_saldo((select dep from k), (select ins from k)) = 50, 'saldo de hoje: 50 depois da requisição de 30');
select pg_temp.confere(est_movimentar('inventario', (select dep from k), (select ins from k), 80, 'Contagem de três dias atrás', null, hoje_br() - 3) = 0, 'inventário com data passada compara com o saldo daquela data (80): sem diferença');
select pg_temp.confere(est_movimentar('inventario', (select dep from k), (select ins from k), 75, 'Perda no manuseio', null, hoje_br() - 3) = -5, 'contagem de 75 três dias atrás grava −5');
select pg_temp.confere(est_saldo((select dep from k), (select ins from k)) = 45, 'o ajuste retroativo reflete no saldo de hoje: 45');
select pg_temp.confere(est_movimentar('inventario', (select dep from k), (select ins from k), 0, 'Antes da entrada', null, '2026-11-01') = 0, 'antes da compra o saldo era zero');
select pg_temp.deve_falhar($q$select est_movimentar('inventario', (select dep from k), (select ins from k), 10, 'x', null, hoje_br() + 1)$q$, 'movimento com data futura');
select pg_temp.deve_falhar($q$select est_movimentar('requisicao', (select dep from k), (select ins from k), 60, 'x', null, hoje_br() - 3)$q$, 'saída retroativa que deixaria o saldo de hoje negativo');

-- 2 e 3. mês reaberto volta a ser projetado no rascunho; regra do custo da compra não muda com rascunho em mês fechado
select pg_temp.como('e'); insert into t select 'p1', projecao_nova((select id from o), 2026);
select pg_temp.raiz();
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) select '7c7c7c7c-0000-0000-0000-0000000000a1', (select id from o), (select id from fornecedores limit 1), 'PM-1', '2026-11-15', 'rascunho', 'Rascunho de teste';
select pg_temp.como('e');
insert into justificativas (obra_id, competencia, servico, cc, texto) values ((select id from o), '2026-11-01', 'SER.PAV', 'CC0045', 'Compra para estoque de segurança');
select pg_temp.como('d');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');
select pg_temp.confere((select realizado from projecao_meses where projecao_id = (select id from t where k = 'p1') and mes = 11), 'novembro fechado entra como realizado no rascunho');
select pg_temp.deve_falhar($q$insert into regras (chave, obra_id, valor) values ('custo_compra_desde_lancamento', (select id from o), 'true')$q$, 'ligar a regra na obra com rascunho em mês fechado');
select pg_temp.deve_falhar($q$insert into regras (chave, obra_id, valor) values ('custo_compra_desde_lancamento', null, 'true')$q$, 'ligar a regra para a empresa com rascunho em mês fechado');
insert into regras (chave, obra_id, valor) values ('topografia_modo', (select id from o), '"aviso"');
select pg_temp.confere(true, 'outras regras continuam mudando normalmente');
select reabrir_mes((select id from o), '2026-11-01', 'Teste de reabertura');
select pg_temp.confere((select not realizado and custo > 0 from projecao_meses where projecao_id = (select id from t where k = 'p1') and mes = 11), 'mês reaberto volta a ser projetado no rascunho, com os valores do fechamento como ponto de partida');
insert into regras (chave, obra_id, valor) values ('custo_compra_desde_lancamento', (select id from o), 'true');
select pg_temp.confere(true, 'com o mês reaberto, a regra pode mudar');
delete from regras where chave = 'custo_compra_desde_lancamento';
select fechar_mes((select id from o), '2026-11-01');
select pg_temp.confere((select realizado from projecao_meses where projecao_id = (select id from t where k = 'p1') and mes = 11), 'ao fechar de novo, o rascunho recebe o realizado');

-- 4. checklist de saída finalizado sem movimentação aparece como pendência até o equipamento sair da obra
select pg_temp.raiz();
update equip_alocacoes set de = hoje_br() - 10 where equipamento_id = (select id from equipamentos where codigo = 'EQ-DEMO') and ate is null;
set session_replication_role = replica;
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque) select obra_id, id, 'entrada', now() - interval '5 days', 100, 'finalizado', '1/4' from equipamentos where codigo = 'EQ-DEMO';
set session_replication_role = origin;
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 0 from equip_saidas_pendentes((select id from o))), 'sem checklist de saída, nada pendente');
select pg_temp.raiz(); set session_replication_role = replica;
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status, tanque) select obra_id, id, 'saida', now() - interval '1 day', 180, 'finalizado', '1/4' from equipamentos where codigo = 'EQ-DEMO';
set session_replication_role = origin;
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 1 and min(codigo) = 'EQ-DEMO' and min(medidor) = 180 from equip_saidas_pendentes((select id from o))), 'checklist de saída finalizado e equipamento ainda na obra: aparece na lista');
select equip_mover((select id from equipamentos where codigo = 'EQ-DEMO'), null, null, 180, hoje_br() - 1, 'Saída pelo checklist');
select pg_temp.confere((select count(*) = 0 from equip_saidas_pendentes((select id from o))), 'depois de movimentado, sai da lista');

rollback;
\echo TODOS OS TESTES PASSARAM
