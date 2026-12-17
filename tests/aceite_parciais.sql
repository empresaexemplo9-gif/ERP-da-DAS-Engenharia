-- Teste de aceite: transferido no ponto da obra de origem, exclusão com motivo, configuração do ponto com vigência e acerto de diesel (cenário de pessoal, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_pessoal2.sql
\o
-- 1. colaborador transferido em 16/12 continua na lista do ponto da obra de origem
select pg_temp.como('2');
select pg_temp.confere((select count(*) = 1 and bool_and(saiu_em = '2026-12-16') from ponto_transferidos((select id from o), '2026-11-26', '2026-12-25') where chapa = 'EX-01'), 'a obra de origem lista o transferido, com a data em que saiu');
select pg_temp.confere((select count(*) = 0 from ponto_transferidos((select id from o), '2026-12-16', '2027-01-15')), 'período que começa depois da transferência não lista mais');
select pg_temp.confere((select count(*) > 0 from ponto_dias d where d.obra_id = (select id from o) and d.colaborador_id = (select id from ids where chapa = 'EX-01') and d.data < '2026-12-16'), 'o ponto anterior à transferência continua visível na obra de origem');
update ponto_dias d set lanche = not lanche where d.obra_id = (select id from o) and d.colaborador_id = (select id from ids where chapa = 'EX-01') and d.data = '2026-12-15';
select pg_temp.deve_falhar('insert into ponto_dias (obra_id, colaborador_id, data, tipo) values ((select id from o), (select id from ids where chapa = ''EX-01''), ''2026-12-17'', ''F'')', 'lançar na obra de origem um dia depois da transferência');
select pg_temp.como('d');
select pg_temp.deve_falhar('insert into ponto_dias (obra_id, colaborador_id, data, tipo) values (''0b0a0000-0000-0000-0000-000000000002'', (select id from ids where chapa = ''EX-01''), ''2026-12-14'', ''F'')', 'lançar na obra de destino um dia anterior à transferência');
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 0 from ponto_transferidos((select id from o), '2026-11-26', '2026-12-25')), 'financeiro não lista transferidos');

-- 2. exclusão com motivo nos demais documentos
select pg_temp.como('d');
insert into equipes (id, obra_id, nome) values ('2b2b2b2b-0000-0000-0000-000000000001', (select id from o), 'Equipe de exemplo para excluir');
do $$ begin
  begin delete from equipes where id = '2b2b2b2b-0000-0000-0000-000000000001'; exception when others then
    if sqlerrm like 'Informe o motivo%' then raise notice 'OK  exclusão direta sem motivo é recusada'; return; end if; raise; end;
  raise exception 'FALHA: exclusão sem motivo deveria ser recusada';
end $$;
select pg_temp.deve_falhar('select excluir_com_motivo(''plan_recursos'', gen_random_uuid(), ''x'')', 'tabela fora da regra não passa pela função');
select excluir_com_motivo('equipes', '2b2b2b2b-0000-0000-0000-000000000001', 'Cadastrada por engano');
reset role;
select pg_temp.confere((select count(*) = 0 from equipes where id = '2b2b2b2b-0000-0000-0000-000000000001') and (select count(*) = 1 from auditoria where tabela = 'equipes' and motivo = 'Exclusão: Cadastrada por engano'), 'com motivo, o registro sai e fica na auditoria com o motivo');
select pg_temp.confere((select count(*) >= 30 from pg_trigger where tgname = 'trg_excl_motivo'), 'trinta ou mais tabelas exigem motivo');

-- 3. configuração do ponto com vigência
create temp table cf as select he_pct_normal he, limite_he lim, carga_util cu from ponto_config where obra_id = (select id from o); grant select on cf to authenticated;
select pg_temp.como('d');
update ponto_config set he_pct_normal = 70, vigente_desde = '2027-01-01' where obra_id = (select id from o);
select pg_temp.confere((ponto_cfg((select id from o), '2026-12-31')).he_pct_normal = (select he from cf) and (ponto_cfg((select id from o), '2027-01-01')).he_pct_normal = 70, 'a mudança vale a partir da data; a véspera segue a configuração antiga');
update ponto_config set limite_he = (select lim + 1 from cf) where obra_id = (select id from o);
select pg_temp.confere((select count(*) = 1 from ponto_config_vig where obra_id = (select id from o)) and (ponto_cfg((select id from o), '2026-12-31')).limite_he = (select lim from cf) and (ponto_cfg((select id from o), '2027-02-01')).limite_he = (select lim + 1 from cf), 'outra mudança com a mesma data entra na mesma versão');
select pg_temp.deve_falhar('update ponto_config set he_pct_normal = 80, vigente_desde = ''2026-06-01'' where obra_id = (select id from o)', 'mudança com data anterior à última alteração');
select pg_temp.como('2'); select pg_temp.deve_falhar('insert into ponto_config_vig (obra_id, ate, cfg) values ((select id from o), ''2020-01-01'', ''{}'')', 'gravar versão da configuração direto na tabela');
-- sem data: vale para os períodos ainda abertos (o período de 02/2027 já foi enviado)
reset role; set session_replication_role = replica;
insert into ponto_periodos (obra_id, competencia, status) values ((select id from o), '2027-02-01', 'enviado') on conflict (obra_id, competencia) do update set status = 'enviado';
set session_replication_role = origin;
create temp table pf as select fim from ponto_periodo((select id from o), '2027-02-01'); grant select on pf to authenticated;
select pg_temp.como('d');
update ponto_config set carga_util = 7.5, vigente_desde = null where obra_id = (select id from o);
select pg_temp.confere((ponto_cfg((select id from o), (select fim from pf))).carga_util = (select cu from cf) and (ponto_cfg((select id from o), (select fim + 1 from pf))).carga_util = 7.5, 'sem data, o período já enviado segue a configuração antiga e o seguinte usa a nova');

-- 4. acerto de diesel: capacidade do tanque e preço médio do litro
select pg_temp.deve_falhar('update equipamentos set tanque_l = 0 where id = (select id from equipamentos limit 1)', 'capacidade de tanque zerada');
update equipamentos set tanque_l = 300 where id = (select id from equipamentos order by codigo limit 1);
select pg_temp.confere(coalesce(diesel_preco((select id from o), '2026-12-31'), 1) > 0, 'preço médio do diesel sai das compras dos últimos 90 dias (vazio se não houve compra)');
select pg_temp.como('3'); select pg_temp.confere(diesel_preco((select id from o), '2026-12-31') is null, 'financeiro não consulta o preço do diesel da obra');
reset role;
select pg_temp.confere((select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('diesel_preco','ponto_transferidos','ponto_cfg','fn_ponto_config_vig','excluir_com_motivo') and has_function_privilege('anon', p.oid, 'execute')), 'nenhuma função nova fica aberta a quem não entrou');
\echo ACEITE PARCIAIS: TODOS OS TESTES PASSARAM
