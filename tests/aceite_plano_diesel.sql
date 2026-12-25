-- Teste de aceite: diesel e lubrificante calculados pela linha do equipamento no planejamento (especificação 4.1, passo 3, e 4.2).
-- litros por dia = consumo (L/h) × horas por dia × nº de equipamentos; lubrificante = % do diesel; as linhas acompanham o
-- equipamento, o preço do diesel e o % de lubrificante do plano; plano duplicado não fica com linhas em dobro.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000a','apontador','Apontador Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

select pg_temp.como('e');
insert into planejamentos (id, obra_id, ano, versao, nome, fator_dias, lubrificante_pct) select 'aaaaaaaa-0000-0000-0000-000000000001', id, 2031, 1, 'Plano do teste', 1.25, 5 from o;
insert into plan_servicos (id, plan_id, servico, unidade, quantidade, producao_dia) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'SER.CBUQ', 't', 2400, 120),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'C.INDIRETO', 'mês', 1, 0);
insert into plan_recursos (id, plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, consumo_lh) values
  ('cccccccc-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'CC0033', 'equipamento', 'Vibroacabadora', 'dia', 2, 8, 180, 15),
  ('cccccccc-0000-0000-0000-000000000002', 'bbbbbbbb-0000-0000-0000-000000000001', 'CC0033', 'equipamento', 'Rolo de pneus', 'dia', 1, 8, 120, null),
  ('cccccccc-0000-0000-0000-000000000003', 'bbbbbbbb-0000-0000-0000-000000000002', 'CC0026', 'equipamento', 'Caminhonete de apoio', 'dia', 1, 4, 30, 6);

-- 1) sem preço do diesel no plano nada é calculado
select pg_temp.confere(plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001') = 0, 'sem preço do diesel no plano, nada é calculado');
select pg_temp.confere((select count(*) = 3 from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id where s.plan_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'só as três linhas de equipamento');

-- 2) com o preço, cada equipamento com consumo ganha diesel e lubrificante
update planejamentos set parametros = parametros || '{"preco_diesel": 6, "teor_cap_b_pct": 5.2, "teor_cap_c_pct": 5.6}' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.confere(plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001') = 4, 'quatro linhas criadas (diesel e lubrificante de dois equipamentos)');
select pg_temp.confere((select quantidade = 2 and coef = 120 and preco = 6 and cc = 'CC0035' and tipo = 'material' and base = 'dia' and descricao = 'Diesel · Vibroacabadora'
  from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000001' and auto = 'diesel'), 'diesel: 15 L/h × 8 h = 120 L por dia por equipamento, a R$ 6, em CC0035');
select pg_temp.confere((select quantidade = 2 and coef = 120 and preco = 0.3 and cc = 'CC0037' and descricao = 'Lubrificante (5% do diesel) · Vibroacabadora'
  from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000001' and auto = 'lubrificante'), 'lubrificante: 5% do preço do diesel, em CC0037');
select pg_temp.confere((select count(*) = 0 from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000002'), 'equipamento sem consumo informado não gera diesel');
select pg_temp.confere((select count(*) = 2 and min(cc) = 'CC0005' and max(cc) = 'CC0005' from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000003'), 'no indireto, diesel e lubrificante vão para CC0005');
-- custo: 2.400 t ÷ 120 t/dia = 20 dias × 2 × 120 L × R$ 6 = 28.800 de diesel e 1.440 de lubrificante
select pg_temp.confere((select custo_total = 28800 from v_plan_recursos where descricao = 'Diesel · Vibroacabadora' and plan_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'custo do diesel no plano: 20 dias × 240 L × R$ 6 = R$ 28.800');
select pg_temp.confere((select custo_total = 1440 from v_plan_recursos where descricao like 'Lubrificante%Vibroacabadora' and plan_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'custo do lubrificante: 5% do diesel = R$ 1.440');
select pg_temp.confere(plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001') = 0, 'rodar de novo sem mudança não altera nada');

-- 3) as linhas acompanham o equipamento, o preço e o % de lubrificante
update plan_recursos set coef = 10, quantidade = 3, descricao = 'Vibroacabadora VA-01' where id = 'cccccccc-0000-0000-0000-000000000001';
select plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.confere((select bool_and(quantidade = 3 and coef = 150 and descricao like '% · Vibroacabadora VA-01') and count(*) = 2 from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000001'), 'mudando horas, quantidade e nome do equipamento, as duas linhas acompanham');
update planejamentos set parametros = parametros || '{"preco_diesel": 6.5}', lubrificante_pct = 4 where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.confere((select preco = 6.5 from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000001' and auto = 'diesel')
  and (select preco = 0.26 and descricao like 'Lubrificante (4%% do diesel)%' from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000001' and auto = 'lubrificante'), 'novo preço do diesel e novo % de lubrificante recalculam as linhas');

-- 4) plano duplicado: as linhas copiadas são reconhecidas pelo nome, sem dobrar
select plan_duplicar('aaaaaaaa-0000-0000-0000-000000000001', 'Cópia') as novo \gset
select pg_temp.confere((select count(*) = 7 from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id where s.plan_id = :'novo'), 'a cópia tem as mesmas sete linhas');
select plan_diesel_sincronizar(:'novo');
select pg_temp.confere((select count(*) = 7 and count(*) filter (where r.origem_id is not null) = 4 from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id where s.plan_id = :'novo'), 'na cópia as quatro linhas voltam a ficar ligadas ao equipamento, sem linha em dobro');

-- 5) tirar o consumo ou excluir o equipamento apaga as linhas calculadas
update plan_recursos set consumo_lh = null where id = 'cccccccc-0000-0000-0000-000000000003';
select plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.confere((select count(*) = 0 from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000003'), 'sem consumo, o diesel e o lubrificante do equipamento deixam de existir');
delete from plan_recursos where id = 'cccccccc-0000-0000-0000-000000000001';
select pg_temp.confere((select count(*) = 0 from plan_recursos where plan_servico_id = 'bbbbbbbb-0000-0000-0000-000000000001' and tipo = 'material'), 'excluir o equipamento leva junto as linhas calculadas');

-- 6) quem não edita o plano não calcula; plano enviado ou aprovado não muda
select pg_temp.como('c');
update plan_recursos set consumo_lh = 9 where id = 'cccccccc-0000-0000-0000-000000000002';
select pg_temp.deve_falhar($$select plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001')$$, 'controller não calcula diesel no plano');
select pg_temp.como('e');
update plan_recursos set consumo_lh = 9 where id = 'cccccccc-0000-0000-0000-000000000002';
insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat) values ('bbbbbbbb-0000-0000-0000-000000000001', 3, 100, 100), ('bbbbbbbb-0000-0000-0000-000000000002', 3, 100, 100);
select plan_transicao('aaaaaaaa-0000-0000-0000-000000000001', 'enviar');
select pg_temp.confere(plan_diesel_sincronizar('aaaaaaaa-0000-0000-0000-000000000001') = 0, 'plano enviado para aprovação não é recalculado');
select pg_temp.confere((select count(*) = 0 from plan_recursos where origem_id = 'cccccccc-0000-0000-0000-000000000002'), 'nenhuma linha nova no plano enviado');

-- 7) parâmetro novo entregue ao apontador: teor de CAP por faixa; o preço do diesel não vai
select pg_temp.como('d');
select plan_transicao('aaaaaaaa-0000-0000-0000-000000000001', 'aprovar');
select pg_temp.como('a');
select pg_temp.confere((select (j->>'teor_cap_b_pct')::numeric = 5.2 and (j->>'teor_cap_c_pct')::numeric = 5.6 and not j ? 'preco_diesel' from (select campo_parametros(id, date '2031-06-01') j from o) x), 'o apontador recebe o teor de CAP das faixas B e C; o preço do diesel não chega ao campo');
\echo ACEITE PLANO DIESEL: TODOS OS TESTES PASSARAM
