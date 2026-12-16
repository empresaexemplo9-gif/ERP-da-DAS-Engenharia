-- EAR · Equipamentos: dia de corte da medição por obra (período de apuração diferente do mês civil) e leitura do checklist de
-- entrada como limite inferior das leituras do apontamento

alter table obras add column equip_dia_corte int not null default 1 check (equip_dia_corte between 1 and 28);

-- período de apuração da competência: dia de corte 1 = mês civil; corte 21 = de 21 do mês anterior a 20 do mês
create function equip_periodo(p_obra uuid, p_comp date, out ini date, out fim date)
language sql stable security definer set search_path = public as $$
  select case when o.equip_dia_corte = 1 then date_trunc('month', p_comp)::date else (date_trunc('month', p_comp) - interval '1 month')::date + (o.equip_dia_corte - 1) end,
         case when o.equip_dia_corte = 1 then (date_trunc('month', p_comp) + interval '1 month - 1 day')::date else date_trunc('month', p_comp)::date + (o.equip_dia_corte - 2) end
  from obras o where o.id = p_obra
$$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- custo do mês: os apontamentos considerados são os do período de corte; o lançamento continua no último dia da competência
select pg_temp._troca('equip_fechar_medicao(uuid, date)', 'r record; n int := 0;', 'r record; n int := 0; p_ini date; p_fim date;');
select pg_temp._troca('equip_fechar_medicao(uuid, date)', '  if mes_fechado(p_obra, ini) then raise exception ''Mês fechado.''; end if;',
  '  if mes_fechado(p_obra, ini) then raise exception ''Mês fechado.''; end if;
  select x.ini, x.fim into p_ini, p_fim from equip_periodo(p_obra, p_comp) x;');
select pg_temp._troca('equip_fechar_medicao(uuid, date)', 'a.data between ini and fim', 'a.data between p_ini and p_fim');
-- correção: a verificação de medição de locação enviada comparava com um nome ambíguo (variável × coluna) e derrubava a geração do custo
select pg_temp._troca('equip_fechar_medicao(uuid, date)', 'em.competencia = ini and', 'em.competencia = date_trunc(''month'', p_comp)::date and');

create or replace function equip_medicao_gerar(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare c_ini date := date_trunc('month', p_comp)::date; c_fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date; v_ini date; v_fim date; r record; n int := 0;
        d1 date; d2 date; dias int; v_prop numeric; ce uuid; cs uuid;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('adm_equip','engenheiro','diretor') then raise exception 'Sem permissão para gerar a medição de locação.'; end if;
  select p.ini, p.fim into v_ini, v_fim from equip_periodo(p_obra, c_ini) p;
  perform set_config('app.rpc', '1', true);
  for r in
    select e.id, e.codigo, e.valor_unidade, e.locacao_ini, e.locacao_fim, sum(l.valor) bruto,
           (select coalesce(sum(a.horas_trab), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim) h,
           (select coalesce(sum(a.horas_paradas), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim) hp
    from lancamentos_custo l join equipamentos e on e.codigo = split_part(l.descricao, ' · ', 1) and e.propriedade = 'alugado'
    where l.obra_id = p_obra and l.origem = 'equipamento' and not l.cancelado and l.data = c_fim and l.ref = 'MED-EQ ' || to_char(c_ini, 'MM/YYYY')
    group by e.id
  loop
    if exists (select 1 from equip_medicoes m where m.obra_id = p_obra and m.equipamento_id = r.id and m.competencia = c_ini and m.status not in ('rascunho','devolvida','cancelada')) then continue; end if;
    select c.id, c.data_hora::date into ce, d1 from chk c where c.equipamento_id = r.id and c.obra_id = p_obra and c.tipo = 'entrada' and c.status = 'finalizado' and c.data_hora::date <= v_fim order by c.data_hora desc limit 1;
    select c.id, c.data_hora::date into cs, d2 from chk c where c.equipamento_id = r.id and c.obra_id = p_obra and c.tipo = 'saida' and c.status = 'finalizado' and c.data_hora::date >= coalesce(d1, v_ini) and c.data_hora::date <= v_fim order by c.data_hora desc limit 1;
    d1 := greatest(v_ini, coalesce(r.locacao_ini, v_ini), coalesce(d1, v_ini)); d2 := least(v_fim, coalesce(r.locacao_fim, v_fim), coalesce(d2, v_fim));
    dias := greatest(d2 - d1 + 1, 0);
    -- locação mensal: paga só os dias em que o equipamento esteve na obra (pelos checklists de entrada e saída e pelo período de locação)
    v_prop := case when r.valor_unidade not in ('hora','dia') and dias < v_fim - v_ini + 1 then round(r.bruto * (1 - dias::numeric / (v_fim - v_ini + 1)), 2) else 0 end;
    insert into equip_medicoes (obra_id, equipamento_id, competencia, ini, fim, dias_obra, horas, horas_paradas, bruto, desc_proporcional, chk_entrada, chk_saida)
    values (p_obra, r.id, c_ini, d1, d2, dias, r.h, r.hp, r.bruto, v_prop, ce, cs)
    on conflict (obra_id, equipamento_id, competencia) where status <> 'cancelada'
    do update set ini = excluded.ini, fim = excluded.fim, dias_obra = excluded.dias_obra, horas = excluded.horas, horas_paradas = excluded.horas_paradas,
                  bruto = excluded.bruto, desc_proporcional = excluded.desc_proporcional, chk_entrada = excluded.chk_entrada, chk_saida = excluded.chk_saida;
    n := n + 1;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

-- apontamento: a leitura inicial não pode ser menor que a do checklist de entrada do equipamento na obra
select pg_temp._troca('fn_apont_medidor()', 'declare ant numeric; lim numeric; med text;', 'declare ant numeric; lim numeric; med text; ent numeric;');
select pg_temp._troca('fn_apont_medidor()', '  select e.medidor into med from equipamentos e where e.id = new.equipamento_id;',
  '  select c.medidor into ent from chk c where c.equipamento_id = new.equipamento_id and c.obra_id = new.obra_id and c.tipo = ''entrada'' and c.status = ''finalizado'' and c.data_hora::date <= new.data order by c.data_hora desc limit 1;
  if ent is not null and new.medidor_ini < ent then
    raise exception ''Leitura inicial (%) menor que a do checklist de entrada do equipamento na obra (%). Confira o medidor ou informe a justificativa na observação da leitura.'', new.medidor_ini, ent; end if;
  select e.medidor into med from equipamentos e where e.id = new.equipamento_id;');
revoke execute on function equip_periodo(uuid, date) from public, anon;
grant execute on function equip_periodo(uuid, date) to authenticated;
