-- Transferência entre obras: a folha do mês é uma só (na obra de destino), mas o custo é dividido entre as obras
-- pelos dias de ponto lançados em cada uma. A transferência leva a equipe de destino e não aceita data futura.
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('folha_fechar(uuid, date)',
  'delete from lancamentos_custo where obra_id = p_obra and origem = ''folha'' and lancamentos_custo.ref = v_ref and data = fim;',
  'delete from lancamentos_custo where obra_id = p_obra and origem = ''folha'' and lancamentos_custo.ref = v_ref and data = fim;
  delete from lancamentos_custo where origem = ''folha'' and data = fim and lancamentos_custo.ref = v_ref || '' · transferidos de '' || (select codigo from obras where id = p_obra);');
select pg_temp._troca('folha_fechar(uuid, date)',
  'select fi.colaborador_id, coalesce(d.servico, col.servico) servico, col.tipo,',
  'select fi.colaborador_id, coalesce(d.servico, col.servico) servico, col.tipo,
           case when d.obra_id is not null and d.obra_id <> p_obra and not mes_fechado(d.obra_id, fim) then d.obra_id else p_obra end obra_custo,');
select pg_temp._troca('folha_fechar(uuid, date)',
  'left join lateral (select pd.servico, count(*) n from ponto_dias pd where pd.colaborador_id = fi.colaborador_id
                       and pd.data between pr.ini and pr.fim and pd.tipo in (''T'',''DT'') group by pd.servico) d on true',
  'left join lateral (select pd.obra_id, pd.servico, count(*) n from ponto_dias pd where pd.colaborador_id = fi.colaborador_id
                       and pd.data between pr.ini and pr.fim and pd.tipo in (''T'',''DT'') group by pd.obra_id, pd.servico) d on true');
select pg_temp._troca('folha_fechar(uuid, date)',
  'select servico, case tipo when ''direto'' then ''CC0031'' else ''CC0001'' end cc, ''Salários, horas extras e adicionais'' d, sum(salarios * parte) v from rateio group by 1, 2',
  'select obra_custo, servico, case tipo when ''direto'' then ''CC0031'' else ''CC0001'' end cc, ''Salários, horas extras e adicionais'' d, sum(salarios * parte) v from rateio group by 1, 2, 3');
select pg_temp._troca('folha_fechar(uuid, date)',
  'select servico, case tipo when ''direto'' then ''CC0032'' else ''CC0002'' end, ''Encargos e provisões (leis sociais)'', sum(encargos * parte) from rateio group by 1, 2',
  'select obra_custo, servico, case tipo when ''direto'' then ''CC0032'' else ''CC0002'' end, ''Encargos e provisões (leis sociais)'', sum(encargos * parte) from rateio group by 1, 2, 3');
select pg_temp._troca('folha_fechar(uuid, date)',
  'select servico, ''CC0023'', ''Reembolso de passagem e alimentação de viagem'', sum(v_reembolso * parte) from rateio group by 1, 2)',
  'select obra_custo, servico, ''CC0023'', ''Reembolso de passagem e alimentação de viagem'', sum(v_reembolso * parte) from rateio group by 1, 2, 3)');
select pg_temp._troca('folha_fechar(uuid, date)',
  'select p_obra, fim, servico, cc, ''folha'', d || '' · folha '' || to_char(p_comp, ''MM/YYYY''), round(v, 2), v_ref from linhas where round(v, 2) <> 0;',
  'select obra_custo, fim, servico, cc, ''folha'', d || '' · folha '' || to_char(p_comp, ''MM/YYYY'') || case when obra_custo <> p_obra then '' · dias trabalhados nesta obra antes da transferência'' else '''' end, round(v, 2),
         case when obra_custo <> p_obra then v_ref || '' · transferidos de '' || (select codigo from obras where id = p_obra) else v_ref end from linhas where round(v, 2) <> 0;');

-- transferência: equipe de destino e sem data futura
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)',
  'if v_data < c.admissao then raise exception ''A data da transferência não pode ser anterior à admissão.''; end if;',
  'if v_data < c.admissao then raise exception ''A data da transferência não pode ser anterior à admissão.''; end if;
    if v_data > current_date then raise exception ''A transferência é registrada no dia em que passa a valer: a data não pode ser futura.''; end if;
    if nullif(p_dados->>''equipe_id'', '''') is not null and not exists (select 1 from equipes e where e.id = (p_dados->>''equipe_id'')::uuid and e.obra_id = v_obra) then
      raise exception ''A equipe escolhida não é da obra de destino.''; end if;');
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)',
  'update colaboradores set obra_id = v_obra, equipe_id = null where id = p_id;',
  'update colaboradores set obra_id = v_obra, equipe_id = nullif(p_dados->>''equipe_id'', '''')::uuid where id = p_id;');
