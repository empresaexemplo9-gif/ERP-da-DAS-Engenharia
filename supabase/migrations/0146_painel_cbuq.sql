-- "Funcionalidades necessárias" (seção 11) e planilha-modelo (Painel): CBUQ aplicado, CBUQ por dia trabalhado com asfalto
-- e variação de massa do CBUQ = (aplicada − prevista) ÷ prevista, pelos trechos de aplicação com espessura de projeto.
do $m$
declare d text; a text;
begin
  d := pg_get_functiondef('rel_painel(uuid,date,date)'::regprocedure);
  a := 'v_pend jsonb; v_cons int;';
  if position(a in d) = 0 then raise exception 'rel_painel: declaração não encontrada'; end if;
  d := replace(d, a, a || ' v_cbuq jsonb;');
  a := '  return jsonb_build_object(''dias'', v_dias,';
  if position(a in d) = 0 then raise exception 'rel_painel: retorno não encontrado'; end if;
  d := replace(d, a, $x$  -- massa asfáltica: toneladas aplicadas, dias com asfalto e massa prevista (toneladas × espessura de projeto ÷ espessura aplicada)
  select jsonb_build_object('t', coalesce(sum(s.qtd), 0), 'dias', count(distinct s.data),
           't_com_projeto', coalesce(sum(s.qtd) filter (where s.espessura > 0 and s.esp_proj_cm > 0), 0),
           'prevista', coalesce(round(sum(s.qtd * s.esp_proj_cm / (s.espessura * 100)) filter (where s.espessura > 0 and s.esp_proj_cm > 0), 3), 0))
    into v_cbuq from rel_segmentos_mat(p_obra, p_fim) s where s.data >= p_ini and un_norm(s.unidade) = 't' and s.qtd > 0;
$x$ || '  return jsonb_build_object(''cbuq'', v_cbuq, ''dias'', v_dias,');
  execute d;
end $m$;
