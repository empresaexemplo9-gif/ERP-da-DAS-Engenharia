-- ERP DAS Engenharia · estoque físico de materiais (seção 7.4)
-- O material vira custo na compra; o estoque é só de QUANTIDADES, para controlar o que existe na obra e o consumo.
-- Entradas vêm da compra (item de insumo de estoque com depósito de destino) e saídas da produção (material aplicado);
-- aqui ficam só requisições avulsas, transferências entre depósitos e ajustes de inventário.

create table depositos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  nome text not null, tipo text, km numeric, responsavel text,
  ativo boolean not null default true,
  unique (obra_id, nome)
);

alter table insumos add column unidade_consumo text;
alter table insumos add column fator_conversao numeric not null default 1 check (fator_conversao > 0);   -- unidade de compra × fator = unidade de consumo (ex.: densidade)
alter table compra_itens add column deposito_id uuid references depositos(id);
alter table producao add column insumo_id uuid references insumos(id);
alter table producao add column material_qtd numeric check (material_qtd is null or material_qtd > 0);
alter table producao add column deposito_id uuid references depositos(id);

create table est_mov (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  deposito_id uuid not null references depositos(id),
  insumo_id uuid not null references insumos(id),
  data date not null default current_date,
  tipo text not null check (tipo in ('requisicao','transferencia','inventario')),
  quantidade numeric not null check (quantidade <> 0),       -- positivo entra, negativo sai
  par uuid,                                                   -- liga as duas pontas de uma transferência
  obs text,
  por text default meu_nome(), em timestamptz not null default now()
);
create index on est_mov (obra_id, insumo_id, deposito_id);

do $$ declare t text; begin
  foreach t in array array['depositos','est_mov'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;
create policy sel on depositos for select to authenticated using (not eh('pendente','dp') and acesso_obra(obra_id));
create policy esc on depositos for all to authenticated using (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id));
create policy sel on est_mov for select to authenticated using (eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id));   -- gravação só pelas funções

-- todos os movimentos físicos, de todas as origens, na unidade de consumo
create view v_estoque_mov with (security_invoker = true) as
select c.obra_id, i.deposito_id, i.insumo_id, c.data_emissao data, 'compra'::text origem, round(i.quantidade * s.fator_conversao, 4) quantidade,
       c.tipo_doc || ' ' || c.numero documento, c.criado_por_nome por
from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
where i.deposito_id is not null and c.status not in ('rascunho','cancelada')
union all
select p.obra_id, p.deposito_id, p.insumo_id, p.data, 'producao', -p.material_qtd, p.servico || coalesce(' · ' || p.frente, ''), null
from producao p where p.deposito_id is not null and p.insumo_id is not null and p.material_qtd is not null
union all
select m.obra_id, m.deposito_id, m.insumo_id, m.data, m.tipo, m.quantidade, m.obs, m.por from est_mov m;

create view v_estoque_saldo with (security_invoker = true) as
select obra_id, deposito_id, insumo_id, sum(quantidade) saldo, max(data) ultimo from v_estoque_mov group by 1, 2, 3;

create function est_saldo(p_dep uuid, p_ins uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select sum(quantidade) from v_estoque_mov where deposito_id = p_dep and insumo_id = p_ins), 0)
$$;

-- requisição avulsa (saída), transferência entre depósitos da mesma obra e inventário (grava a diferença para a contagem)
create function est_movimentar(p_tipo text, p_dep uuid, p_ins uuid, p_qtd numeric, p_obs text, p_dep_destino uuid default null, p_data date default current_date) returns numeric
language plpgsql security definer set search_path = public as $$
declare d depositos; saldo numeric; v_par uuid := gen_random_uuid(); dif numeric;
begin
  select * into d from depositos where id = p_dep;
  if not found or not acesso_obra(d.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller','adm','adm_equip') then raise exception 'Depósito não encontrado ou sem permissão.'; end if;
  if not exists (select 1 from insumos where id = p_ins and estoque) then raise exception 'Este insumo não é controlado em estoque físico.'; end if;
  saldo := est_saldo(p_dep, p_ins);
  if p_tipo = 'inventario' then
    if p_qtd is null or p_qtd < 0 then raise exception 'Informe a quantidade contada.'; end if;
    dif := p_qtd - saldo;
    if dif = 0 then return 0; end if;
    if coalesce(trim(p_obs), '') = '' then raise exception 'Justifique a diferença de inventário.'; end if;
    insert into est_mov (obra_id, deposito_id, insumo_id, data, tipo, quantidade, obs) values (d.obra_id, p_dep, p_ins, p_data, 'inventario', dif, 'Contagem de ' || p_qtd || ' (sistema ' || saldo || '): ' || p_obs);
    return dif;
  end if;
  if coalesce(p_qtd, 0) <= 0 then raise exception 'Informe uma quantidade maior que zero.'; end if;
  if p_qtd > saldo then raise exception 'Saldo insuficiente no depósito: há % e a saída é de %.', saldo, p_qtd; end if;
  if p_tipo = 'requisicao' then
    if coalesce(trim(p_obs), '') = '' then raise exception 'Informe para que é a requisição.'; end if;
    insert into est_mov (obra_id, deposito_id, insumo_id, data, tipo, quantidade, obs) values (d.obra_id, p_dep, p_ins, p_data, 'requisicao', -p_qtd, p_obs);
  elsif p_tipo = 'transferencia' then
    if p_dep_destino is null or p_dep_destino = p_dep or not exists (select 1 from depositos where id = p_dep_destino and obra_id = d.obra_id) then
      raise exception 'Escolha um depósito de destino diferente, da mesma obra.'; end if;
    insert into est_mov (obra_id, deposito_id, insumo_id, data, tipo, quantidade, par, obs) values
      (d.obra_id, p_dep, p_ins, p_data, 'transferencia', -p_qtd, v_par, coalesce(p_obs, 'Transferência')), (d.obra_id, p_dep_destino, p_ins, p_data, 'transferencia', p_qtd, v_par, coalesce(p_obs, 'Transferência'));
  else raise exception 'Tipo de movimento inválido.';
  end if;
  return -p_qtd;
end $$;

-- a gravação da compra passa a guardar o depósito de destino de cada item
do $$
declare d text; n text;
begin
  select pg_get_functiondef('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)'::regprocedure) into d;
  n := regexp_replace(d, 'valor_unit, servico, cc\)', 'valor_unit, servico, cc, deposito_id)');
  n := regexp_replace(n, 'x->>''cc''\s+from jsonb_array_elements\(p_itens\) x', 'x->>''cc'', nullif(x->>''deposito_id'', '''')::uuid from jsonb_array_elements(p_itens) x');
  if n = d or n not like '%cc, deposito_id)%' or n not like '%deposito_id'', '''')::uuid%' then raise exception 'compra_gravar não foi atualizada como esperado.'; end if;
  execute n;
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function est_saldo(uuid, uuid), est_movimentar(text, uuid, uuid, numeric, text, uuid, date) to authenticated;
grant select on v_estoque_mov, v_estoque_saldo to authenticated;
revoke all on v_estoque_mov, v_estoque_saldo from anon;

-- demonstração: um depósito e o material fictício já comprado entra nele (80 un compradas, nenhuma aplicada ainda)
do $$ declare o uuid; dep uuid; begin
  select id into o from obras where codigo = 'DEMO-001'; if o is null then return; end if;
  insert into depositos (obra_id, nome, tipo) values (o, 'Pátio demonstrativo', 'Pátio') returning id into dep;
  update compra_itens set deposito_id = dep where insumo_id = (select id from insumos where codigo = 'MAT-DEMO');
end $$;
