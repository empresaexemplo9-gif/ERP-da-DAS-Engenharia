-- Teste de aceite: distribuição mensal do planejamento com serviço sem dias (custo indireto) e trava no envio (migração 0134).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text, trecho text default null) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if trecho is not null and position(trecho in sqlerrm) = 0 then raise exception 'FALHA: "%" foi bloqueado por outro motivo: %', rotulo, sqlerrm; end if;
    raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));

-- rascunho a partir do plano aprovado: SER.PAV com prazo (200 un a 5/dia a partir de novembro) e C.INDIRETO sem dias, com custo
select pg_temp.como('e');
create temp table r as select plan_duplicar((select p.id from planejamentos p join obras o on o.id = p.obra_id where o.codigo = 'DEMO-001' and p.status = 'aprovado'), 'Com indireto') id; grant select on r to authenticated;
update plan_servicos set mes_inicio = 11, quantidade = 200 where plan_id = (select id from r) and servico = 'SER.PAV';
delete from plan_dist where plan_servico_id in (select id from plan_servicos where plan_id = (select id from r));
insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
select ps.id, 'CC0001', 'indireto', 'Equipe administrativa do teste', 'mes', 1, 1, 25000, 2 from plan_servicos ps where ps.plan_id = (select id from r) and ps.servico = 'C.INDIRETO';
select pg_temp.confere((select custo_total > 0 and coalesce(dias_corridos, 0) = 0 from v_plan_servicos where plan_id = (select id from r) and servico = 'C.INDIRETO'), 'C.INDIRETO tem custo e não tem dias corridos');

-- sem nenhum mês, o plano não segue
select pg_temp.deve_falhar('select plan_transicao((select id from r), ''enviar'')', 'enviar plano com custo sem nenhum mês na distribuição', 'Distribuição mensal incompleta');
select pg_temp.confere((select status = 'rascunho' from planejamentos where id = (select id from r)), 'o plano continua em rascunho');

-- distribuir: o serviço com prazo pelos dias; o indireto em partes iguais nos meses que o plano ocupa
select pg_temp.confere(plan_distribuir((select id from r)) = 2, 'a distribuição automática alcança os dois serviços');
select pg_temp.confere((select string_agg(mes || ':' || pct_custo, ' ' order by mes) = '11:60.00 12:40.00' from plan_dist d join plan_servicos s on s.id = d.plan_servico_id where s.plan_id = (select id from r) and s.servico = 'SER.PAV'),
  'SER.PAV: 50 dias corridos, 60% em novembro e 40% em dezembro (regra anterior mantida)');
select pg_temp.confere((select string_agg(mes || ':' || pct_custo, ' ' order by mes) = '11:50.00 12:50.00' and sum(pct_custo) = 100 from plan_dist d join plan_servicos s on s.id = d.plan_servico_id where s.plan_id = (select id from r) and s.servico = 'C.INDIRETO'),
  'C.INDIRETO: 50% em novembro e 50% em dezembro, somando 100%');
select pg_temp.confere((select round(sum(v.custo_total * d.pct_custo / 100), 2) = round((select sum(custo_total) from v_plan_servicos where plan_id = (select id from r)), 2)
  from v_plan_servicos v join plan_dist d on d.plan_servico_id = v.id where v.plan_id = (select id from r)), 'o custo distribuído nos meses fecha com o custo total dos serviços do plano');

-- o que o engenheiro distribuiu à mão não é sobrescrito
update plan_dist set pct_custo = 30, pct_fat = 30 where mes = 11 and plan_servico_id = (select id from plan_servicos where plan_id = (select id from r) and servico = 'C.INDIRETO');
update plan_dist set pct_custo = 70, pct_fat = 70 where mes = 12 and plan_servico_id = (select id from plan_servicos where plan_id = (select id from r) and servico = 'C.INDIRETO');
select pg_temp.confere(plan_distribuir((select id from r)) = 1, 'ao redistribuir, só o serviço com prazo é recalculado');
select pg_temp.confere((select string_agg(mes || ':' || pct_custo, ' ' order by mes) = '11:30 12:70' from plan_dist d join plan_servicos s on s.id = d.plan_servico_id where s.plan_id = (select id from r) and s.servico = 'C.INDIRETO'),
  'a distribuição manual do indireto (30% e 70%) é preservada');

-- acima de 100% não segue
update plan_dist set pct_custo = 80 where mes = 12 and plan_servico_id = (select id from plan_servicos where plan_id = (select id from r) and servico = 'C.INDIRETO');
select pg_temp.deve_falhar('select plan_transicao((select id from r), ''enviar'')', 'enviar plano com distribuição acima de 100%', 'acima de 100%');
update plan_dist set pct_custo = 70 where mes = 12 and plan_servico_id = (select id from plan_servicos where plan_id = (select id from r) and servico = 'C.INDIRETO');

-- completo, segue; abaixo de 100% (resto para o ano seguinte) também segue
select pg_temp.confere(plan_transicao((select id from r), 'enviar') = 'enviado', 'com a distribuição completa o plano é enviado');
select pg_temp.como('d');
select pg_temp.confere(plan_transicao((select id from r), 'devolver') = 'rascunho', 'o diretor devolve para rascunho');
select pg_temp.como('e');
update plan_dist set pct_custo = 20, pct_fat = 20 where mes = 12 and plan_servico_id = (select id from plan_servicos where plan_id = (select id from r) and servico = 'SER.PAV');
select pg_temp.confere(plan_transicao((select id from r), 'enviar') = 'enviado', 'distribuição abaixo de 100% (o resto fica para o ano seguinte) continua aceita');

-- plano só com serviço sem dias: o indireto vai para o mês de início do plano
select pg_temp.como('d');
select pg_temp.confere(plan_transicao((select id from r), 'devolver') = 'rascunho', 'devolvido de novo');
select pg_temp.como('e');
delete from plan_dist where plan_servico_id in (select id from plan_servicos where plan_id = (select id from r));
update plan_servicos set quantidade = 0, producao_dia = 0, faturamento = 0 where plan_id = (select id from r) and servico = 'SER.PAV';
delete from plan_recursos where plan_servico_id = (select id from plan_servicos where plan_id = (select id from r) and servico = 'SER.PAV');
update planejamentos set mes_inicio = 9 where id = (select id from r);
select pg_temp.confere(plan_distribuir((select id from r)) = 1, 'sem serviço com prazo, só o indireto é distribuído');
select pg_temp.confere((select string_agg(mes || ':' || pct_custo, ' ' order by mes) = '9:100' from plan_dist d join plan_servicos s on s.id = d.plan_servico_id where s.plan_id = (select id from r) and s.servico = 'C.INDIRETO'),
  'e fica 100% no mês de início do plano (setembro)');

-- só engenheiro e diretor distribuem; execução negada ao anônimo
reset role; select set_config('request.jwt.claim.sub','',false);
select pg_temp.confere(not has_function_privilege('anon', 'plan_distribuir(uuid)', 'execute') and not has_function_privilege('anon', 'plan_transicao(uuid,text)', 'execute'), 'anônimo não executa as funções do planejamento');
select 'TODOS OS TESTES PASSARAM' as resultado;
