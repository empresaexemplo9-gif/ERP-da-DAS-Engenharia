-- Teste de aceite da análise de preço (Projetado I) e da visão anual, sobre a obra fictícia DEMO-001.
-- Novembro: material planejado a R$ 300, comprado a R$ 340 (80 un); equipamento planejado e medido a R$ 150/h (128 h).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
grant usage on schema public, auth to authenticated, anon;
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
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
create temp table o as select id from obras; grant select on o to authenticated;
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 3 and bool_and(vinculo is null and diferenca is null) from rd_precos((select id from o), '2026-11-01')), 'sem vínculo, os três recursos do plano aparecem aguardando ligação');
-- o plano está aprovado e congelado, mas o vínculo pode ser feito
insert into plan_recurso_vinculo (plan_recurso_id, insumo_id) select r.id, i.id from plan_recursos r, insumos i where r.tipo = 'material' and i.codigo = 'MAT-DEMO';
insert into plan_recurso_vinculo (plan_recurso_id, equipamento_id) select r.id, e.id from plan_recursos r, equipamentos e where r.tipo = 'equipamento' and e.codigo = 'EQ-DEMO';
select pg_temp.deve_falhar('insert into plan_recurso_vinculo (plan_recurso_id) select id from plan_recursos where tipo = ''mao_de_obra''', 'vínculo sem escolher insumo, equipamento ou função');
select pg_temp.confere((select preco_plan = 300 and preco_prat = 340 and qtd_prat = 80 and diferenca = 3200 from rd_precos((select id from o), '2026-11-01') where tipo = 'material'),
  'material: planejado R$ 300, praticado R$ 340 em 80 un → R$ 3.200 a mais por preço');
select pg_temp.confere((select preco_plan = 150 and preco_prat = 150 and qtd_prat = 128 and diferenca = 0 from rd_precos((select id from o), '2026-11-01') where tipo = 'equipamento'),
  'equipamento: R$ 150/h planejado e medido em 128 h → sem diferença de preço');
select pg_temp.confere((select preco_prat is null and diferenca is null from rd_precos((select id from o), '2026-10-01') where tipo = 'material'), 'mês sem compra do insumo: sem preço praticado');
select pg_temp.como('d');
insert into plan_recurso_vinculo (plan_recurso_id, funcao_id) select r.id, f.id from plan_recursos r, funcoes f where r.tipo = 'mao_de_obra' and f.nome like 'Ajudante%';
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 0 from rd_precos((select id from o), '2026-11-01') where tipo = 'mao_de_obra'), 'controller não recebe a linha de mão de obra (salário médio por função)');
select pg_temp.como('d');
select pg_temp.confere((select preco_plan = round(1 * 200 * 30 / 1.25, 2) and vinculo like 'Ajudante%' from rd_precos((select id from o), '2026-11-01') where tipo = 'mao_de_obra'), 'diretor vê a mão de obra: R$ 200/dia do plano = R$ 4.800 por pessoa/mês');
-- visão anual
select pg_temp.confere((select jsonb_array_length(j->'meses') = 12 and (j->'meses'->10->>'faturamento')::numeric = 60000 and (j->'meses'->10->>'custo')::numeric = 67000 and (j->'meses'->9->>'custo')::numeric = 0
  and not (j->'meses'->10->>'fechado')::boolean from (select rd_ano((select id from o), 2026) j) x), 'visão anual: 12 meses, com novembro em R$ 60.000 de faturamento e R$ 67.000 de custo');
select pg_temp.confere((select (select sum((s->>'valor')::numeric) from jsonb_array_elements(j->'servicos') s where s->>'servico' = 'SER.PAV' and (s->>'mes')::int = 11) = 59900 from (select rd_ano((select id from o), 2026) j) x), 'custo por serviço e mês (SER.PAV em novembro: R$ 59.900)');
select pg_temp.como('a'); select pg_temp.confere(rd_ano((select id from o), 2026) is null and (select count(*) = 0 from rd_precos((select id from o), '2026-11-01')), 'perfil de equipamentos não vê a análise de preço nem a visão anual');
reset role;
select 'ACEITE RD PREÇOS E ANO: TODOS OS TESTES PASSARAM' as resultado;
