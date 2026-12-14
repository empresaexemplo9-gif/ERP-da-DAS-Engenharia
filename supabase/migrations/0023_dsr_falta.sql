-- ERP DAS Engenharia · Folha: desconto do descanso semanal remunerado (DSR) por falta injustificada
-- Lei 605/49, art. 6º: quem falta sem justificativa na semana perde a remuneração do descanso daquela semana
-- (o domingo) e a do feriado que cair nela. Só a falta "F" conta; atestado, abono, férias e afastamento não.

alter table ponto_config add column desconta_dsr boolean not null default true;   -- a obra pode desligar (acordo ou convenção)
alter table folha_itens add column dsr_perdidos int not null default 0;

-- descansos perdidos pelo colaborador por faltas lançadas entre p_ini e p_fim (semana de segunda a domingo)
create function folha_dsr_perdidos(p_colab uuid, p_obra uuid, p_ini date, p_fim date) returns int
language sql stable security definer set search_path = public as $$
  select count(distinct d.dia)::int
  from colaboradores c
  join (select distinct date_trunc('week', pd.data)::date seg from ponto_dias pd
        where pd.colaborador_id = p_colab and pd.data between p_ini and p_fim and pd.tipo = 'F') s on true
  cross join lateral (select s.seg + 6 dia
                      union
                      select f.data from feriados f where f.data between s.seg and s.seg + 5 and (f.obra_id is null or f.obra_id = p_obra)) d
  where c.id = p_colab and d.dia >= c.admissao and (c.demissao is null or d.dia <= c.demissao)
    and not exists (select 1 from ponto_dias x where x.colaborador_id = p_colab and x.data = d.dia and x.tipo = 'F')
    and (select k.desconta_dsr from ponto_config k where k.obra_id = p_obra)
$$;
revoke execute on function folha_dsr_perdidos(uuid, uuid, date, date) from public, anon, authenticated;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- cada descanso perdido sai dos dias pagos, como a própria falta (1/30 do salário e dos adicionais)
select pg_temp._troca('folha_calcular(uuid, date)', '    i.dias_pagos := greatest(dias - r.faltas - r.afastado, 0);',
$t$    i.dsr_perdidos := case when r.faltas > 0 then folha_dsr_perdidos(r.id, p_obra, pr.ini, pr.fim) else 0 end;
    i.dias_pagos := greatest(dias - r.faltas - r.afastado - i.dsr_perdidos, 0);$t$);
