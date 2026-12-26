-- Teste de aceite da revisão 4: fechamento mensal (RD), resultado da obra e projeção anual (obra fictícia DEMO-001).
-- Roda inteiro numa transação e desfaz tudo no fim.
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),
  ('00000000-0000-0000-0000-00000000000f','fin@teste'),('00000000-0000-0000-0000-00000000000a','adm@teste') on conflict do nothing;
insert into perfis (user_id, nome, perfil) values ('00000000-0000-0000-0000-00000000000d','Dir Teste','diretor'),('00000000-0000-0000-0000-00000000000e','Eng Teste','engenheiro'),
  ('00000000-0000-0000-0000-00000000000c','Controller Teste','controller'),('00000000-0000-0000-0000-00000000000f','Fin Teste','financeiro'),('00000000-0000-0000-0000-00000000000a','Adm Teste','adm')
  on conflict (user_id) do update set perfil = excluded.perfil, nome = excluded.nome;
insert into usuario_obras select u, (select id from obras where codigo = 'DEMO-001') from unnest(array['00000000-0000-0000-0000-00000000000e','00000000-0000-0000-0000-00000000000c','00000000-0000-0000-0000-00000000000a']::uuid[]) u on conflict do nothing;
grant usage on schema public, auth to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,true), set_config('request.jwt.claims','{"aal":"aal2"}',true) $$;
create function pg_temp.raiz() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true), set_config('request.jwt.claims','',true) $$;
create function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
create temp table o on commit drop as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table t (k text primary key, id uuid) on commit drop; grant all on t to authenticated;

-- resultado da obra: financeiro vê o realizado; custo planejado com adm. central (61.000 + 3,5% de 60.000)
select pg_temp.como('f');
select pg_temp.confere((select fat = 60000 and custo = 64900 and adm_central = 2100 and resultado = -7000 from obra_resultado((select id from o), 2026) where mes = 11), 'financeiro vê faturamento, custo e resultado realizados de novembro');
select pg_temp.confere((select plan_custo = 63100 from obra_resultado((select id from o), 2026) where mes = 11), 'custo planejado de novembro inclui a adm. central do plano: R$ 63.100');

-- pendências de justificativa: só diretor, engenheiro e controller
select pg_temp.como('a');
select pg_temp.confere((select count(*) = 0 from rd_pendencias((select id from o), '2026-11-01')), 'perfil administrativo não lê as pendências do RD');
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 1 and min(cc) = 'CC0045' and min(diferenca) = 3200 from rd_pendencias((select id from o), '2026-11-01')), 'engenheiro vê a pendência SER.PAV / CC0045 de R$ 3.200');
select pg_temp.confere((select projetado1 = 36000 and projetado2 = 24000 and realizado = 27200 from rd_grupos((select id from o), '2026-11-01') where servico = 'SER.PAV' and grupo = 'Materiais'), 'RD por grupo com a mesma conta do RD do mês');

-- fechar: mês futuro recusado; rascunho de projeção criado antes do fechamento recebe o mês como realizado
select pg_temp.deve_falhar($q$select fechar_mes((select id from o), (date_trunc('month', current_date) + interval '1 month')::date)$q$, 'fechar mês que ainda não começou');
insert into t select 'p1', projecao_nova((select id from o), 2026);
select pg_temp.confere((select not realizado and custo = 63100 from projecao_meses where projecao_id = (select id from t where k = 'p1') and mes = 11), 'rascunho criado com novembro em aberto (projetado)');
insert into justificativas (obra_id, competencia, servico, cc, texto) values ((select id from o), '2026-11-01', 'SER.PAV', 'CC0045', 'Compra para estoque de segurança');
insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from o), '2026-11-01');
select pg_temp.confere((select realizado and custo = 67000 and faturamento = 60000 from projecao_meses where projecao_id = (select id from t where k = 'p1') and mes = 11), 'ao fechar novembro, o rascunho passa a trazer o realizado: custo R$ 67.000 e faturamento R$ 60.000');
select pg_temp.confere((select taxas->>'adm' = '3.5' and (taxas->>'imp')::numeric = 0 from fechamentos where competencia = '2026-11-01'), 'o fechamento guarda as taxas usadas');
select projecao_itens_gerar((select id from t where k = 'p1'));
select projecao_item_dist((select id from t where k = 'p1'), (select item_id from projecao_itens where projecao_id = (select id from t where k = 'p1')), array[0,0,0,0,0,0,0,0,0,0,0,100]);
select projecao_item_dist_custo((select id from t where k = 'p1'), (select item_id from projecao_itens where projecao_id = (select id from t where k = 'p1')), array[0,0,0,0,0,0,0,0,0,0,0,90]);
select projecao_aplicar_saldo((select id from t where k = 'p1')), projecao_aplicar_custo((select id from t where k = 'p1'));
select projecao_salvar((select id from t where k = 'p1'));
select pg_temp.confere((select sum(faturamento) = 100000 and sum(custo) filter (where mes = 11) = 67000 from projecao_meses where projecao_id = (select id from t where k = 'p1')), 'projeção salva: novembro realizado + saldo de dezembro = R$ 100.000 de faturamento no ano');

-- regra de imposto nova não alcança o mês fechado
select pg_temp.como('d');
insert into regras (chave, obra_id, valor) values ('imposto_pct_obra', (select id from o), '8');
select pg_temp.confere((select (resultado_mes((select id from o), '2026-11-01')->>'custo')::numeric = 67000), 'imposto de 8% gravado depois: novembro fechado continua com custo de R$ 67.000');
select pg_temp.confere((select imposto_pct_rd((select id from o), '2026-12-01') = 8 and imposto_pct_rd((select id from o), '2026-11-01') = 0), 'a regra nova vale para dezembro (aberto), não para novembro (fechado)');
select pg_temp.confere((select count(*) = 0 from rd_pendencias((select id from o), '2026-11-01')), 'novembro não ganha pendência de imposto depois de fechado');
select pg_temp.raiz(); delete from regras where chave = 'imposto_pct_obra';

-- controller só consulta a projeção
select pg_temp.como('e'); insert into t select 'p2', projecao_nova((select id from o), 2026);
select pg_temp.como('c');
update projecao_meses set custo = 123 where projecao_id = (select id from t where k = 'p2') and mes = 12;
select pg_temp.confere((select custo <> 123 from projecao_meses where projecao_id = (select id from t where k = 'p2') and mes = 12), 'controller não altera o custo do rascunho de projeção');

-- cópia do plano: comparação com a anterior sem cópia usa o plano aprovado; observação por mudança; herança na projeção seguinte
select pg_temp.como('e');
select pg_temp.confere((select pct_custo[12] = 90 from projecao_itens where projecao_id = (select id from t where k = 'p2')), 'nova projeção herda o percentual de custo da anterior');
select projecao_copiar_plano((select id from t where k = 'p2'));
update projecao_recursos set preco = 400 where tipo = 'material' and projecao_servico_id in (select id from projecao_servicos where projecao_id = (select id from t where k = 'p2'));
select pg_temp.confere((select count(*) = 1 and min(campo) = 'preço' and min(antes) = '300' and min(depois) = '400' from projecao_recursos_mudancas((select id from t where k = 'p2'))), 'anterior sem cópia do plano: só aparece o preço que mudou (300 → 400), nada de "incluído"');
insert into projecao_recurso_obs (projecao_id, servico, recurso, campo, obs) select (select id from t where k = 'p2'), servico, recurso, campo, 'Cotação nova do material' from projecao_recursos_mudancas((select id from t where k = 'p2'));
select pg_temp.confere((select obs = 'Cotação nova do material' from projecao_recursos_mudancas((select id from t where k = 'p2'))), 'observação gravada na mudança do recurso');
select projecao_aplicar_custo((select id from t where k = 'p2')); select projecao_salvar((select id from t where k = 'p2'));
select pg_temp.deve_falhar($q$update projecao_recurso_obs set obs = 'x'; select 1/(select count(*) from projecao_recurso_obs where obs = 'x')$q$, 'alterar observação de projeção salva');
insert into t select 'p3', projecao_nova((select id from o), 2026);
select pg_temp.confere((select count(*) = 1 from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id where s.projecao_id = (select id from t where k = 'p3') and r.preco = 400), 'projeção seguinte já nasce com a cópia ajustada (material a R$ 400)');
select pg_temp.confere((select count(*) = 0 from projecao_recursos_mudancas((select id from t where k = 'p3'))), 'sem mudança de recursos entre a projeção 2 e a 3');
select pg_temp.confere((select custo = 7200 from projecao_custo_cc((select id from t where k = 'p3')) where mes = 12 and cc = 'CC0045'), 'custo do saldo pelo preço ajustado: 400 × 20 un × 90%');

-- RD com "projetado pela projeção": pendências e grupos seguem o RD do mês
select pg_temp.raiz(); insert into regras (chave, obra_id, valor) values ('rd_projetado', null, '"projecao"');
select pg_temp.como('e');
select pg_temp.confere((select g.projetado2 = m.projetado2 and g.projetado2 = 7200 from rd_grupos((select id from o), '2026-12-01') g, rd_mes((select id from o), '2026-12-01') m where g.servico = 'SER.PAV' and g.grupo = 'Materiais' and m.cc = 'CC0045'), 'com a regra, o RD por grupo de dezembro usa a projeção salva');
select pg_temp.confere((select projetado2 = 7200 from rd_pendencias((select id from o), '2026-12-01') where cc = 'CC0045'), 'e as pendências também');
select pg_temp.raiz(); delete from regras where chave = 'rd_projetado';

-- preço praticado do material pelo mês de custo da compra
set local session_replication_role = replica;
insert into insumos (id, codigo, descricao, unidade) values ('66666666-6666-6666-6666-666666666601', 'INS-R4', 'Material de teste', 'un');
insert into plan_recurso_vinculo (plan_recurso_id, insumo_id) select r.id, '66666666-6666-6666-6666-666666666601' from plan_recursos r where r.tipo = 'material' on conflict (plan_recurso_id) do update set insumo_id = excluded.insumo_id;
update compra_itens set insumo_id = '66666666-6666-6666-6666-666666666601';
update compras set competencia = '2026-12-01';
set local session_replication_role = origin;
select pg_temp.como('e');
select pg_temp.confere((select qtd_prat is null from rd_precos((select id from o), '2026-11-01') where tipo = 'material') and (select qtd_prat > 0 from rd_precos((select id from o), '2026-12-01') where tipo = 'material'), 'compra com mês de custo em dezembro: preço praticado aparece em dezembro, não em novembro');

-- saldo da projeção pelo último índice de reajuste disponível
select pg_temp.raiz(); set local session_replication_role = replica;
update obras set data_base = '2025-06-01' where id = (select id from o);
insert into indices (grupo, mes, valor) values ('pav', '2025-06-01', 100), ('pav', '2026-01-01', 104), ('pav', least(date_trunc('month', current_date)::date, date '2026-12-01'), 110) on conflict do nothing;   -- o índice mais recente dentro do ano da projeção (2026), em qualquer data
set local session_replication_role = origin;
select pg_temp.como('e'); select projecao_itens_gerar((select id from t where k = 'p3'));
select pg_temp.confere((select preco = 1100 from projecao_itens where projecao_id = (select id from t where k = 'p3')), 'saldo valorizado pelo índice mais recente (1,10), não pelo de janeiro (1,04)');
select pg_temp.raiz();
rollback;
\echo ACEITE REVISAO 4 FECHAMENTO: TODOS OS TESTES PASSARAM
