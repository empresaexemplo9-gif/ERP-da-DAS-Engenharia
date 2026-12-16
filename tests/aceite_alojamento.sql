\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}'); select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fornecedores (id, razao, prazo_dias) values ('77777777-0000-0000-0000-000000000001', 'Locador de imóvel de exemplo', 0);
select pg_temp.como('c');
insert into alojamentos (obra_id, descricao, fornecedor_id, valor_mensal, dia_vencimento, capacidade, inicio) values ((select id from o), 'Casa da Rua A (exemplo)', '77777777-0000-0000-0000-000000000001', 3000, 10, 8, '2026-11-01'),
  ((select id from o), 'Casa da Rua B (exemplo)', '77777777-0000-0000-0000-000000000001', 1500, 5, 4, '2026-12-16');
select pg_temp.confere(alojamento_gerar((select id from o), '2026-12-01') = 2 and alojamento_gerar((select id from o), '2026-12-01') = 0, 'gera o aluguel de dezembro dos dois imóveis e não duplica');
select pg_temp.confere((select count(*) = 2 and sum(valor) = 3800 and bool_and(cc = 'CC0016' and data = '2026-12-31') from lancamentos_custo where ref like 'ALOJ 12/2026%'), 'custo no CC de aluguéis: R$ 3.000 cheio + R$ 800 proporcional (16 dias de R$ 1.500)');
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 2 and bool_and(favorecido = 'Locador de imóvel de exemplo') and min(vencimento) = '2027-01-05' and max(vencimento) = '2027-01-10' from fin_titulos() where origem = 'terceiro'), 'cada aluguel vira conta a pagar ao locador no dia de vencimento do contrato');
-- adiantamento salarial
select pg_temp.deve_falhar('select adiantamento_lancar((select id from colaboradores where chapa = ''EX-01''), ''2026-12-01'', 500)', 'financeiro lançar adiantamento');
select pg_temp.como('1');
select pg_temp.deve_falhar('select adiantamento_lancar((select id from colaboradores where chapa = ''EX-01''), ''2026-12-01'', 1000)', 'adiantamento acima de 40% do salário (R$ 2.200)');
select adiantamento_lancar((select id from colaboradores where chapa = 'EX-01'), '2026-12-01', 800, '2026-12-15');
select pg_temp.deve_falhar('select adiantamento_lancar((select id from colaboradores where chapa = ''EX-01''), ''2026-12-01'', 200)', 'segundo adiantamento que passa do limite do mês');
select pg_temp.confere((select count(*) = 1 and bool_and(valor = 800 and subtipo = 'Adiantamento') from ponto_extras where tipo = 'desconto' and competencia = '2026-12-01'), 'desconto do adiantamento entra na folha de dezembro');
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 1 and bool_and(valor = 800 and favorecido = 'Colaborador A' and vencimento = '2026-12-15') from fin_titulos() where origem = 'avulso' and descricao like 'Adiantamento salarial%'), 'adiantamento vira título a pagar ao colaborador');
\echo ACEITE ALOJAMENTO E ADIANTAMENTO: TODOS OS TESTES PASSARAM
