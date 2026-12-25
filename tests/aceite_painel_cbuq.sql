-- Teste de aceite: indicadores de CBUQ do painel (planilha-modelo): toneladas aplicadas, dias com asfalto e variação de massa
-- = (aplicada − prevista) ÷ prevista, com a massa prevista pela espessura de projeto.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000a','apontador','Apontador Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('c');
create temp table antes as select coalesce((rel_painel((select id from o), hoje_br() - 1, hoje_br())->'cbuq'->>'t')::numeric, 0) t; grant select on antes to authenticated;
-- dia 1: 350 m² com 44,1 t → 5,25 cm para 5 cm de projeto (42 t previstas); dia 2: 350 m² com 42 t → 5 cm (42 t previstas)
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) select 'dddddddd-0000-0000-0000-0000000000c1', id, 'aplicacao', hoje_br() - 1, 'SER.CBUQ', '{"esp_projeto":5,"tolerancia":0.5,"densidade":2.4}' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000c1', 1, '{"ticket":"P1","peso":44.1,"estaca_ini":0,"estaca_fim":5,"largura":3.5}');
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000c1', 44.1, 't', null, '{"trechos":[{"lado":"LD","estaca_ini":0,"estaca_fim":5,"largura":3.5,"espessura":0.0525,"quantidade":44.1,"ticket":"P1"}]}');
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) select 'dddddddd-0000-0000-0000-0000000000c2', id, 'aplicacao', hoje_br(), 'SER.CBUQ', '{"esp_projeto":5,"tolerancia":0.5,"densidade":2.4}' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000c2', 1, '{"ticket":"P2","peso":42,"estaca_ini":5,"estaca_fim":10,"largura":3.5}');
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000c2', 42, 't', null, '{"trechos":[{"lado":"LD","estaca_ini":5,"estaca_fim":10,"largura":3.5,"espessura":0.05,"quantidade":42,"ticket":"P2"}]}');
select pg_temp.confere((select (j->>'t')::numeric - (select t from antes) = 86.1 and (j->>'dias')::int >= 2 from (select rel_painel((select id from o), hoje_br() - 1, hoje_br())->'cbuq' j) x), 'painel: 86,1 t de CBUQ aplicadas nos dois dias');
select pg_temp.confere((select t = 0 from antes), 'cenário sem CBUQ aplicado antes do teste');
select pg_temp.confere((select (j->>'t_com_projeto')::numeric = 86.1 and (j->>'prevista')::numeric = 84 and round(((j->>'t_com_projeto')::numeric / (j->>'prevista')::numeric - 1) * 100, 1) = 2.5
  from (select rel_painel((select id from o), hoje_br() - 1, hoje_br())->'cbuq' j) x), 'painel: massa prevista de 84 t e variação de massa de +2,5%');
select pg_temp.confere((select (j->>'dias')::int = 1 and (j->>'t')::numeric - 42 >= 0 from (select rel_painel((select id from o), hoje_br(), hoje_br())->'cbuq' j) x), 'painel: o período de um dia conta um dia com asfalto');
-- taxa de ligante: imprimação de 350 m² com 500 de ligante para 1,2 por m² de projeto (420 previstos): 19% acima
reset role;
insert into insumos (id, codigo, descricao, unidade) values ('aaaaaaaa-0000-0000-0000-0000000000c9', 'LIG-T1', 'Ligante de teste', 'L');
select pg_temp.como('c');
insert into fichas (id, obra_id, tipo, data, servico, cabecalho) select 'dddddddd-0000-0000-0000-0000000000c3', id, 'imprimacao', hoje_br(), 'SER.PAV', '{"material":"CM-30","taxa_projeto":1.2}' from o;
insert into ficha_linhas (ficha_id, ordem, dados) values ('dddddddd-0000-0000-0000-0000000000c3', 1, '{"estaca_ini":0,"estaca_fim":5,"largura":3.5,"litros":500}');
select ficha_conferir_ext('dddddddd-0000-0000-0000-0000000000c3', 350, 'm²', null, '{"trechos":[{"lado":"LD","estaca_ini":0,"estaca_fim":5,"largura":3.5,"quantidade":350}],"materiais":[{"insumo_id":"aaaaaaaa-0000-0000-0000-0000000000c9","quantidade":500}]}');
select pg_temp.confere((select (rel_painel((select id from o), hoje_br() - 1, hoje_br())->'pendencias'->>'taxas_fora')::int = 1), 'painel: um trecho com a taxa de ligante fora da tolerância padrão de 10%');
select pg_temp.como('d');
insert into regras (chave, valor) values ('ligante_tolerancia_pct', '25'::jsonb);
select pg_temp.como('c');
select pg_temp.confere((select (rel_painel((select id from o), hoje_br() - 1, hoje_br())->'pendencias'->>'taxas_fora')::int = 0), 'com a tolerância configurada em 25%, o trecho deixa de ser pendência');
select pg_temp.como('a');
select pg_temp.confere(rel_painel((select id from o), hoje_br() - 1, hoje_br()) is null, 'apontador não recebe o painel');
reset role;
\echo ACEITE PAINEL CBUQ: TODOS OS TESTES PASSARAM
