-- Teste de aceite: painel de controle do superadministrador. Só ele liga e desliga as ferramentas (telas, abas e recursos
-- gerais); as demais contas recebem apenas a lista do que está desligado e não leem o estado, o histórico nem as observações.
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
create or replace function pg_temp.como(u uuid) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub', u::text, false), set_config('request.jwt.claims', '', false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
grant usage on schema public, auth to authenticated, anon;
\set s '00000000-0000-0000-0000-0000000059a1'
\set d '00000000-0000-0000-0000-0000000059a2'
\set e '00000000-0000-0000-0000-0000000059a3'
\set a '00000000-0000-0000-0000-0000000059a4'

insert into auth.users (id, email, raw_user_meta_data) values (:'s', 'super@controle.teste', '{"nome":"Super Controle"}'), (:'d', 'diretor@controle.teste', '{"nome":"Diretor da Empresa"}'),
  (:'e', 'engenheiro@controle.teste', '{"nome":"Engenheiro"}'), (:'a', 'apontador@controle.teste', '{"nome":"Apontador"}');
update perfis set perfil = 'diretor', super = true where user_id = :'s';
update perfis set perfil = 'diretor' where user_id = :'d';
update perfis set perfil = 'engenheiro' where user_id = :'e';
update perfis set perfil = 'apontador' where user_id = :'a';

-- tudo nasce ligado
select pg_temp.confere((select count(*) = 0 from controle_ferramentas) and (select count(*) = 0 from controle_historico), 'a plataforma começa sem nenhuma ferramenta alterada');
select pg_temp.como(:'d');
select pg_temp.confere(controle_desligadas() = '{}', 'no começo nada está desligado');

-- quem tem acesso total na empresa não liga nem desliga
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"tela:folha","ligada":false}]')$$, 'diretor da empresa desligar uma tela');
select pg_temp.deve_falhar($$insert into controle_ferramentas (chave, ligada) values ('tela:folha', false)$$, 'diretor da empresa gravar direto na tabela');
select pg_temp.como(:'e');
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"tela:folha","ligada":false}]')$$, 'outro setor desligar uma tela');
set role anon;
select pg_temp.deve_falhar('select controle_desligadas()', 'visitante sem login consultar o que está desligado');
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"tela:folha","ligada":false}]')$$, 'visitante sem login desligar uma tela');

-- superadministrador: desliga uma tela, uma aba e um recurso de uma vez, com observação
select pg_temp.como(:'s');
select pg_temp.confere(controle_definir('[{"chave":"tela:folha","ligada":false},{"chave":"aba:financeiro.bancos","ligada":false},{"chave":"recurso:excel","ligada":false},{"chave":"tela:ponto","ligada":true}]',
  '  Contrato inicial: módulos essenciais  ') = 3, 'superadministrador desliga três ferramentas de uma vez (a que já estava ligada não conta)');
select pg_temp.confere(controle_desligadas() = array['aba:financeiro.bancos', 'recurso:excel', 'tela:folha'], 'a lista do que está desligado traz as três chaves');
select pg_temp.confere((select count(*) = 3 from controle_ferramentas where not ligada and alterado_por = :'s'), 'o estado guarda quem alterou');
select pg_temp.confere((select count(*) = 1 from controle_historico where quem = :'s' and quem_nome = 'Super Controle' and observacao = 'Contrato inicial: módulos essenciais' and jsonb_array_length(mudancas) = 3),
  'o histórico registra quem aplicou, a observação e só o que mudou de fato');
select pg_temp.confere(controle_definir('[{"chave":"tela:folha","ligada":false}]') = 0 and (select count(*) = 1 from controle_historico), 'repetir o mesmo estado não muda nada nem entra no histórico');
select pg_temp.confere(controle_definir('[{"chave":"tela:folha","ligada":true}]', null) = 1, 'superadministrador liga de novo');
select pg_temp.confere(controle_desligadas() = array['aba:financeiro.bancos', 'recurso:excel'] and (select count(*) = 2 from controle_historico), 'a tela religada sai da lista e a mudança entra no histórico');

-- entradas recusadas
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"tela:controle","ligada":false}]')$$, 'desligar o próprio painel de controle');
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"tela:Folha; drop","ligada":false}]')$$, 'chave fora do formato');
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"tela:folha","ligada":"nao"}]')$$, 'estado que não é ligado ou desligado');
select pg_temp.deve_falhar($$select controle_definir('[]')$$, 'aplicar sem nenhuma ferramenta');
select pg_temp.deve_falhar($$select controle_definir('{"chave":"tela:folha","ligada":false}')$$, 'formato que não é uma lista');
select pg_temp.deve_falhar(format($$select controle_definir('[{"chave":"tela:folha","ligada":false}]', %L)$$, repeat('x', 501)), 'observação longa demais');
select pg_temp.deve_falhar($$insert into controle_ferramentas (chave, ligada) values ('tela:ponto', false)$$, 'superadministrador gravar direto na tabela, fora da função');
select pg_temp.deve_falhar($$update controle_historico set observacao = 'outra'$$, 'alterar o histórico');
select pg_temp.deve_falhar($$delete from controle_historico$$, 'apagar o histórico');
select pg_temp.confere(controle_desligadas() = array['aba:financeiro.bancos', 'recurso:excel'] and (select count(*) = 2 from controle_historico), 'as tentativas recusadas não mudaram nada');

-- as demais contas recebem só a lista do que está desligado
select pg_temp.como(:'d');
select pg_temp.confere(controle_desligadas() = array['aba:financeiro.bancos', 'recurso:excel'], 'diretor da empresa recebe a lista do que está desligado');
select pg_temp.confere((select count(*) = 0 from controle_ferramentas) and (select count(*) = 0 from controle_historico), 'diretor da empresa não lê o estado completo nem o histórico');
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"recurso:excel","ligada":true}]')$$, 'diretor da empresa religar o que o superadministrador desligou');
select pg_temp.como(:'e');
select pg_temp.confere(controle_desligadas() = array['aba:financeiro.bancos', 'recurso:excel'] and (select count(*) = 0 from controle_historico), 'outro setor recebe a lista e não lê o histórico');

-- apontador: a barreira dele deixa passar a consulta do que está desligado, e só ela
select pg_temp.como(:'a');
select set_config('request.path', '/rpc/controle_desligadas', false);
select fn_pre_requisicao();
select pg_temp.confere(controle_desligadas() = array['aba:financeiro.bancos', 'recurso:excel'], 'apontador recebe a lista do que está desligado');
select set_config('request.path', '/rpc/controle_definir', false);
select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador chamar a função de ligar e desligar');
select set_config('request.path', '/controle_historico', false);
select pg_temp.deve_falhar('select fn_pre_requisicao()', 'apontador consultar o histórico do painel');
select set_config('request.path', '', false);

-- com a segunda etapa de login exigida para quem tem acesso total, o painel só aceita a sessão que passou por ela
reset role;
select set_config('request.jwt.claims', '{"aal":"aal2"}', false);   -- a regra só é gravada por sessão que já usa a segunda etapa
insert into regras (chave, valor) values ('mfa_perfis', '["diretor"]');
select pg_temp.como(:'s');
select pg_temp.deve_falhar($$select controle_definir('[{"chave":"recurso:pdf","ligada":false}]')$$, 'superadministrador sem a segunda etapa, quando ela é exigida');
select set_config('request.jwt.claims', '{"aal":"aal2"}', false);
select pg_temp.confere(controle_definir('[{"chave":"recurso:pdf","ligada":false}]') = 1, 'superadministrador com a segunda etapa aplica normalmente');
select pg_temp.confere(controle_definir('[{"chave":"recurso:pdf","ligada":true}]') = 1, 'e desfaz em seguida');
reset role;
delete from regras where chave = 'mfa_perfis';

-- backup: o histórico do painel não vai para a cópia baixada por quem tem acesso total na empresa; o estado vai
select pg_temp.como(:'d');
select pg_temp.confere((select count(*) = 0 from backup_local_tabelas() where tabela = 'controle_historico') and (select count(*) = 1 from backup_local_tabelas() where tabela = 'controle_ferramentas'),
  'o backup no computador leva o estado das ferramentas e deixa o histórico de fora');
select pg_temp.confere((select count(*) > 50 from backup_local_tabelas()), 'o backup no computador continua listando as demais tabelas');
select pg_temp.deve_falhar($$select backup_local_dump('public', 'controle_historico', 0, 10)$$, 'baixar o histórico do painel pelo backup no computador');
select pg_temp.confere(backup_local_dump('public', 'controle_ferramentas', 0, 10) like '%aba:financeiro.bancos%', 'o estado das ferramentas sai no backup no computador');
reset role;
select pg_temp.confere((select count(*) = 2 from backup_tabelas() where tabela in ('controle_ferramentas', 'controle_historico')), 'a cópia externa diária leva as duas tabelas');
select pg_temp.confere((select count(*) = 0 from auditoria where tabela in ('controle_ferramentas', 'controle_historico')), 'as mudanças do painel não aparecem na auditoria da empresa');
reset role;
\o
\echo 'ACEITE PAINEL DE CONTROLE: TODOS OS TESTES PASSARAM'
