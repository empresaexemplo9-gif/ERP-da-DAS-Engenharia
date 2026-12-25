-- "Funcionalidades necessárias" (seção 2) e planilha-modelo (Ap Equipamentos, coluna "Horas pagas"):
-- equipamento pago por hora recebe as horas trabalhadas mais as horas à disposição da obra (chuva, falta de frente), até a jornada.
-- Horas à disposição do proprietário não são pagas. Regra configurável "equip_hora_paga_disposicao" (padrão ligada);
-- a jornada é a da regra "equip_jornada_h" (zero = sem limite: vale o que foi apontado). Horas trabalhadas nunca são cortadas.
create function equip_horas_pagas(p_equip uuid, p_obra uuid, p_ini date, p_fim date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when not regra_b('equip_hora_paga_disposicao', true, p_obra) then d.trab
                           when regra_num('equip_jornada_h', p_obra, 0) > 0 then greatest(d.trab, least(regra_num('equip_jornada_h', p_obra, 0), d.trab + d.disp))
                           else d.trab + d.disp end), 0)
  from (select a.data, sum(coalesce(a.horas_trab, 0)) trab,
               sum(case when a.disposicao is distinct from 'proprietario' then coalesce(a.horas_disposicao, 0) else 0 end) disp
        from equip_apontamentos a where a.equipamento_id = p_equip and a.obra_id = p_obra and a.data between p_ini and p_fim group by a.data) d
$$;
revoke execute on function equip_horas_pagas(uuid, uuid, date, date) from public, anon;
grant execute on function equip_horas_pagas(uuid, uuid, date, date) to authenticated;

do $m$
declare d text; a text;
begin
  d := pg_get_functiondef('equip_fechar_medicao(uuid,date)'::regprocedure);
  a := 'if e.valor_unidade = ''hora'' then base := greatest(h_eq, round(coalesce(e.garantia_horas, 0)';
  if position(a in d) = 0 then raise exception 'equip_fechar_medicao: base por hora não encontrada'; end if;
  execute replace(d, a, 'if e.valor_unidade = ''hora'' then base := greatest(equip_horas_pagas(e.id, p_obra, p_ini, p_fim), round(coalesce(e.garantia_horas, 0)');
end $m$;
