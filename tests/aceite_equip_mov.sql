\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000003','fin@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste');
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
insert into obras (id, codigo, nome) values ('0b0a0000-0000-0000-0000-000000000002', 'DEMO-002', 'Segunda obra fictícia');
select pg_temp.como('d'); select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras where codigo = 'DEMO-001'));
select pg_temp.como('a');
select pg_temp.deve_falhar('select equip_mover((select id from equipamentos where codigo = ''EQ-DEMO''), ''0b0a0000-0000-0000-0000-000000000002'', null, 5000, ''2026-12-20'')', 'mover para obra a que o usuário não tem acesso');
select pg_temp.como('d');
select pg_temp.deve_falhar('select equip_mover((select id from equipamentos where codigo = ''EQ-DEMO''), ''0b0a0000-0000-0000-0000-000000000002'', null, null, ''2026-12-20'')', 'mover sem informar o medidor');
select pg_temp.deve_falhar('select equip_mover((select id from equipamentos where codigo = ''EQ-DEMO''), ''0b0a0000-0000-0000-0000-000000000002'', ''SER.PAV'', 5000, ''2026-12-20'')', 'sair da obra sem o checklist de saída');
reset role; set session_replication_role = replica;
insert into chk (obra_id, equipamento_id, tipo, data_hora, medidor, status) select obra_id, id, 'saida', now(), 5000, 'finalizado' from equipamentos where codigo = 'EQ-DEMO';
set session_replication_role = origin; select pg_temp.como('d');
select pg_temp.deve_falhar('insert into equip_apontamentos (obra_id, equipamento_id, data, servico, medidor_ini, medidor_fim, horas_trab) select obra_id, id, current_date, ''SER.PAV'', 5000, 5008, 8 from equipamentos where codigo = ''EQ-DEMO''', 'apontar leitura acima da do checklist de saída');
select equip_mover((select id from equipamentos where codigo = 'EQ-DEMO'), '0b0a0000-0000-0000-0000-000000000002', 'SER.PAV', 5000, '2026-12-20', 'Transferência entre obras');
select pg_temp.confere((select obra_id = '0b0a0000-0000-0000-0000-000000000002' from equipamentos where codigo = 'EQ-DEMO')
  and (select count(*) = 1 and bool_and(de = '2026-12-20' and medidor = 5000 and obs = 'Transferência entre obras') from equip_alocacoes where ate is null and equipamento_id = (select id from equipamentos where codigo = 'EQ-DEMO'))
  and (select count(*) >= 1 from equip_alocacoes where ate = '2026-12-20' and obra_id <> '0b0a0000-0000-0000-0000-000000000002'), 'movimentação com data e medidor; a alocação anterior é encerrada no histórico');
select pg_temp.deve_falhar('select equip_mover((select id from equipamentos where codigo = ''EQ-DEMO''), null, null, 4000, ''2026-12-28'')', 'medidor menor que o da movimentação anterior');
select equip_mover((select id from equipamentos where codigo = 'EQ-DEMO'), null, null, 5200, '2026-12-28');
select pg_temp.confere((select obra_id is null and situacao = 'a_disposicao' from equipamentos where codigo = 'EQ-DEMO'), 'saída da obra: equipamento fica à disposição, sem obra');
\echo ACEITE MOVIMENTAÇÃO DE EQUIPAMENTO: TODOS OS TESTES PASSARAM
