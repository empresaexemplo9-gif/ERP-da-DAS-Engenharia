-- Teste de aceite: retenções na fonte por tipo de cliente, arredondamento nas tabelas que faltavam e hora da cubagem (migração 0147).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Financeiro Teste', array(select id from obras));
create temp table ob as select id from obras where codigo = 'DEMO-001'; grant select on ob to authenticated;
create temp table md as select medicao_id id, valor from v_faturamento where obra_id = (select id from ob) and competencia = '2026-11-01' limit 1; grant select on md to authenticated;


-- 1. retenções: regra geral, por tipo de cliente e pelo nome do cliente
update obras set tipo_cliente = 'estadual' where id = (select id from ob);
select pg_temp.como('3');
insert into imp_retencoes (tributo, aliquota, vigencia_ini) values ('iss', 5, '2026-01-01');
select pg_temp.confere((select (imp_retencoes_sugeridas(id)->>'iss')::numeric = round(valor * 0.05, 2) from md), 'só com a regra geral, a retenção sugerida de ISS é de 5%');
insert into imp_retencoes (tributo, aliquota, vigencia_ini, tipo_cliente) values ('iss', 3, '2026-01-01', 'estadual'), ('iss', 1, '2026-01-01', 'privado');
select pg_temp.confere((select (imp_retencoes_sugeridas(id)->>'iss')::numeric = round(valor * 0.03, 2) from md), 'obra de órgão estadual: vale a regra do tipo de cliente (3%), não a geral nem a de empresa privada');
insert into imp_retencoes (tributo, aliquota, vigencia_ini, cliente) select 'iss', 2, '2026-01-01', cliente from obras where id = (select id from ob);
select pg_temp.confere((select (imp_retencoes_sugeridas(id)->>'iss')::numeric = round(valor * 0.02, 2) from md), 'a regra com o nome do cliente tem prioridade sobre a do tipo (2%)');
select pg_temp.confere((select (imp_retencoes_sugeridas(id)->>'inss')::numeric = 0 from md), 'tributo sem regra continua sugerindo zero');
do $$ begin
  begin insert into imp_retencoes (tributo, aliquota, vigencia_ini, tipo_cliente) values ('iss', 3, '2026-01-01', 'marciano'); exception when check_violation then raise notice 'OK  bloqueado: tipo de cliente fora da lista'; return; end;
  raise exception 'FALHA: tipo de cliente inválido foi aceito';
end $$;

-- 2. arredondamento: dinheiro com 2 casas nas tabelas que não arredondavam
select pg_temp.como('d');
select medicao_nf_valor((select id from md), 60000.129);
reset role;
select pg_temp.confere((select nf_valor = 60000.13 from medicoes where id = (select id from md)), 'valor da nota da medição arredondado a 2 casas');
insert into medicao_nf (medicao_id, iss_ret, inss_ret) select id, 10.555, 3.3333 from md on conflict (medicao_id) do update set iss_ret = 10.555, inss_ret = 3.3333;
select pg_temp.confere((select iss_ret = 10.56 and inss_ret = 3.33 from medicao_nf where medicao_id = (select id from md)), 'retenções da nota arredondadas a 2 casas');
select pg_temp.confere((select count(*) = 10 from pg_trigger t join pg_proc p on p.oid = t.tgfoid where p.proname = 'fn_arredonda' and t.tgrelid::regclass::text in
  ('medicoes','medicao_nf','fin_parciais','fin_movimentos','fin_estado','fin_boletos','caixa_reposicoes','requisicoes','terc_medicao_ajustes','terc_medicao_itens')), 'as dez tabelas ganharam o arredondamento');

-- 5. hora da cubagem
reset role;
select pg_temp.confere((select count(*) = 1 from information_schema.columns where table_name = 'cubagens' and column_name = 'hora' and data_type like 'time%'), 'a cubagem do caminhão guarda a hora da medição');
\echo ACEITE RETENÇÕES POR TIPO DE CLIENTE E ARREDONDAMENTO: TODOS OS TESTES PASSARAM
