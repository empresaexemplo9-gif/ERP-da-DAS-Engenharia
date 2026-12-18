-- Teste de aceite: DGP na próxima folha e folha de ponto em papel conferida (DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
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
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras where codigo = 'DEMO-001'));
reset role; select set_config('request.jwt.claim.sub','',false);
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
delete from ponto_dias where data >= '2026-12-05';
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-000000000003','financeiro','Fin Teste', '{}');
reset role; insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000003','fin@teste') on conflict do nothing;
select pg_temp.como('2');
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, quantidade, motivo, anexo_path, forma) select '33333333-3333-3333-3333-333333333333', obra_id, id, '2026-11-01', 'he50', 2, '2 h não digitadas', 'x/dgp/ponto.pdf', 'proxima_folha' from ids where chapa = 'EX-01';
select pg_temp.como('e'); select dgp_transicao('33333333-3333-3333-3333-333333333333', 'aprovar');
select pg_temp.como('1'); select dgp_transicao('33333333-3333-3333-3333-333333333333', 'programar');
select pg_temp.confere((select valor_calculado = 34.44 and folha_competencia is not null and status = 'programado' from dgp), 'DGP na próxima folha: R$ 34,44 (com DSR) programados para a folha em aberto');
select pg_temp.confere((select count(*) = 1 and bool_and(tipo = 'he50' and subtipo = 'DGP' and quantidade = 2 and competencia = (select folha_competencia from dgp)) from ponto_extras where memoria like 'DGP %'), 'vira hora extra complementar da folha (com DSR)');
reset role;
select pg_temp.confere((select sum(valor) filter (where data = '2026-11-30' and cc in ('CC0031','CC0001')) = 34.44 and sum(valor) filter (where data = '2026-11-30' and cc in ('CC0032','CC0002')) > 0 from lancamentos_custo where ref like 'DGP %'), 'custo e encargos entram no mês em que o erro ocorreu');
select pg_temp.confere((select sum(valor) = 0 and count(*) = 4 from lancamentos_custo where ref like 'DGP %'), 'estorno no mês da folha que paga: o custo não é contado duas vezes');
select pg_temp.confere((select encargos_calculado > 0 from dgp), 'DGP guarda os encargos calculados');
select pg_temp.como('1'); select pg_temp.confere((select count(*) = 0 from fin_titulos() where origem = 'dgp'), 'sem título avulso a pagar');
-- folha de ponto em papel
select pg_temp.como('2');
insert into ponto_folhas (id, obra_id, data, path) select '44444444-0000-0000-0000-000000000001', id, '2026-12-03', 'x/ponto/0312.jpg' from o;
select pg_temp.deve_falhar('select ponto_folha_conferir(''44444444-0000-0000-0000-000000000001'')', 'ADM da obra conferir a própria folha');
select pg_temp.como('1'); select ponto_folha_conferir('44444444-0000-0000-0000-000000000001', 'EX-02 saiu às 17h no papel e 16h no sistema');
reset role;
select pg_temp.confere((select conferido_por = 'DP Teste' and divergencia like 'EX-02%' from ponto_folhas) and (select count(*) = 1 from notificacoes where titulo like 'Divergência na folha de ponto%'), 'DP confere, registra a divergência e a obra é avisada');
select pg_temp.como('2'); delete from ponto_folhas; select pg_temp.confere((select count(*) = 1 from ponto_folhas), 'folha já conferida não pode ser apagada pela obra');
\echo ACEITE DGP NA FOLHA E FOLHA DE PONTO: TODOS OS TESTES PASSARAM
