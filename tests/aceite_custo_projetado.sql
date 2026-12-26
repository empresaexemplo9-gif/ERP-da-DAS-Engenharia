-- Teste de aceite: custo projetado no fluxo de caixa (obra fictícia DEMO-001).
-- O planejamento aprovado tem R$ 70.000 de custo direto em SER.PAV e R$ 10.000 em C.INDIRETO.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table c as select date_trunc('month', current_date)::date m0, (date_trunc('month', current_date) + interval '1 month')::date m1; grant select on c to authenticated;
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 0, current_date);
insert into fornecedores (id, razao) values ('55555555-5555-5555-5555-555555555555', 'Fornecedor de exemplo');
-- o plano aprovado é congelado: o cenário (20% do custo de SER.PAV e 50% do indireto no mês atual) é montado sem as travas
set session_replication_role = replica;
-- o cenário de demonstração traz o plano aprovado de 2026: em outro ano, o plano é levado para o ano corrente (o teste vale em qualquer data)
update planejamentos set ano = extract(year from current_date)::int where obra_id = (select id from o)
  and not exists (select 1 from planejamentos p2 where p2.obra_id = (select id from o) and p2.status = 'aprovado' and p2.ano = extract(year from current_date)::int);
delete from plan_dist where plan_servico_id in (select ps.id from v_plan_servicos ps where ps.status = 'aprovado' and ps.obra_id = (select id from o)) and mes = extract(month from current_date);
insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat)
  select ps.id, extract(month from current_date)::int, case ps.servico when 'SER.PAV' then 20 else 50 end, 0 from v_plan_servicos ps
  where ps.status = 'aprovado' and ps.obra_id = (select id from o) and ps.ano = extract(year from current_date);
set session_replication_role = origin;

select pg_temp.como('3');
select pg_temp.deve_falhar('select * from custo_projetado()', 'chamar a rotina interna de projeção pela API');
select pg_temp.confere((select valor = 19000 and tipo = 'pagar' and situacao = 'projetado' and documento = 'planejamento aprovado' and vencimento = (select m1 + 14 from c)
  from fin_titulos() where origem = 'custo_proj' and origem_id like '%:' || (select m0 from c)), 'mês atual sem custo lançado: 20% de R$ 70.000 + 50% de R$ 10.000 = R$ 19.000, para o dia 15 do mês seguinte');
select pg_temp.deve_falhar('select fin_baixar(''custo_proj'', (select origem_id from fin_titulos() where origem = ''custo_proj'' limit 1), current_date, ''44444444-4444-4444-4444-444444444444'', 10)', 'pagar um custo que é só projeção');
select pg_temp.deve_falhar('select fin_programar(jsonb_build_array(jsonb_build_object(''origem'', ''custo_proj'', ''origem_id'', (select origem_id from fin_titulos() where origem = ''custo_proj'' limit 1))), current_date, ''44444444-4444-4444-4444-444444444444'', ''PIX'')', 'programar um custo que é só projeção');
-- compra lançada no mês: vira título de verdade e sai da projeção
reset role; select set_config('request.jwt.claim.sub','',false);
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777771', (select id from o), '55555555-5555-5555-5555-555555555555', 'C-1', current_date, 'aprovada', 'x');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777771', 'Item', 1, 4000, 'SER.PAV', 'CC0045');
insert into compra_parcelas (compra_id, numero, vencimento, valor) values ('77777777-7777-7777-7777-777777777771', 1, current_date + 20, 4000);
select pg_temp.como('3');
select pg_temp.confere((select valor = 15000 from fin_titulos() where origem = 'custo_proj' and origem_id like '%:' || (select m0 from c))
  and (select valor = 4000 and situacao = 'aberto' from fin_titulos() where origem = 'compra' and documento like 'NF-e C-1%'), 'compra de R$ 4.000 lançada no mês: projeção cai para R$ 15.000 e a compra entra como título real (sem contar duas vezes)');
-- projeção salva prevalece
reset role; select set_config('request.jwt.claim.sub','',false);
set session_replication_role = replica;
insert into projecoes (id, obra_id, ano, numero, status) values ('99999999-9999-9999-9999-99999999999b', (select id from o), extract(year from current_date)::int, 2, 'salva');
insert into projecao_meses (projecao_id, mes, custo, faturamento, realizado) values ('99999999-9999-9999-9999-99999999999b', extract(month from current_date)::int, 30000, 0, false);
set session_replication_role = origin;
select pg_temp.como('3');
select pg_temp.confere((select valor = 26000 and documento = 'projeção nº 2' from fin_titulos() where origem = 'custo_proj' and origem_id like '%:' || (select m0 from c)), 'projeção salva prevalece: R$ 30.000 − R$ 4.000 já lançados = R$ 26.000');
-- custo lançado acima do previsto: não sobra projeção (nunca negativa)
reset role; select set_config('request.jwt.claim.sub','',false);
update compra_itens set valor_unit = 31000 where compra_id = '77777777-7777-7777-7777-777777777771';
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'custo_proj' and origem_id like '%:' || (select m0 from c)), 'custo lançado acima do previsto: não sobra custo projetado no mês');
reset role; select set_config('request.jwt.claim.sub','',false);
update obras set situacao = 'paralisada' where id = (select id from o);
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem in ('custo_proj','projetado')), 'obra paralisada não projeta custo nem faturamento');
\echo ACEITE CUSTO PROJETADO: TODOS OS TESTES PASSARAM
