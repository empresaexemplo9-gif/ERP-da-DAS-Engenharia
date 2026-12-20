-- Pontos menores que ficaram da revisão 4.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. Inventário e saídas com data passada: a conta é feita com o saldo NA DATA do movimento (antes: sempre o saldo de hoje);
--    a saída retroativa também não pode deixar o saldo de hoje negativo; data futura não é aceita.
create function est_saldo_em(p_dep uuid, p_ins uuid, p_ate date) returns numeric language sql stable set search_path = public as $$
  select coalesce((select sum(quantidade) from v_estoque_mov where deposito_id = p_dep and insumo_id = p_ins and data <= p_ate), 0)
$$;
revoke all on function est_saldo_em(uuid, uuid, date) from public, anon;
grant execute on function est_saldo_em(uuid, uuid, date) to authenticated;

select pg_temp._troca('est_movimentar(text, uuid, uuid, numeric, text, uuid, date)'::regprocedure,
  'saldo := est_saldo(p_dep, p_ins);',
  'if p_data is null or p_data > hoje_br() then raise exception ''A data do movimento não pode ser futura.''; end if;
  saldo := est_saldo_em(p_dep, p_ins, p_data);');
select pg_temp._troca('est_movimentar(text, uuid, uuid, numeric, text, uuid, date)'::regprocedure,
  '''Contagem de '' || p_qtd || '' (sistema '' || saldo || ''): '' || p_obs',
  '''Contagem de '' || p_qtd || '' (sistema '' || saldo || case when p_data < hoje_br() then '' em '' || to_char(p_data, ''DD/MM/YYYY'') else '''' end || ''): '' || p_obs');
select pg_temp._troca('est_movimentar(text, uuid, uuid, numeric, text, uuid, date)'::regprocedure,
  'if p_qtd > saldo then raise exception ''Saldo insuficiente no depósito: há % e a saída é de %.'', saldo, p_qtd; end if;',
  'if p_qtd > saldo then raise exception ''Saldo insuficiente no depósito%: há % e a saída é de %.'', case when p_data < hoje_br() then '' em '' || to_char(p_data, ''DD/MM/YYYY'') else '''' end, saldo, p_qtd; end if;
  if p_qtd > est_saldo(p_dep, p_ins) then raise exception ''Esta saída com data passada deixaria o saldo de hoje negativo: há % hoje e a saída é de %.'', est_saldo(p_dep, p_ins), p_qtd; end if;');

-- 2. Mês reaberto deixa de ser "realizado" nos rascunhos de projeção: volta a ser editável (os valores do fechamento ficam como ponto de partida)
--    e, ao fechar de novo, recebe o realizado novo.
select pg_temp._troca('reabrir_mes(uuid, date, text)'::regprocedure,
  'if not found then raise exception ''Mês não está fechado.''; end if;',
  'if not found then raise exception ''Mês não está fechado.''; end if;
  perform set_config(''app.rpc'', ''1'', true);
  update projecao_meses pm set realizado = false from projecoes pj
   where pj.id = pm.projecao_id and pj.obra_id = p_obra and pj.status = ''rascunho'' and pj.ano = extract(year from p_comp)::int and pm.mes = extract(month from p_comp)::int and pm.realizado;
  perform set_config(''app.rpc'', '''', true);');

-- 3. Regra "custo da compra desde o lançamento": não muda enquanto houver compra em rascunho em mês fechado nas obras atingidas
--    (ligar ou desligar a regra mudaria o custo de um mês já fechado).
create function fn_regra_compra_mes_fechado() returns trigger language plpgsql security definer set search_path = public as $$
declare r regras := coalesce(new, old); n int; ex text;
begin
  if r.chave <> 'custo_compra_desde_lancamento' then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' and new.valor is not distinct from old.valor and new.obra_id is not distinct from old.obra_id then return new; end if;
  select count(*), min(o.codigo || ' ' || to_char(coalesce(c.competencia, c.data_emissao), 'MM/YYYY')) into n, ex
  from compras c join obras o on o.id = c.obra_id
  where c.status = 'rascunho' and mes_fechado(c.obra_id, coalesce(c.competencia, c.data_emissao))
    and (r.obra_id = c.obra_id or (r.obra_id is null and not exists (select 1 from regras x where x.chave = r.chave and x.obra_id = c.obra_id)));
  if n > 0 then
    raise exception 'Há % compra(s) em rascunho em mês já fechado (ex.: %). Mudar esta regra alteraria o custo desse mês: envie ou cancele esses rascunhos, mude o mês de custo deles, ou reabra o mês antes.', n, ex; end if;
  return coalesce(new, old);
end $$;
revoke all on function fn_regra_compra_mes_fechado() from public, anon, authenticated;
create trigger trg_compra_mes_fechado before insert or update or delete on regras for each row execute function fn_regra_compra_mes_fechado();

-- 4. Checklist de saída finalizado sem a movimentação: o equipamento continua alocado na obra. Lista para a tela cobrar a movimentação.
create function equip_saidas_pendentes(p_obra uuid) returns table(equipamento_id uuid, codigo text, descricao text, chk_id uuid, saida timestamptz, medidor numeric)
language sql stable set search_path = public as $$
  select e.id, e.codigo, e.descricao, s.id, s.data_hora, s.medidor
  from equipamentos e
  join lateral (select c.id, c.data_hora, c.medidor from chk c where c.equipamento_id = e.id and c.obra_id = e.obra_id and c.tipo = 'saida' and c.status = 'finalizado' order by c.data_hora desc limit 1) s on true
  where e.obra_id = p_obra
    and not exists (select 1 from chk c2 where c2.equipamento_id = e.id and c2.obra_id = e.obra_id and c2.tipo = 'entrada' and c2.status = 'finalizado' and c2.data_hora > s.data_hora)
    and (s.data_hora at time zone 'America/Sao_Paulo')::date >= coalesce((select max(a.de) from equip_alocacoes a where a.equipamento_id = e.id and a.ate is null), '-infinity'::date)
  order by s.data_hora
$$;
revoke all on function equip_saidas_pendentes(uuid) from public, anon;
grant execute on function equip_saidas_pendentes(uuid) to authenticated;
