-- EAR · Projeção pelo saldo do contrato: cada projeção guarda o saldo a medir de cada item (quantidade e preço reajustado com deságio)
-- e a distribuição desse saldo pelos meses em aberto; o faturamento dos meses futuros pode ser recalculado a partir daí

create table projecao_itens (
  projecao_id uuid not null references projecoes(id) on delete cascade,
  item_id uuid not null references contrato_itens(id),
  saldo_qtd numeric not null, preco numeric not null, valor numeric not null,
  pct numeric[] not null default array_fill(0::numeric, array[12]) check (array_length(pct, 1) = 12),
  primary key (projecao_id, item_id)
);
alter table projecao_itens enable row level security;
revoke all on projecao_itens from anon; grant select on projecao_itens to authenticated;
create policy sel on projecao_itens for select to authenticated using (exists (select 1 from projecoes p where p.id = projecao_id));
create trigger trg_audit after insert or update or delete on projecao_itens for each row execute function fn_audit();

-- monta os itens da projeção com o saldo de hoje; a distribuição inicial repete a da projeção anterior ou segue o planejamento nos meses em aberto
create function projecao_itens_gerar(p_proj uuid) returns int
language plpgsql security definer set search_path = public as $$
declare pj projecoes; o obras; ant uuid; pl uuid; n int := 0; i record; v_pct numeric[]; v_soma numeric; m int;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pj.status <> 'rascunho' then raise exception 'Só o rascunho pode ser alterado.'; end if;
  select * into o from obras where id = pj.obra_id;
  select id into ant from projecoes where obra_id = pj.obra_id and ano = pj.ano and status = 'salva' order by numero desc limit 1;
  select id into pl from planejamentos where obra_id = pj.obra_id and ano = pj.ano and status = 'aprovado' order by versao desc limit 1;
  delete from projecao_itens where projecao_id = p_proj;
  for i in select s.item_id, s.servico, s.saldo_a_medir q, round(round(s.preco_unit * reajuste_fator(pj.obra_id, ci.grupo_reajuste, make_date(pj.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2) pr
           from v_saldo_itens s join contrato_itens ci on ci.id = s.item_id where s.obra_id = pj.obra_id and s.saldo_a_medir > 0 loop
    select pct into v_pct from projecao_itens where projecao_id = ant and item_id = i.item_id;
    if v_pct is null then
      v_pct := array(select case when mes_fechado(pj.obra_id, make_date(pj.ano, g, 1)) then 0
                     else coalesce((select d.pct_fat from plan_dist d join plan_servicos ps on ps.id = d.plan_servico_id where ps.plan_id = pl and ps.servico = i.servico and d.mes = g limit 1), 0) end
                     from generate_series(1, 12) g order by g);
    else
      for m in 1..12 loop if mes_fechado(pj.obra_id, make_date(pj.ano, m, 1)) then v_pct[m] := 0; end if; end loop;
    end if;
    select coalesce(sum(x), 0) into v_soma from unnest(v_pct) x;
    if v_soma > 100 then v_pct := array(select round(x * 100 / v_soma, 2) from unnest(v_pct) with ordinality u(x, k) order by k); end if;
    insert into projecao_itens values (p_proj, i.item_id, i.q, i.pr, trunc(i.q * i.pr, 2), v_pct);
    n := n + 1;
  end loop;
  return n;
end $$;

create function projecao_item_dist(p_proj uuid, p_item uuid, p_pct numeric[]) returns void
language plpgsql security definer set search_path = public as $$
declare pj projecoes; m int;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pj.status <> 'rascunho' then raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
  if array_length(p_pct, 1) is distinct from 12 or exists (select 1 from unnest(p_pct) x where x is null or x < 0) then raise exception 'Informe os 12 percentuais (zero ou mais).'; end if;
  if (select sum(x) from unnest(p_pct) x) > 100.005 then raise exception 'A distribuição do saldo passa de 100%%.'; end if;
  for m in 1..12 loop
    if p_pct[m] > 0 and mes_fechado(pj.obra_id, make_date(pj.ano, m, 1)) then raise exception 'O mês % já está fechado: não recebe saldo a medir.', m; end if;
  end loop;
  update projecao_itens set pct = p_pct where projecao_id = p_proj and item_id = p_item;
  if not found then raise exception 'Item não está nesta projeção.'; end if;
end $$;

-- faturamento dos meses em aberto = saldo de cada item × percentual do mês
create function projecao_aplicar_saldo(p_proj uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare pj projecoes; tot numeric;
begin
  select * into pj from projecoes where id = p_proj;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pj.status <> 'rascunho' then raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
  if not exists (select 1 from projecao_itens where projecao_id = p_proj) then raise exception 'Esta projeção não tem itens de saldo. Gere os itens primeiro.'; end if;
  perform set_config('app.rpc', '1', true);
  update projecao_meses pm set faturamento = coalesce((select round(sum(i.valor * i.pct[pm.mes] / 100), 2) from projecao_itens i where i.projecao_id = p_proj), 0)
  where pm.projecao_id = p_proj and not pm.realizado;
  perform set_config('app.rpc', '', true);
  select sum(faturamento) into tot from projecao_meses where projecao_id = p_proj and not realizado;
  return tot;
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('projecao_nova(uuid, integer)', '  perform set_config(''app.rpc'', '''', true);
  return nid;', '  perform set_config(''app.rpc'', '''', true);
  perform projecao_itens_gerar(nid);
  return nid;');
revoke execute on function projecao_itens_gerar(uuid), projecao_item_dist(uuid, uuid, numeric[]), projecao_aplicar_saldo(uuid) from public, anon;
grant execute on function projecao_itens_gerar(uuid), projecao_item_dist(uuid, uuid, numeric[]), projecao_aplicar_saldo(uuid) to authenticated;
