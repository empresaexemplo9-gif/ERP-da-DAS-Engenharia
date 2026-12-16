-- Teste de aceite: medição de locação de equipamento como documento com aprovação (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.msg(q text) returns text language plpgsql as $$ begin execute q; return 'sem erro'; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fornecedores (id, razao, prazo_dias) values ('66666666-6666-6666-6666-666666666666', 'Locadora de exemplo', 15);
update equipamentos set propriedade = 'alugado', locador_id = '66666666-6666-6666-6666-666666666666' where codigo = 'EQ-DEMO';
create temp table b as select sum(valor) v from lancamentos_custo where origem = 'equipamento' and ref = 'MED-EQ 11/2026'; grant select on b to authenticated;

select pg_temp.como('a');
select pg_temp.confere(equip_fechar_medicao((select id from o), '2026-11-01') >= 1, 'o custo de equipamentos do mês é gerado normalmente quando não há medição de locação enviada');
select pg_temp.confere(equip_medicao_gerar((select id from o), '2026-11-01') = 1, 'gera uma medição de locação para o equipamento alugado do mês');
select pg_temp.confere((select bruto = (select v from b) and status = 'rascunho' and valor_final = bruto - desc_proporcional from equip_medicoes), 'medição nasce em rascunho com o valor apurado nos apontamentos');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'locacao'), 'com medição aberta, a conta a pagar ao locador espera a aprovação');
select pg_temp.como('a');
select pg_temp.deve_falhar('update equip_medicoes set bruto = 1', 'alterar o valor apurado à mão');
select pg_temp.deve_falhar('update equip_medicoes set desc_paradas = 100', 'desconto sem explicação');
update equip_medicoes set desc_paradas = 100, obs = 'Dois dias parado por quebra, por conta do locador';
select pg_temp.deve_falhar('select equip_medicao_transicao((select id from equip_medicoes), ''enviar'')', 'enviar sem a fatura do locador');
update equip_medicoes set documento = 'FAT 123', anexo_path = 'x/fat123.pdf';
select pg_temp.confere(equip_medicao_transicao((select id from equip_medicoes), 'enviar') = 'aguardando_engenheiro', 'enviada ao engenheiro');
select pg_temp.deve_falhar('select equip_fechar_medicao((select id from o), ''2026-11-01'')', 'refazer o custo do mês com medição enviada');
select pg_temp.confere((select pg_temp.msg('select equip_fechar_medicao((select id from o), ''2026-11-01'')') like 'Há medição de locação%'), 'a recusa é a da regra, não um erro do banco');
select pg_temp.deve_falhar('select equip_medicao_transicao((select id from equip_medicoes), ''aprovar'')', 'ADM de equipamentos aprovar');
select pg_temp.como('e'); select equip_medicao_transicao((select id from equip_medicoes), 'aprovar');
select pg_temp.como('d'); select pg_temp.confere(equip_medicao_transicao((select id from equip_medicoes), 'aprovar') = 'aprovada', 'engenheiro e diretor aprovam');
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 1 and bool_and(valor = (select valor_final from equip_medicoes) and favorecido = 'Locadora de exemplo') from fin_titulos() where origem = 'locacao'),
  'aprovada, vira uma conta a pagar pelo valor final (com os descontos)');
reset role;
select pg_temp.confere((select sum(valor) = (select valor_final from equip_medicoes) from lancamentos_custo where origem = 'equipamento' and ref = 'MED-EQ 11/2026'), 'o custo do mês também fica pelo valor final');
\echo ACEITE MEDIÇÃO DE LOCAÇÃO: TODOS OS TESTES PASSARAM
