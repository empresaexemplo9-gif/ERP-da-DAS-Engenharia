-- Teste de aceite: extrato do cartão combustível × diesel apontado (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000a','campo@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000a','adm_equip','Campo Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
update equipamentos set placa = 'abc-1d23' where codigo = 'EQ-DEMO';
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
create temp table arq (j jsonb); grant select on arq to authenticated;
insert into arq values ('[
 {"data":"2026-11-03","hora":"07:10","placa":"ABC1D23","litros":110,"valor":660,"medidor":1200,"posto":"Posto de exemplo","produto":"Diesel S10","motorista":"","cupom":"901","chave":"c:901"},
 {"data":"2026-11-04","hora":"07:15","placa":"EQ-DEMO","litros":100,"valor":600,"medidor":null,"posto":"Posto de exemplo","produto":"Diesel S10","motorista":"","cupom":"902","chave":"c:902"},
 {"data":"2026-11-05","hora":"","placa":"zzz-9z99","litros":50,"valor":300,"medidor":null,"posto":"","produto":"","motorista":"","cupom":"","chave":"2026-11-05||ZZZ9Z99|50|300"}]');

select pg_temp.como('c'); select pg_temp.deve_falhar('select comb_importar((select id from o), ''extrato.csv'', (select j from arq))', 'controller importar extrato');
select pg_temp.como('1'); select pg_temp.deve_falhar('select comb_importar((select id from o), ''extrato.csv'', (select j from arq))', 'DP importar extrato');
select pg_temp.como('a');
select pg_temp.confere(comb_importar((select id from o), 'extrato.csv', (select j from arq)) = '{"novas": 3, "repetidas": 0, "sem_equipamento": 1}', 'importa 3 transações; 1 com placa não reconhecida');
select pg_temp.confere((select count(*) = 2 from comb_cartao where equipamento_id = (select id from equipamentos where codigo = 'EQ-DEMO')), 'equipamento reconhecido pela placa (com ou sem traço) e pelo código de frota');
select pg_temp.confere(comb_importar((select id from o), 'extrato.csv', (select j from arq)) = '{"novas": 0, "repetidas": 3, "sem_equipamento": 0}', 'importar o mesmo arquivo de novo não duplica');
select pg_temp.confere((select litros_cartao = 210 and valor_cartao = 1260 and litros_apontados = 300 and diferenca = -90 and preco_medio = 6 and transacoes = 2
  from comb_conferencia((select id from o), '2026-11-03', '2026-11-05') where equipamento like 'EQ-DEMO%'), 'cartão 210 L × apontado 300 L: diferença de −90 L, preço médio R$ 6,00');
select pg_temp.confere((select litros_cartao = 50 and litros_apontados = 0 from comb_conferencia((select id from o), '2026-11-03', '2026-11-05') where equipamento_id is null), 'placa não reconhecida aparece em linha separada');
update comb_cartao set equipamento_id = (select id from equipamentos where codigo = 'EQ-DEMO') where placa = 'ZZZ9Z99';
select pg_temp.confere((select litros_cartao = 260 and diferenca = -40 from comb_conferencia((select id from o), '2026-11-03', '2026-11-05') where equipamento like 'EQ-DEMO%'), 'transação atribuída à mão entra na conta do equipamento');
select pg_temp.deve_falhar('select comb_importar((select id from o), ''x.csv'', ''[{"data":"2026-11-06","placa":"ABC1D23","litros":0,"valor":0,"chave":"k"}]'')', 'transação com litros zerados');
-- transação do cartão lançada no apontamento do equipamento
select pg_temp.como('a');
create temp table tx as select id, litros from comb_cartao where equipamento_id is not null order by data limit 1; grant select on tx to authenticated;
create temp table lt as select coalesce(sum(litros), 0) l from equip_apontamentos; grant select on lt to authenticated;
select comb_para_apontamento((select id from tx));
select pg_temp.confere((select apontamento_id is not null and servico is not null from comb_cartao where id = (select id from tx)) and (select sum(litros) from equip_apontamentos) = (select l from lt) + (select litros from tx)
  and (select count(*) = 1 from equip_apontamentos where abast_origem = 'cartao' and obs like 'Cartão combustível%'), 'transação do cartão vira abastecimento no apontamento, com o serviço do equipamento');
select pg_temp.deve_falhar('select comb_para_apontamento((select id from tx))', 'lançar a mesma transação duas vezes');
reset role; set session_replication_role = replica; delete from equip_apontamentos where abast_origem = 'cartao' and obs like 'Cartão combustível%'; update comb_cartao set apontamento_id = null; set session_replication_role = origin;
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 1 from comb_conferencia((select id from o), '2026-11-01', '2026-11-30')), 'controller consulta a conferência');
update comb_cartao set litros = 1;
select pg_temp.confere((select sum(litros) = 260 from comb_cartao), 'controller não altera as transações');
select pg_temp.como('1'); select pg_temp.confere((select count(*) = 0 from comb_conferencia((select id from o), '2026-11-01', '2026-11-30')) and (select count(*) = 0 from comb_cartao), 'DP não enxerga o extrato');
\echo ACEITE CARTÃO COMBUSTÍVEL: TODOS OS TESTES PASSARAM
