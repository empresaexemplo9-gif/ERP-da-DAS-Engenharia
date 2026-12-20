-- Teste de aceite: contas a pagar de terceiros e de locação, custo futuro da projeção e auditoria ampliada (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 100000, '2026-11-01');
insert into fornecedores (id, razao, prazo_dias) values ('55555555-5555-5555-5555-555555555555', 'Subempreiteiro de exemplo', 20), ('66666666-6666-6666-6666-666666666666', 'Locadora de exemplo', 15);

create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
-- medição de terceiro vira título a pagar
select pg_temp.como('e');
insert into lancamentos_custo (id, obra_id, data, servico, cc, origem, descricao, valor, ref, fornecedor_id)
  values ('88888888-8888-8888-8888-888888888881', (select id from o), current_date, 'SER.PAV', 'CC0047', 'terceiro', 'Medição de dezembro', 5000, 'MED-T 01', '55555555-5555-5555-5555-555555555555');
select pg_temp.como('3');
select pg_temp.confere((select situacao = 'pendente_aprovacao' from fin_titulos() where origem = 'terceiro'), 'custo de terceiro lançado pelo engenheiro aguarda o diretor antes de ser liberado para pagamento');
select pg_temp.deve_falhar('select fin_baixar(''terceiro'', ''88888888-8888-8888-8888-888888888881'', current_date, ''44444444-4444-4444-4444-444444444444'', 5000, 0, 0, 0, ''PIX'')', 'pagar custo de terceiro ainda não aprovado');
select pg_temp.como('e'); select pg_temp.deve_falhar('select custo_terceiro_aprovar(''88888888-8888-8888-8888-888888888881'')', 'engenheiro aprovar o próprio nível do diretor');
select pg_temp.deve_falhar('update lancamentos_custo set aprovacao = ''aprovada'' where id = ''88888888-8888-8888-8888-888888888881''', 'aprovar direto na tabela');
select pg_temp.como('d'); select custo_terceiro_aprovar('88888888-8888-8888-8888-888888888881');
select pg_temp.como('3');
select pg_temp.confere((select valor = 5000 and favorecido = 'Subempreiteiro de exemplo' and vencimento = current_date + 20 and situacao = 'aberto' and documento = 'MED-T 01'
  from fin_titulos() where origem = 'terceiro'), 'medição de terceiro vira conta a pagar, com o prazo do fornecedor');
select fin_baixar('terceiro', '88888888-8888-8888-8888-888888888881', current_date, '44444444-4444-4444-4444-444444444444', 5000, 0, 0, 0, 'PIX');
select pg_temp.confere((select situacao = 'pago' from fin_titulos() where origem = 'terceiro'), 'título do terceiro é pago pelo financeiro');
select pg_temp.confere((select debito = '2.1.01' and historico = 'Terceiro · Medição de dezembro' and valor = 5000 from ctb_lancamentos(current_date, current_date) where origem = 'pagamento'), 'o pagamento quita Fornecedores na contabilidade');

-- locação: equipamento alugado gera um título por equipamento e mês; o próprio (aluguel interno) não gera
reset role; select set_config('request.jwt.claim.sub','',false);
select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'locacao'), 'equipamento próprio (aluguel interno) não gera conta a pagar');
update equipamentos set propriedade = 'alugado', locador_id = '66666666-6666-6666-6666-666666666666' where codigo = 'EQ-DEMO';
select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'locacao'), 'alugado sem medição de locação aprovada ainda não gera conta a pagar');
insert into equip_medicoes (obra_id, equipamento_id, competencia, ini, fim, dias_obra, bruto, status)
  select l.obra_id, e.id, '2026-11-01', '2026-11-01', '2026-11-30', 30, sum(l.valor), 'aprovada' from lancamentos_custo l join equipamentos e on e.codigo = 'EQ-DEMO'
  where l.origem = 'equipamento' and l.ref like 'MED-EQ %' and not l.cancelado group by 1, 2;
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 1 and bool_and(favorecido = 'Locadora de exemplo' and valor = (select sum(valor) from lancamentos_custo where origem = 'equipamento' and ref like 'MED-EQ %')
  and vencimento = date '2026-11-30' + 15 and descricao like 'Locação de EQ-DEMO%') from fin_titulos() where origem = 'locacao'), 'equipamento alugado: medição do mês vira um título para o locador');

-- projeção nova: custo dos meses futuros com administração central e impostos
select pg_temp.como('e'); create temp table pj as select projecao_nova((select id from o), 2026) id; grant select on pj to authenticated;
select pg_temp.confere((select pm.custo = round(19000 + 40000 * ((select adm_central_pct from planejamentos where status = 'aprovado') + imposto_pct((select id from o), '2026-12-01')) / 100, 2) and pm.custo > 19000
  from projecao_meses pm where pm.projecao_id = (select id from pj) and pm.mes = 12), 'projeção: dezembro = custo direto + administração central e impostos sobre o faturamento');

-- auditoria ampliada
reset role; select set_config('request.jwt.claim.sub','',false);
update fornecedores set prazo_dias = 21 where id = '55555555-5555-5555-5555-555555555555';
update insumos set descricao = descricao || ' ';
select pg_temp.confere((select count(*) >= 1 from auditoria where tabela = 'fornecedores' and acao = 'UPDATE') and (select count(*) >= 1 from auditoria where tabela = 'insumos')
  and (select count(*) >= 12 from auditoria where tabela = 'projecao_meses'), 'cadastros e projeção passam a ficar na auditoria');
\echo ACEITE TERCEIROS, LOCAÇÃO E AUDITORIA: TODOS OS TESTES PASSARAM
