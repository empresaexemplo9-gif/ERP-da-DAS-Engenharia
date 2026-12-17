\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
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
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- 1. equipe do dia fica gravada no ponto
create temp table antes as select equipe, sum(qtd) q from alim_mapa((select id from o), '2026-11-01', '2026-12-31') group by 1; grant select on antes to authenticated;
select pg_temp.confere((select count(*) > 0 and bool_and(equipe = 'Equipe demonstrativa') from antes), 'cenário: refeições na equipe demonstrativa');
insert into equipes (id, obra_id, nome, tipo) select 'eeeeeeee-0000-0000-0000-000000000002', id, 'Equipe nova', 'direta' from o;
update colaboradores set equipe_id = 'eeeeeeee-0000-0000-0000-000000000002';
select pg_temp.confere((select count(*) = 0 from ponto_dias where equipe_id = 'eeeeeeee-0000-0000-0000-000000000002'), 'trocar a equipe do colaborador não altera o ponto já lançado');
select pg_temp.confere((select count(*) = 0 from alim_mapa((select id from o), '2026-11-01', '2026-12-31') m full join antes a on a.equipe = m.equipe where a.equipe is null or m.equipe is null), 'mapa de alimentação de datas passadas continua na equipe da época');
select pg_temp.confere((select count(*) = 0 from he_acima_painel((select id from o), '2026-11-01', '2026-12-31') where equipe = 'Equipe nova'), 'painel de horas extras continua na equipe da época');

-- 1b. produtividade da equipe no dia e motivo de não produzir
reset role; create temp table pdx as select equipe_id, data from ponto_dias where tipo = 'T' and equipe_id is not null order by data limit 1; grant select on pdx to authenticated;
select pg_temp.como('c');
insert into equipe_dia (obra_id, equipe_id, data, prod_ini, prod_fim, motivo_sem_producao) select (select id from o), equipe_id, data, '07:30', '16:00', 'Usina parada' from pdx;
select pg_temp.confere((select count(*) = 1 and bool_and(horas_produtivas = 8.5 and motivo_sem_producao = 'Usina parada') from prod_he((select id from o), '2026-11-01', '2026-12-31') where horas_produtivas is not null), 'relatório produção × horas extras traz as horas produtivas da equipe e o motivo de não produzir');
select pg_temp.deve_falhar('insert into equipe_dia (obra_id, equipe_id, data) values ((select id from o), ''eeeeeeee-0000-0000-0000-000000000002'', ''2026-11-10''), ((select id from o), gen_random_uuid(), ''2026-11-10'')', 'equipe inexistente');
-- 2. valor da NF emitida
select pg_temp.como('c');
select pg_temp.deve_falhar('select medicao_nf_valor((select id from medicoes), 59000)', 'controller informar o valor da NF');
select pg_temp.como('e');
select medicao_nf_valor((select id from medicoes), 59500.50);
select pg_temp.confere((select valor = 59500.50 and valor_pi = 60000 from v_faturamento), 'depois da emissão o faturamento segue o valor da NF');
select medicao_nf_valor((select id from medicoes), null);
select pg_temp.confere((select valor = 60000 from v_faturamento), 'sem valor de NF volta ao calculado');
select pg_temp.deve_falhar('select medicao_nf_valor((select id from medicoes), -1)', 'valor de NF negativo');
select pg_temp.deve_falhar('update medicoes set nf_valor = 1', 'alterar o valor da NF direto na tabela');
-- 3. exclusão com motivo
select pg_temp.como('c');
insert into producao (id, obra_id, data, servico, quantidade, unidade) select 'aaaaaaaa-0000-0000-0000-00000000000a', id, '2026-12-08', 'SER.PAV', 5, 'm³' from o;
select pg_temp.deve_falhar('delete from producao where id = ''aaaaaaaa-0000-0000-0000-00000000000a''', 'excluir produção sem motivo');
select pg_temp.deve_falhar('select excluir_com_motivo(''producao'', ''aaaaaaaa-0000-0000-0000-00000000000a'', '' '')', 'motivo em branco');
select pg_temp.deve_falhar('select excluir_com_motivo(''compras'', ''aaaaaaaa-0000-0000-0000-00000000000a'', ''x'')', 'tabela fora da lista');
select excluir_com_motivo('producao', 'aaaaaaaa-0000-0000-0000-00000000000a', 'Lançado na data errada');
reset role;
select pg_temp.confere((select count(*) = 0 from producao where id = 'aaaaaaaa-0000-0000-0000-00000000000a') and (select motivo = 'Exclusão: Lançado na data errada' and antes->>'quantidade' = '5' from auditoria where tabela = 'producao' and acao = 'DELETE' and registro_id = 'aaaaaaaa-0000-0000-0000-00000000000a'), 'exclusão guarda o registro inteiro e o motivo na auditoria');
select 'ACEITE EQUIPE DO DIA E VALOR DA NF: TODOS OS TESTES PASSARAM' as resultado;
