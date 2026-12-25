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
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('e');
create temp table pj as select projecao_nova((select id from o), 2026) id; grant select on pj to authenticated;
select projecao_item_dist((select id from pj), (select item_id from projecao_itens), '{0,0,0,0,0,0,0,0,0,0,25,50}');
create temp table c as select * from projecao_custo_cc((select id from pj)); grant select on c to authenticated;
create temp table ip as select imposto_pct((select id from o), '2026-12-01') p; grant select on ip to authenticated;
select pg_temp.confere((select sum(custo) filter (where cc = 'CC0033') = 2400 and sum(custo) filter (where cc = 'CC0031') = 1600 and sum(custo) filter (where cc = 'CC0045') = 3000 from c where mes = 12 and servico = 'SER.PAV'),
  'dezembro: custo direto na proporção do faturamento projetado (20% de cada recurso), só sobre a parte ainda a executar: metade do saldo (20 de 40) já foi executada e não medida, então entra só como faturamento');
select pg_temp.confere((select saldo_qtd = 40 and qtd_exec = 20 from projecao_itens where projecao_id = (select id from pj)), 'a projeção guarda quanto do saldo já está executado e aguardando medição');
select pg_temp.confere((select custo = 5000 from c where mes = 12 and cc = 'CC0001') and (select custo = 700 from c where mes = 12 and cc = 'CC0028')
  and (select coalesce(sum(custo), 0) = round(20000 * (select p from ip) / 100, 2) from c where mes = 12 and cc = 'CC0030'), 'indireto mensal do plano (R$ 5.000), adm. central de 3,5% (R$ 700) e impostos pela taxa vigente');
-- serviço do contrato sem faturamento no plano: o custo acompanha o percentual do saldo (e não o custo mensal repetido em todo mês em aberto)
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table fat0 as select id, faturamento from plan_servicos where servico = 'SER.PAV' and plan_id = (select id from planejamentos where status = 'aprovado' and ano = 2026 and obra_id = (select id from o));
set session_replication_role = replica;   -- só no teste: simula um plano aprovado que ficou sem faturamento
update plan_servicos set faturamento = 0 where id in (select id from fat0);
set session_replication_role = origin;
select pg_temp.como('e');
create temp table c0 as select * from projecao_custo_cc((select id from pj)); grant select on c0 to authenticated;
select pg_temp.confere((select sum(custo) filter (where cc = 'CC0033') = 6000 and sum(custo) filter (where cc = 'CC0031') = 4000 and sum(custo) filter (where cc = 'CC0045') = 7500 from c0 where mes = 12 and servico = 'SER.PAV'),
  'plano sem faturamento no serviço: dezembro leva 25% do custo de cada recurso (50% do saldo, metade já executada)');
select pg_temp.confere((select sum(custo) filter (where cc = 'CC0033') = 3000 and sum(custo) filter (where cc = 'CC0031') = 2000 and sum(custo) filter (where cc = 'CC0045') = 3750 from c0 where mes = 11 and servico = 'SER.PAV'),
  'e novembro leva 12,5% (25% do saldo, metade já executada)');
select pg_temp.confere((select coalesce(sum(custo), 0) = 0 from c0 where servico = 'SER.PAV' and mes not in (11, 12)), 'e mês sem saldo distribuído não recebe custo do serviço');
reset role; select set_config('request.jwt.claim.sub','',false);
set session_replication_role = replica;
update plan_servicos p set faturamento = f.faturamento from fat0 f where f.id = p.id;
set session_replication_role = origin;
select pg_temp.como('e');
select pg_temp.confere(projecao_aplicar_custo((select id from pj)) = (select sum(custo) from c), 'aplicar o custo devolve o total dos meses em aberto');
select pg_temp.confere((select custo = (select sum(custo) from c where mes = 12) from projecao_meses where projecao_id = (select id from pj) and mes = 12)
  and (select custo = 0 from projecao_meses where projecao_id = (select id from pj) and mes = 10), 'o custo de cada mês em aberto passa a ser o calculado; mês sem faturamento projetado fica zerado');
select pg_temp.como('c'); select pg_temp.deve_falhar('select projecao_aplicar_custo((select id from pj))', 'controller aplicar o custo na projeção');
select pg_temp.confere((select count(*) > 0 from projecao_custo_cc((select id from pj))), 'controller consulta o custo por centro de custo');
select pg_temp.como('e'); select projecao_salvar((select id from pj));
select pg_temp.deve_falhar('select projecao_aplicar_custo((select id from pj))', 'recalcular o custo de projeção salva');
-- nova projeção: mudanças em relação à anterior, indireto residual, ganhos com valor e anexo
create temp table pj2 as select projecao_nova((select id from o), 2026) id; grant select on pj2 to authenticated;
select pg_temp.confere((select count(*) = 0 from projecao_mudancas((select id from pj2))), 'projeção nova igual à anterior: nenhuma mudança registrada');
select projecao_item_dist((select id from pj2), (select item_id from projecao_itens where projecao_id = (select id from pj2)), '{0,0,0,0,0,0,0,0,0,0,75,0}');
select pg_temp.confere((select count(*) = 1 and bool_and(distribuicao_mudou and situacao = 'alterado' and qtd_antes = qtd_depois) from projecao_mudancas((select id from pj2))), 'mudança de distribuição aparece no registro de alterações');
insert into projecao_mudanca_obs (projecao_id, item_id, obs) select (select id from pj2), item_id, 'Cliente adiou a frente de dezembro' from projecao_itens where projecao_id = (select id from pj2);
select pg_temp.confere((select obs = 'Cliente adiou a frente de dezembro' from projecao_mudancas((select id from pj2))), 'cada mudança aceita observação');
select pg_temp.confere(current_date > '2026-12-31' or (select custo = 5000 from projecao_custo_cc((select id from pj2)) where mes = 12 and cc = 'CC0001'), 'indireto continua correndo no mês atual mesmo sem faturamento projetado');
update projecoes set ganhos = 'Reequilíbrio do CAP', ganhos_valor = 15000, perdas_valor = 4000 where id = (select id from pj2);
insert into anexos_doc (obra_id, tipo, ref_id, descricao, path, fonte, versao) select (select id from o), 'projecao', (select id from pj2), 'Planilha de soluções', 'x/projecao/solucoes.xlsx', 'Topografia', 'rev. 2';
select pg_temp.confere((select count(*) = 1 from anexos_doc where tipo = 'projecao' and fonte = 'Topografia'), 'projeção aceita anexo com fonte e versão');
select pg_temp.deve_falhar('insert into anexos_doc (obra_id, tipo, ref_id, descricao, path) select (select id from o), ''projecao'', gen_random_uuid(), ''x'', ''y''', 'anexo de projeção inexistente');
select pg_temp.como('c'); select pg_temp.deve_falhar('insert into projecao_mudanca_obs (projecao_id, item_id, obs) select (select id from pj), item_id, ''x'' from projecao_itens where projecao_id = (select id from pj)', 'observação em projeção já salva');
\echo ACEITE PROJEÇÃO CUSTO POR CC: TODOS OS TESTES PASSARAM
