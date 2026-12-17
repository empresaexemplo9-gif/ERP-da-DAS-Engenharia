-- Projeção: o que já foi executado e ainda não medido entra só como faturamento (o custo já ocorreu e está no realizado).
alter table projecao_itens add column qtd_exec numeric not null default 0;
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('projecao_itens_gerar(uuid)', 'select s.item_id, s.servico, s.saldo_a_medir q,', 'select s.item_id, s.servico, s.saldo_a_medir q, least(greatest(s.aguardando_medicao, 0), s.saldo_a_medir) qe,');
select pg_temp._troca('projecao_itens_gerar(uuid)', 'insert into projecao_itens values (p_proj, i.item_id, i.q, i.pr, trunc(i.q * i.pr, 2), v_pct);', 'insert into projecao_itens values (p_proj, i.item_id, i.q, i.pr, trunc(i.q * i.pr, 2), v_pct, i.qe);');
select pg_temp._troca('projecao_custo_cc(uuid)', 'sum(i.valor * i.pct[ab.mes] / 100) fat', 'sum(i.valor * i.pct[ab.mes] / 100) fat, sum(i.valor * i.pct[ab.mes] / 100 * (1 - coalesce(i.qtd_exec, 0) / nullif(i.saldo_qtd, 0))) fat_c');
select pg_temp._troca('projecao_custo_cc(uuid)', 'r.custo_total / ps.faturamento * fs.fat v', 'r.custo_total / ps.faturamento * fs.fat_c v');
