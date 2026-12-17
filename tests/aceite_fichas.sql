-- Teste de aceite das fichas do apontador sobre a obra fictícia DEMO-001.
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
select pg_temp.como('c');
insert into fichas (id, obra_id, tipo, data, servico, item_id, frente, cabecalho)
  select '77777777-7777-7777-7777-777777777777', o.id, 'viagens', '2026-12-10', 'SER.PAV', i.id, 'Frente A', '{"capacidade":16.38,"dmt":4.6}' from obras o, contrato_itens i;
select pg_temp.deve_falhar('select ficha_conferir(''77777777-7777-7777-7777-777777777777'', 196.56, ''m³'')', 'conferir ficha sem nenhuma linha');
insert into ficha_linhas (ficha_id, ordem, dados) select '77777777-7777-7777-7777-777777777777', g, jsonb_build_object('saida', '07:10', 'chegada', '07:32', 'material', 'Cascalho', 'estaca', 119 + g) from generate_series(1, 12) g;
select pg_temp.deve_falhar('update fichas set conferida = true', 'marcar conferida direto na tabela');
select ficha_conferir('77777777-7777-7777-7777-777777777777', 196.56, 'm³');
select pg_temp.confere((select conferida and conferida_por = 'Controller Teste' and producao_id is not null from fichas), 'ficha conferida registra quem conferiu');
select pg_temp.confere((select p.quantidade = 196.56 and p.unidade = 'm³' and p.data = '2026-12-10' and p.frente = 'Frente A' and not p.conferido from producao p join fichas f on f.producao_id = p.id), 'conferir a ficha lança a quantidade do dia na produção, ainda sem a conferência do engenheiro');
select pg_temp.deve_falhar('update producao set conferido = true', 'controller marcar a produção como conferida');
select pg_temp.deve_falhar('update producao set mes_previsto_medicao = ''2027-01-01''', 'controller informar o mês previsto de medição');
select pg_temp.como('d'); update producao set conferido = true, mes_previsto_medicao = '2027-01-01' where id = (select producao_id from fichas where id = '77777777-7777-7777-7777-777777777777');
select pg_temp.confere((select conferido_por is not null and conferido_em is not null from producao where conferido order by conferido_em desc nulls last limit 1), 'a conferência do engenheiro ou do diretor fica registrada com nome e hora');
select pg_temp.como('c');
select pg_temp.deve_falhar('update ficha_linhas set dados = ''{}''', 'alterar linha de ficha conferida');
select pg_temp.deve_falhar('delete from fichas', 'excluir ficha conferida');
select ficha_reabrir('77777777-7777-7777-7777-777777777777');
select pg_temp.confere((select not conferida and producao_id is null from fichas) and (select count(*) = 0 from producao where data = '2026-12-10'), 'reabrir a conferência retira o lançamento da produção');
update ficha_linhas set dados = dados || '{"material":"Brita"}' where ordem = 1;
select ficha_conferir('77777777-7777-7777-7777-777777777777', 196.56, 'm³');
select pg_temp.como('a'); select pg_temp.confere((select count(*) = 0 from fichas), 'perfil de equipamentos não vê as fichas de produção');
select pg_temp.como('d'); insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from obras), '2026-12-01', servico, cc, 'Desvio conferido com a produção do mês' from rd_pendencias((select id from obras), '2026-12-01'); select fechar_mes_ciente((select id from obras), '2026-12-01', 'Teste: folha e medição ainda não lançadas');
select pg_temp.como('c');
select pg_temp.deve_falhar('select ficha_reabrir(''77777777-7777-7777-7777-777777777777'')', 'reabrir conferência em mês fechado');
insert into fichas (id, obra_id, tipo, data, servico) select '88888888-8888-8888-8888-888888888888', id, 'usina', '2026-12-11', 'SER.CBUQ' from obras;
insert into ficha_linhas (ficha_id, dados) values ('88888888-8888-8888-8888-888888888888', '{"bruto":42.8,"tara":17.6}');
select pg_temp.deve_falhar('select ficha_conferir(''88888888-8888-8888-8888-888888888888'', 25.2, ''t'')', 'conferir ficha com data em mês fechado');
reset role;
select 'ACEITE FICHAS: TODOS OS TESTES PASSARAM' as resultado;
