-- Teste de aceite: complementos do planejamento e executado e não medido (DEMO-001: contrato 100 un a R$ 1.000, 80 executadas, 60 medidas).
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
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- executado e não medido
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 1 and bool_and(quantidade = 20 and valor = 20000 and mes_previsto = '2026-12-01') from exec_nao_medido((select id from o))), 'executado e não medido: 20 un × R$ 1.000 = R$ 20.000, com medição prevista para dezembro');
select pg_temp.como('3');
select pg_temp.confere((select valor = 20000 and documento = 'executado e não medido' and situacao = 'projetado' from fin_titulos() where origem = 'projetado' and origem_id like '%:nm'),
  'o executado e não medido entra no fluxo de caixa como recebimento previsto');
reset role; select set_config('request.jwt.claim.sub','',false);
update producao set mes_previsto_medicao = (date_trunc('month', current_date) + interval '2 months')::date where item_id is not null;
select pg_temp.como('3');
select pg_temp.confere((select origem_id like '%:' || (date_trunc('month', current_date) + interval '2 months')::date || ':nm' from fin_titulos() where origem = 'projetado' and origem_id like '%:nm'), 'com o mês previsto de medição informado, a previsão vai para esse mês');

-- rascunho a partir do plano aprovado
select pg_temp.como('e');
create temp table r as select plan_duplicar((select id from planejamentos where status = 'aprovado'), 'Revisão') id; grant select on r to authenticated;
select pg_temp.confere(plan_faturamento((select id from r)) = 40000, 'faturamento do plano = saldo a medir (40 un) × preço, com os arredondamentos da medição');
select pg_temp.confere(plan_faturamento((select id from r), 'plano') = 100000, 'pela quantidade planejada: 100 un × R$ 1.000,00 do único item do serviço');
select pg_temp.confere(plan_faturamento((select id from r), 'saldo') = 40000, 'de volta ao saldo a medir');
update plan_recursos set setor = 'ADM', he_dia = 2, consumo_lh = 18, garantia_h = 200, locacao = 'hora' where plan_servico_id in (select id from plan_servicos where plan_id = (select id from r));
create temp table r2 as select plan_duplicar((select id from r), 'Cópia com setor') id;
select pg_temp.confere((select count(*) > 0 and bool_and(pr.setor = 'ADM' and pr.he_dia = 2 and pr.consumo_lh = 18 and pr.garantia_h = 200 and pr.locacao = 'hora') from plan_recursos pr join plan_servicos ps on ps.id = pr.plan_servico_id where ps.plan_id = (select id from r2)), 'duplicar leva setor, horas extras, consumo, garantia e forma de locação dos recursos');
select excluir_com_motivo('planejamentos', (select id from r2), 'Rascunho de teste');
update plan_servicos set mes_inicio = 11, quantidade = 200 where plan_id = (select id from r) and servico = 'SER.PAV';
select pg_temp.confere(plan_distribuir((select id from r)) = 1, 'distribuição automática de um serviço com mês de início');
select pg_temp.confere((select string_agg(mes || ':' || pct_custo || ':' || qtd_fisica || ':' || dias_trab, ' ' order by mes) = '11:60.00:120.00:24.00 12:40.00:80.00:16.00'
  from plan_dist d join plan_servicos s on s.id = d.plan_servico_id where s.plan_id = (select id from r) and s.servico = 'SER.PAV'),
  '200 un a 5/dia = 40 dias trabalhados e 50 corridos: 30 dias em novembro (60%, 120 un) e 20 em dezembro (40%, 80 un)');
select pg_temp.deve_falhar('select plan_distribuir((select id from planejamentos where status = ''aprovado''))', 'redistribuir plano aprovado');
select pg_temp.como('c'); select pg_temp.deve_falhar('select plan_do_saldo((select id from o), 2027)', 'controller criar plano');
-- plano do ano seguinte pelo saldo
select pg_temp.como('e');
create temp table n as select plan_do_saldo((select id from o), 2027) id; grant select on n to authenticated;
select pg_temp.confere((select ano = 2027 and status = 'rascunho' and versao = 1 from planejamentos where id = (select id from n))
  and (select quantidade = 40 from plan_servicos where plan_id = (select id from n) and servico = 'SER.PAV'), 'plano de 2027 nasce como rascunho, com SER.PAV = saldo a medir de 40 un');
select pg_temp.confere((select count(*) from plan_recursos pr join plan_servicos ps on ps.id = pr.plan_servico_id where ps.plan_id = (select id from n))
  = (select count(*) from plan_recursos pr join plan_servicos ps on ps.id = pr.plan_servico_id join planejamentos p on p.id = ps.plan_id where p.status = 'aprovado'), 'os recursos e preços do plano aprovado são copiados');
select pg_temp.confere((select sum(faturamento) = 40000 from plan_servicos where plan_id = (select id from n)), 'o plano pelo saldo já nasce com o faturamento do saldo, sem precisar puxar');
select pg_temp.confere(plan_faturamento((select id from n)) = 40000, 'e o faturamento do novo plano é o do saldo');
-- garantia de horas na linha de equipamento e preço reajustado por item
insert into plan_recursos (id, plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, garantia_h) select '9a9a9a9a-0000-0000-0000-000000000001', ps.id, 'CC0033', 'equipamento', 'Rolo com garantia de 200 h', 'dia', 1, 2, 100, 200 from plan_servicos ps where ps.plan_id = (select id from n) and ps.producao_dia > 0 limit 1;
select pg_temp.confere((select v.custo_30d = 20000 from v_plan_recursos v where v.id = '9a9a9a9a-0000-0000-0000-000000000001'), 'equipamento com 2 h por dia e garantia de 200 h: o mês custa as 200 h da garantia');
update plan_recursos set garantia_h = null where id = '9a9a9a9a-0000-0000-0000-000000000001';
select pg_temp.confere((select v.custo_30d = round(2 * 100 * 30 / p.fator_dias, 2) from v_plan_recursos v join planejamentos p on p.id = v.plan_id where v.id = '9a9a9a9a-0000-0000-0000-000000000001'), 'sem garantia, valem as horas previstas');
select pg_temp.confere((select count(*) > 0 and bool_and(preco >= 0) from plan_precos_itens((select id from n))), 'preço reajustado e com deságio por item do contrato');
select pg_temp.confere((select count(*) >= 0 from rd_precos((select id from o), '2026-12-01')) and (select count(*) = 0 from projecao_precos_hist(gen_random_uuid())), 'análise de preço e histórico da projeção respondem');
-- negociações de preço: pelo padrão, o diretor aprova antes de valer; com a regra desligada o engenheiro aplica sozinho
select pg_temp.como('d'); insert into regras (chave, valor) values ('negociacao_exige_aprovacao', 'false');
select pg_temp.como('e');
insert into negociacoes_preco (id, obra_id, descricao, preco_negociado, aplica) values ('ae000000-0000-0000-0000-000000000001', (select id from o), 'Locação do rolo', 77, 'planejamento'), ('ae000000-0000-0000-0000-000000000002', (select id from o), 'Brita', 60, 'historico'), ('ae000000-0000-0000-0000-000000000003', (select id from o), 'Locação do rolo, 2ª rodada', 70, 'planejamento');
select pg_temp.deve_falhar('select negociacao_aplicar(''ae000000-0000-0000-0000-000000000002'', ''9a9a9a9a-0000-0000-0000-000000000001'')', 'aplicar negociação que é só histórico');
select pg_temp.deve_falhar('update negociacoes_preco set aplicada_em = now() where id = ''ae000000-0000-0000-0000-000000000001''', 'marcar como aplicada direto na tabela');
select pg_temp.confere(negociacao_aplicar('ae000000-0000-0000-0000-000000000001', '9a9a9a9a-0000-0000-0000-000000000001') like 'planejamento%', 'negociação aplicada ao recurso do plano em rascunho');
select pg_temp.confere((select preco = 77 from plan_recursos where id = '9a9a9a9a-0000-0000-0000-000000000001') and (select aplicada_em is not null and preco_anterior = 100 and aplicada_onde like '%de 100 para 77%' from negociacoes_preco where id = 'ae000000-0000-0000-0000-000000000001'), 'o preço do recurso muda e a negociação guarda onde foi aplicada e o preço anterior');
select pg_temp.deve_falhar('select negociacao_aplicar(''ae000000-0000-0000-0000-000000000001'', ''9a9a9a9a-0000-0000-0000-000000000001'')', 'aplicar a mesma negociação duas vezes');
select pg_temp.deve_falhar('select negociacao_aplicar(''ae000000-0000-0000-0000-000000000003'', (select r.id from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id join planejamentos p on p.id = s.plan_id where p.status = ''aprovado'' limit 1))', 'aplicar negociação a plano aprovado (congelado)');
select pg_temp.como('d'); delete from regras where chave = 'negociacao_exige_aprovacao';   -- volta ao padrão: exige a aprovação do diretor
select pg_temp.como('e');
select pg_temp.deve_falhar('select negociacao_aplicar(''ae000000-0000-0000-0000-000000000003'', ''9a9a9a9a-0000-0000-0000-000000000001'')', 'aplicar sem a aprovação do diretor quando a regra exige');
select pg_temp.deve_falhar('select negociacao_aprovar(''ae000000-0000-0000-0000-000000000003'')', 'engenheiro aprovar a própria negociação');
select pg_temp.como('d'); select negociacao_aprovar('ae000000-0000-0000-0000-000000000003');
select pg_temp.como('e'); select negociacao_aplicar('ae000000-0000-0000-0000-000000000003', '9a9a9a9a-0000-0000-0000-000000000001');
select pg_temp.confere((select preco = 70 from plan_recursos where id = '9a9a9a9a-0000-0000-0000-000000000001'), 'com a aprovação do diretor, a segunda negociação é aplicada');
\echo ACEITE PLANEJAMENTO (COMPLEMENTOS): TODOS OS TESTES PASSARAM
