-- Planejamento: setor do custo indireto, dados do equipamento na linha de recurso (consumo, garantia, forma de locação),
-- horas extras previstas por pessoa e faturamento pela quantidade planejada.

alter table plan_recursos
  add column setor text,
  add column consumo_lh numeric check (consumo_lh is null or consumo_lh >= 0),
  add column garantia_h numeric check (garantia_h is null or garantia_h >= 0),
  add column locacao text check (locacao in ('hora','dia','mes')),
  add column he_dia numeric check (he_dia is null or he_dia >= 0);

-- faturamento do plano: pelo saldo a medir do contrato (padrão) ou pela quantidade planejada do serviço
drop function plan_faturamento(uuid);
create function plan_faturamento(p_plan uuid, p_base text default 'saldo') returns numeric
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; o obras; tot numeric := 0; s record; v numeric; n int; pr numeric; un text;
begin
  select * into pl from planejamentos where id = p_plan;
  if not found or not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão.'; end if;
  if pl.status <> 'rascunho' then raise exception 'Só o rascunho pode ser alterado.'; end if;
  if p_base not in ('saldo','plano') then raise exception 'Base inválida.'; end if;
  select * into o from obras where id = pl.obra_id;
  for s in select * from plan_servicos where plan_id = p_plan loop
    select coalesce(sum(trunc(i.saldo_a_medir * round(round(i.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2), 2)), 0) into v
    from v_saldo_itens i join contrato_itens ci on ci.id = i.item_id where i.obra_id = pl.obra_id and i.servico = s.servico and i.saldo_a_medir > 0;
    if p_base = 'plano' then
      -- serviço com um único item do contrato na mesma unidade: quantidade planejada × preço reajustado; nos demais vale o saldo
      select count(*), max(round(round(ci.preco_unit * reajuste_fator(pl.obra_id, ci.grupo_reajuste, make_date(pl.ano, 1, 1)), 2) * (1 - o.desagio_pct / 100), 2)), max(lower(ci.unidade))
        into n, pr, un from contrato_itens ci where ci.obra_id = pl.obra_id and ci.servico = s.servico;
      if n = 1 and un = lower(s.unidade) then v := trunc(s.quantidade * pr, 2); end if;
    end if;
    update plan_servicos set faturamento = v where id = s.id;
    tot := tot + v;
  end loop;
  return tot;
end $$;
revoke execute on function plan_faturamento(uuid, text) from public, anon;
grant execute on function plan_faturamento(uuid, text) to authenticated;

-- as cópias de plano levam os campos novos
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca(f::regprocedure,
  'insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      values (nsid, r.cc, r.tipo, r.descricao, r.base, r.quantidade, r.coef, r.preco, r.meses) returning id into nrid;',
  'insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, setor, consumo_lh, garantia_h, locacao, he_dia)
      values (nsid, r.cc, r.tipo, r.descricao, r.base, r.quantidade, r.coef, r.preco, r.meses, r.setor, r.consumo_lh, r.garantia_h, r.locacao, r.he_dia) returning id into nrid;')
from (values ('plan_duplicar(uuid, text)'), ('plan_do_saldo(uuid, integer)')) x(f);
