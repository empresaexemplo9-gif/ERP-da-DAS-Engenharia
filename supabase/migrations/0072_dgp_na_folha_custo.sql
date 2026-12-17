-- DGP pago na próxima folha: o custo entra no mês em que o erro ocorreu (com encargos), a folha que paga não conta de novo,
-- as horas extras seguem como hora extra (com DSR) e o DGP vira "pago" quando a folha é fechada. Recibo do eSocial no desligamento.
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('dgp_transicao(uuid, text, text)',
  'novo := ''programado''; update dgp set status = novo, valor_calculado = v, encargos_calculado = 0, folha_competencia = v_comp, programado_por = meu_nome() where id = p_id;',
  'if d.tipo in (''he50'',''he100'') then   -- hora extra segue como hora extra: a folha calcula o valor e o DSR
      update ponto_extras set tipo = d.tipo, quantidade = d.quantidade, valor = null
      where colaborador_id = d.colaborador_id and competencia = v_comp and subtipo = ''DGP'' and memoria like ''DGP '' || left(d.id::text, 8) || '' · %'';
    end if;
    select * into col from colaboradores where id = d.colaborador_id;
    fim := (d.competencia_ref + interval ''1 month - 1 day'')::date;
    if d.tipo <> ''desconto'' then
      select round(v * (inss_patronal_pct + rat_pct + terceiros_pct + fgts_pct + prov_ferias_pct + prov_13_pct) / 100, 2) into enc
      from folha_parametros where ano <= extract(year from d.competencia_ref) order by ano desc limit 1;
      enc := coalesce(enc, 0);
    end if;
    if d.competencia_ref <> v_comp then
      -- custo no mês de referência (mesmo fechado, com trilha) e estorno no mês da folha que paga, para não contar duas vezes
      perform set_config(''app.dgp'', ''1'', true);
      perform set_config(''app.motivo'', ''DGP: '' || d.motivo, true);
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor, ref)
      values (d.obra_id, fim, col.servico, case col.tipo when ''direto'' then ''CC0031'' else ''CC0001'' end, ''folha'',
              ''DGP · ajuste de folha referente a '' || to_char(d.competencia_ref, ''MM/YYYY'') || '' · '' || d.motivo, d.quantidade, v, ''DGP '' || left(d.id::text, 8)),
             (d.obra_id, (v_comp + interval ''1 month - 1 day'')::date, col.servico, case col.tipo when ''direto'' then ''CC0031'' else ''CC0001'' end, ''folha'',
              ''DGP · custo já reconhecido em '' || to_char(d.competencia_ref, ''MM/YYYY'') || '' (pago nesta folha)'', null, -v, ''DGP '' || left(d.id::text, 8));
      if enc > 0 then
        insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
        values (d.obra_id, fim, col.servico, case col.tipo when ''direto'' then ''CC0032'' else ''CC0002'' end, ''folha'',
                ''DGP · encargos e provisões do ajuste de '' || to_char(d.competencia_ref, ''MM/YYYY''), enc, ''DGP '' || left(d.id::text, 8)),
               (d.obra_id, (v_comp + interval ''1 month - 1 day'')::date, col.servico, case col.tipo when ''direto'' then ''CC0032'' else ''CC0002'' end, ''folha'',
                ''DGP · encargos já reconhecidos em '' || to_char(d.competencia_ref, ''MM/YYYY''), -enc, ''DGP '' || left(d.id::text, 8));
      end if;
      perform set_config(''app.dgp'', '''', true);
      perform set_config(''app.motivo'', '''', true);
    end if;
    novo := ''programado''; update dgp set status = novo, valor_calculado = v, encargos_calculado = enc, folha_competencia = v_comp, programado_por = meu_nome() where id = p_id;');

-- ao fechar a folha, os DGPs que ela pagou ficam como pagos
select pg_temp._troca('folha_fechar(uuid, date)',
  'update ponto_periodos set status = ''folha_fechada'', fechado_por = meu_nome(), fechado_em = now() where obra_id = p_obra and competencia = c;',
  'update ponto_periodos set status = ''folha_fechada'', fechado_por = meu_nome(), fechado_em = now() where obra_id = p_obra and competencia = c;
  update dgp set status = ''pago'', pago_em = current_date where obra_id = p_obra and folha_competencia = c and status = ''programado'';');

-- recibo do eSocial do desligamento
alter table colaboradores add column esocial_recibo_deslig text;
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)',
  'update colaboradores set situacao = novo, demissao = (p_dados->>''demissao'')::date, motivo = p_dados->>''motivo'' where id = p_id;',
  'update colaboradores set situacao = novo, demissao = (p_dados->>''demissao'')::date, motivo = p_dados->>''motivo'', esocial_recibo_deslig = nullif(trim(p_dados->>''recibo''), '''') where id = p_id;');
