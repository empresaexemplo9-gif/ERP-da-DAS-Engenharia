-- Teste de aceite: equipamento pago por hora recebe as horas trabalhadas mais as horas à disposição da obra, até a jornada
-- (planilha-modelo, "Horas pagas"). À disposição do proprietário não paga; a regra pode ser desligada.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
insert into equipamentos (id, codigo, descricao, tipo, propriedade, valor, valor_unidade, obra_id, servico, cc, locador) select 'eeeeeeee-0000-0000-0000-0000000000a1', 'HP-T1', 'Rolo pago por hora', 'rolo', 'alugado', 10, 'hora', id, 'SER.PAV', 'CC0011', 'Locadora de exemplo' from o;
reset role; set session_replication_role = replica;
update equip_alocacoes set de = '2026-12-01' where equipamento_id = 'eeeeeeee-0000-0000-0000-0000000000a1';
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status) select obra_id, id, 'entrada', '2026-12-01 07:00', 0, 'finalizado' from equipamentos where codigo = 'HP-T1';
set session_replication_role = origin;
select pg_temp.como('a');
insert into equip_apontamentos (obra_id, equipamento_id, data, servico, horas_trab, horas_disposicao, disposicao, motivo_parada)
select o.id, 'eeeeeeee-0000-0000-0000-0000000000a1', x.d::date, 'SER.PAV', x.t, x.dp, x.q, x.m from o,
  (values ('2026-12-02', 5, 3, 'obra', 'Chuva à tarde'), ('2026-12-03', 0, 8, 'obra', 'Chuva'), ('2026-12-04', 0, 8, 'proprietario', 'Quebra'), ('2026-12-05', 10, 2, 'obra', 'Falta de frente')) x(d, t, dp, q, m);
select pg_temp.como('d');
select pg_temp.confere(equip_horas_pagas('eeeeeeee-0000-0000-0000-0000000000a1', (select id from o), '2026-12-01', '2026-12-31') = 28, 'sem jornada definida: trabalhadas + à disposição da obra (8 + 8 + 0 + 12 = 28 h); o dia do proprietário não paga');
insert into regras (chave, valor) values ('equip_jornada_h', '8'::jsonb);
select pg_temp.confere(equip_horas_pagas('eeeeeeee-0000-0000-0000-0000000000a1', (select id from o), '2026-12-01', '2026-12-31') = 26, 'com jornada de 8 h: a disposição completa até a jornada e a hora trabalhada nunca é cortada (8 + 8 + 0 + 10 = 26 h)');
insert into regras (chave, obra_id, valor) select 'equip_hora_paga_disposicao', id, 'false'::jsonb from o;
select pg_temp.confere(equip_horas_pagas('eeeeeeee-0000-0000-0000-0000000000a1', (select id from o), '2026-12-01', '2026-12-31') = 15, 'regra desligada na obra: só as horas trabalhadas (15 h)');
delete from regras where chave = 'equip_hora_paga_disposicao';
-- a medição de locação gerada paga as horas pagas, rateadas pelo serviço das horas trabalhadas
select pg_temp.como('a');
select equip_fechar_medicao((select id from o), '2026-12-01');
reset role;
select pg_temp.confere((select sum(valor) = 260 and bool_and(servico = 'SER.PAV') from lancamentos_custo where ref = 'MED-EQ 12/2026' and descricao like 'HP-T1%' and not cancelado), 'a medição de locação custa 26 h × R$ 10,00 = R$ 260,00');
\echo ACEITE EQUIPAMENTO POR HORA (HORAS PAGAS): TODOS OS TESTES PASSARAM
