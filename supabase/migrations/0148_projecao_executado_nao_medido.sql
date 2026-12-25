-- Especificação (11.1): "Itens executados e não medidos entram só como faturamento no mês previsto de medição".
-- Ao gerar os itens de saldo de uma projeção nova, a parte já executada e ainda não medida é sugerida no mês previsto de medição
-- informado pelo engenheiro na produção; o restante do saldo segue a distribuição do planejamento. O engenheiro continua podendo alterar.
do $m$
declare d text; a text;
begin
  d := pg_get_functiondef('projecao_itens_gerar(uuid)'::regprocedure);
  a := E'                     from generate_series(1, 12) g order by g);\n    else';
  if position(a in d) = 0 then raise exception 'projecao_itens_gerar: distribuição inicial não encontrada'; end if;
  execute replace(d, a, E'                     from generate_series(1, 12) g order by g);\n'
    || E'      if i.qe > 0 and i.q > 0 then   -- executado e não medido: entra no mês previsto de medição\n'
    || E'        select extract(month from max(p.mes_previsto_medicao))::int into m from producao p\n'
    || E'          where p.obra_id = pj.obra_id and p.item_id = i.item_id and extract(year from p.mes_previsto_medicao) = pj.ano;\n'
    || E'        if m is not null and not mes_fechado(pj.obra_id, make_date(pj.ano, m, 1)) then\n'
    || E'          v_pct := array(select round(x * (1 - i.qe / i.q), 2) from unnest(v_pct) with ordinality u(x, k) order by k);\n'
    || E'          v_pct[m] := v_pct[m] + round(i.qe / i.q * 100, 2);\n'
    || E'        end if;\n'
    || E'      end if;\n'
    || E'    else');
end $m$;
