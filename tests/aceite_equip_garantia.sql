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
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000a','campo@teste') on conflict do nothing;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc) select 'GAR-T1', 'Escavadeira com garantia', 'escavadeira', 'alugado', 10, 'hora', 100, id, 'SER.PAV', 'CC0011' from o;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id, servico, cc) select 'MES-T1', 'Caminhão próprio mensal', 'caminhao', 'proprio', 3100, 'mes', id, 'SER.PAV', 'CC0011' from o;
insert into equipamentos (codigo, descricao, tipo, propriedade, valor, valor_unidade, garantia_horas, obra_id, servico, cc) select 'GAR-T2', 'Rolo com garantia e horas', 'rolo', 'alugado', 10, 'hora', 100, id, 'SER.PAV', 'CC0011' from o;
reset role; set session_replication_role = replica;
update equip_alocacoes set de = '2026-12-01' where equipamento_id in (select id from equipamentos where codigo in ('GAR-T1','GAR-T2'));
update equip_alocacoes set de = '2026-12-17' where equipamento_id = (select id from equipamentos where codigo = 'MES-T1');
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status) select obra_id, id, 'entrada', '2026-12-01 07:00', 0, 'finalizado' from equipamentos where codigo = 'GAR-T2';
set session_replication_role = origin;
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-02', 'SER.PAV', 30 from equipamentos where codigo = 'GAR-T2';
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab) select obra_id, id, '2026-12-03', 'SER.TERRA', 10 from equipamentos where codigo = 'GAR-T2';
select equip_fechar_medicao((select id from o), '2026-12-01');
reset role;
select pg_temp.confere((select count(*) = 1 and sum(valor) = 1000 and bool_and(servico = 'SER.PAV' and descricao like '%garantia mínima%') from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'GAR-T1%'), 'equipamento sem hora no mês paga a garantia mínima, no serviço onde está alocado');
select pg_temp.confere((select count(*) = 2 and sum(valor) = 1000 and sum(valor) filter (where servico = 'SER.PAV') = 750 from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'GAR-T2%'), 'com horas abaixo da garantia paga a garantia, rateada pelas horas de cada serviço');
select pg_temp.confere((select count(*) = 1 and sum(valor) = round(round(15::numeric / 31, 4) * 3100, 2) from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'MES-T1%'), 'equipamento próprio mensal: proporcional aos 15 dias na obra, mesmo sem hora');
select 'ACEITE GARANTIA E MENSAL DE EQUIPAMENTO: TODOS OS TESTES PASSARAM' as resultado;
