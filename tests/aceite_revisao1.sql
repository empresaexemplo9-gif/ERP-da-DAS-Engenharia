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
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000a','campo@teste'),('00000000-0000-0000-0000-000000000001','dp@teste') on conflict do nothing;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', array(select id from obras));

-- 1. duplicar planejamento preserva tudo
reset role; set session_replication_role = replica;
update planejamentos set lubrificante_pct = 7, leis_sociais_pct = 81, mes_inicio = 3, parametros = '{"densidade_cbuq":2.4}' where status = 'aprovado';
update plan_servicos set mes_inicio = 4, ordem = 9 where id = (select min(id::text)::uuid from plan_servicos where plan_id = (select id from planejamentos where status = 'aprovado'));
update plan_dist set qtd_fisica = 123, dias_trab = 20 where plan_servico_id in (select id from plan_servicos where plan_id = (select id from planejamentos where status = 'aprovado'));
insert into plan_recurso_vinculo (plan_recurso_id, insumo_id) select r.id, (select id from insumos limit 1) from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id where s.plan_id = (select id from planejamentos where status = 'aprovado') and not exists (select 1 from plan_recurso_vinculo v where v.plan_recurso_id = r.id) limit 1;
set session_replication_role = origin;
select pg_temp.como('e');
create temp table r as select (select id from planejamentos where status = 'aprovado') a, plan_duplicar((select id from planejamentos where status = 'aprovado'), 'Cópia fiel') b;
reset role;
select pg_temp.confere((select p.lubrificante_pct = 7 and p.leis_sociais_pct = 81 and p.mes_inicio = 3 and p.parametros->>'densidade_cbuq' = '2.4' from planejamentos p, r where p.id = r.b), 'cópia leva lubrificante, leis sociais, mês de início e parâmetros');
select pg_temp.confere((select count(*) from plan_servicos s, r where s.plan_id = r.b and s.mes_inicio = 4 and s.ordem = 9) = 1, 'cópia leva mês de início e ordem do serviço');
select pg_temp.confere((select count(*) filter (where d.qtd_fisica = 123 and d.dias_trab = 20) = count(*) and count(*) > 0 from plan_dist d join plan_servicos s on s.id = d.plan_servico_id, r where s.plan_id = r.b), 'cópia leva o físico e os dias trabalhados da distribuição');
select pg_temp.confere((select count(*) from plan_recurso_vinculo v join plan_recursos pr on pr.id = v.plan_recurso_id join plan_servicos s on s.id = pr.plan_servico_id, r where s.plan_id = r.b)
  = (select count(*) from plan_recurso_vinculo v join plan_recursos pr on pr.id = v.plan_recurso_id join plan_servicos s on s.id = pr.plan_servico_id, r where s.plan_id = r.a) and (select count(*) from plan_recurso_vinculo) >= 2, 'cópia leva os vínculos de insumo, equipamento e função');

-- 2. materiais da ficha baixam o estoque e entram no consumo
select pg_temp.como('c');
insert into fichas (id, obra_id, tipo, data, servico, frente) select '77777777-7777-7777-7777-777777777777', id, 'reciclagem', '2026-12-10', 'SER.PAV', 'Frente A' from obras;
insert into ficha_linhas (ficha_id, ordem, dados) values ('77777777-7777-7777-7777-777777777777', 1, '{"estaca_ini":10,"estaca_fim":20,"largura":7,"cimento":4200}');
reset role;
insert into insumos (codigo, descricao, unidade) values ('ZZ.TESTE', 'Insumo de teste', 'kg');
create temp table m as select (select id from insumos order by codigo limit 1) i1, (select id from insumos order by codigo offset 1 limit 1) i2, (select id from depositos where obra_id = (select id from obras) limit 1) dep; grant select on m, r to authenticated;
select pg_temp.confere((select dep is not null from m), 'cenário tem depósito');
create temp table antes as select coalesce(sum(quantidade), 0) q from est_movimentos() e, m where e.insumo_id = m.i1 and e.deposito_id = m.dep; grant select on antes to authenticated;
select pg_temp.como('c');
select ficha_conferir_ext('77777777-7777-7777-7777-777777777777', 1400, 'm²', null, jsonb_build_object('materiais', jsonb_build_array(jsonb_build_object('insumo_id', m.i1, 'quantidade', 4200, 'deposito_id', m.dep), jsonb_build_object('insumo_id', m.i2, 'quantidade', 12)))) from m;
select pg_temp.confere((select count(*) = 2 from producao_materiais), 'os dois materiais da ficha ficam ligados à produção');
select pg_temp.confere((select coalesce(sum(e.quantidade), 0) from est_movimentos() e, m where e.insumo_id = m.i1 and e.deposito_id = m.dep) = (select q - 4200 from antes), 'material com depósito baixa o estoque');
select pg_temp.confere((select count(*) = 2 and bool_and(c.producao = 1400) from consumo_materiais((select id from obras), '2026-12-01', '2026-12-31') c where c.servico = 'SER.PAV' and c.aplicado in (4200, 12)), 'os materiais da ficha entram no consumo plano × campo');
select ficha_reabrir('77777777-7777-7777-7777-777777777777');
select pg_temp.confere((select count(*) = 0 from producao_materiais), 'reabrir a ficha devolve o material');
insert into fichas (id, obra_id, tipo, data, servico) select '88888888-8888-8888-8888-888888888888', id, 'taxas', '2026-12-11', 'SER.PAV' from obras;
insert into ficha_linhas (ficha_id, dados) values ('88888888-8888-8888-8888-888888888888', '{"bruto":5}');
select pg_temp.deve_falhar('select ficha_conferir_ext(''88888888-8888-8888-8888-888888888888'', 0, ''un'', null, jsonb_build_object(''materiais'', jsonb_build_array(jsonb_build_object(''insumo_id'', (select i1 from m), ''quantidade'', 5))))', 'material em ficha sem produção');

-- 3. aluguel interno só pelo diretor
select pg_temp.como('d');
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id) select 'PRP-T1', 'Rolo próprio de teste', 'rolo', 'proprio', 100, 'hora', id from obras;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id, locador) select 'ALG-T1', 'Rolo alugado de teste', 'rolo', 'alugado', 100, 'hora', id, 'Locadora de exemplo' from obras;
select pg_temp.como('e');
select pg_temp.deve_falhar('update equipamentos set valor = 150 where codigo = ''PRP-T1''', 'engenheiro altera aluguel interno do próprio');
select pg_temp.deve_falhar('update equipamentos set valor = 150 where codigo = ''ALG-T1''', 'engenheiro altera valor do alugado já cadastrado');
update equipamentos set descricao = 'Rolo próprio' where codigo = 'PRP-T1';
select pg_temp.deve_falhar('update equipamentos set propriedade = ''proprio'' where codigo = ''ALG-T1''', 'engenheiro transforma alugado em próprio com valor');
select pg_temp.como('d');
update equipamentos set valor = 150 where codigo = 'PRP-T1';
select pg_temp.confere((select valor = 150 from equipamentos where codigo = 'PRP-T1'), 'diretor define o aluguel interno');

-- 4. operadores sem dados pessoais
select pg_temp.como('a');
select pg_temp.confere((select count(*) = 0 from colaboradores), 'ADM de equipamentos não lê o cadastro de pessoal');
select pg_temp.confere((select count(*) > 0 from operadores_lista((select id from obras))), 'mas recebe chapa e nome para escolher o operador');

-- 5. revisão aprovada congelada e PI travado
select pg_temp.como('e');
select pg_temp.deve_falhar('update contrato_qtd set quantidade = quantidade + 1', 'alterar quantidade de revisão aprovada');
select pg_temp.deve_falhar('delete from contrato_revisoes', 'excluir revisão aprovada');
select pg_temp.deve_falhar('update contrato_revisoes set data_aprovacao = null', 'retirar a aprovação da revisão');
insert into contrato_revisoes (id, obra_id, numero, nome) select '99999999-9999-9999-9999-999999999999', id, 7, 'RPFO de teste' from obras;
insert into contrato_qtd (revisao_id, item_id, quantidade) select '99999999-9999-9999-9999-999999999999', id, 10 from contrato_itens limit 1;
update contrato_qtd set quantidade = 11 where revisao_id = '99999999-9999-9999-9999-999999999999';
update contrato_revisoes set data_aprovacao = '2026-12-01' where id = '99999999-9999-9999-9999-999999999999';
select pg_temp.deve_falhar('update contrato_qtd set quantidade = 12 where revisao_id = ''99999999-9999-9999-9999-999999999999''', 'alterar revisão depois de aprovada');
select pg_temp.confere((select count(*) > 0 from medicao_itens), 'cenário tem medição');
select pg_temp.deve_falhar('update contrato_itens set preco_unit = preco_unit + 1 where id in (select item_id from medicao_itens)', 'alterar PI de item já medido');

-- 6. DP programa a folha, e só a folha
select pg_temp.como('d');
insert into fin_contas (nome) values ('Conta de teste');
select pg_temp.confere((select count(*) > 0 from fin_titulos(null) where origem not in ('folha','guia_folha')), 'diretor vê os títulos de compras');
select pg_temp.como('1');
select pg_temp.confere((select count(*) = 0 from fin_titulos(null) where origem not in ('folha','guia_folha')), 'DP não vê títulos fora da folha');
select pg_temp.confere((select count(*) = 1 from fin_contas), 'DP enxerga as contas para programar');
select pg_temp.deve_falhar('select fin_programar(''[{"origem":"compra","origem_id":"x"}]'', ''2026-12-20'', (select id from fin_contas limit 1), ''pix'')', 'DP programa compra');
reset role;
select pg_temp.confere((select count(*) = 1 from pg_proc where proname = 'est_movimentos') and not has_function_privilege('anon', 'est_movimentos()', 'execute'), 'movimentos de estoque: uma só função, fechada para quem não entrou');
select 'ACEITE REVISAO LOTE 1: TODOS OS TESTES PASSARAM' as resultado;
