-- Equipamentos: todo equipamento presente na obra gera custo (garantia mínima ou mensal mesmo sem hora trabalhada),
-- o valor mensal é proporcional aos dias na obra, e a saída da obra exige o checklist de saída, que também limita o medidor.

create or replace function equip_fechar_medicao(p_obra uuid, p_comp date) returns integer
language plpgsql security definer set search_path = public as $$
declare ini date := date_trunc('month', p_comp)::date; fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date;
        e record; r record; n int := 0; p_ini date; p_fim date; v numeric; q numeric; base numeric; h_eq numeric; dias int; dias_per int; v_serv text; frac numeric;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('adm_equip','engenheiro','diretor') then
    raise exception 'Sem permissão para fechar a medição de equipamentos.'; end if;
  if mes_fechado(p_obra, ini) then raise exception 'Mês fechado.'; end if;
  select x.ini, x.fim into p_ini, p_fim from equip_periodo(p_obra, p_comp) x;
  if exists (select 1 from equip_medicoes em where em.obra_id = p_obra and em.competencia = date_trunc('month', p_comp)::date and em.status in ('aguardando_engenheiro','aguardando_diretor','aprovada')) then
    raise exception 'Há medição de locação deste mês enviada ou aprovada; o custo de equipamentos não pode ser refeito.'; end if;
  dias_per := p_fim - p_ini + 1;
  perform set_config('app.rpc', '1', true);
  delete from lancamentos_custo where obra_id = p_obra and origem = 'equipamento' and data = fim and ref like 'MED-EQ %';
  for e in
    select q.id, q.codigo, q.descricao, q.valor, q.valor_unidade, q.garantia_horas, q.cc, q.propriedade, q.servico,
           (select coalesce(sum(a.horas_trab), 0) from equip_apontamentos a where a.equipamento_id = q.id and a.obra_id = p_obra and a.data between p_ini and p_fim) h_eq,
           (select count(*) from equip_apontamentos a where a.equipamento_id = q.id and a.obra_id = p_obra and a.data between p_ini and p_fim) n_ap,
           -- dias na obra dentro do período, pelas movimentações (entrada e saída)
           (select sum(least(coalesce(al.ate, p_fim), p_fim) - greatest(al.de, p_ini) + 1) from equip_alocacoes al
             where al.equipamento_id = q.id and al.obra_id = p_obra and al.de <= p_fim and coalesce(al.ate, p_fim) >= p_ini) dias_aloc,
           (select al.servico from equip_alocacoes al where al.equipamento_id = q.id and al.obra_id = p_obra and al.de <= p_fim order by al.de desc limit 1) serv_aloc
    from equipamentos q
    where coalesce(q.valor, 0) > 0
      and (exists (select 1 from equip_apontamentos a where a.equipamento_id = q.id and a.obra_id = p_obra and a.data between p_ini and p_fim)
        or exists (select 1 from equip_alocacoes al where al.equipamento_id = q.id and al.obra_id = p_obra and al.de <= p_fim and coalesce(al.ate, p_fim) >= p_ini))
  loop
    h_eq := e.h_eq; dias := least(coalesce(e.dias_aloc, dias_per), dias_per); if dias <= 0 then dias := dias_per; end if;
    v_serv := coalesce(e.serv_aloc, e.servico);
    if e.valor_unidade = 'hora' then base := greatest(h_eq, coalesce(e.garantia_horas, 0));       -- paga o maior entre horas e garantia
    elsif e.valor_unidade = 'dia' then base := null;                                              -- por dia trabalhado, serviço a serviço
    else base := round(dias::numeric / dias_per, 4);                                              -- mensal proporcional aos dias na obra
    end if;
    if e.valor_unidade = 'dia' then
      for r in select a.servico, count(distinct a.data) d from equip_apontamentos a where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim group by 1 loop
        v := round(r.d * e.valor, 2);
        if v > 0 then
          insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref)
          values (p_obra, fim, r.servico, e.cc, 'equipamento', e.codigo || ' · ' || e.descricao || case when e.propriedade = 'proprio' then ' (aluguel interno)' else ' (locação)' end,
                  r.d, e.valor, v, 'MED-EQ ' || to_char(ini, 'MM/YYYY'));
          n := n + 1;
        end if;
      end loop;
    elsif h_eq > 0 then                                                                           -- rateio pelas horas de cada serviço
      for r in select a.servico, sum(a.horas_trab) h from equip_apontamentos a where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim group by 1 having sum(a.horas_trab) > 0 loop
        q := base * r.h / h_eq; v := round(q * e.valor, 2);
        if v > 0 then
          insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref)
          values (p_obra, fim, r.servico, e.cc, 'equipamento', e.codigo || ' · ' || e.descricao || case when e.propriedade = 'proprio' then ' (aluguel interno)' else ' (locação)' end,
                  round(q, 2), e.valor, v, 'MED-EQ ' || to_char(ini, 'MM/YYYY'));
          n := n + 1;
        end if;
      end loop;
    elsif base > 0 and v_serv is not null then                                                    -- sem hora trabalhada: garantia ou mensal no serviço onde está alocado
      v := round(base * e.valor, 2);
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref)
      values (p_obra, fim, v_serv, e.cc, 'equipamento', e.codigo || ' · ' || e.descricao || case when e.propriedade = 'proprio' then ' (aluguel interno)' else ' (locação)' end
              || case when e.valor_unidade = 'hora' then ' · garantia mínima, sem hora trabalhada' else ' · à disposição, sem hora trabalhada' end,
              round(base, 2), e.valor, v, 'MED-EQ ' || to_char(ini, 'MM/YYYY'));
      n := n + 1;
    end if;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- sair da obra exige o checklist de saída finalizado (com a leitura do medidor)
select pg_temp._troca('equip_mover(uuid, uuid, text, numeric, date, text)',
  'if p_medidor is null then raise exception ''Informe o horímetro ou odômetro na movimentação.''; end if;',
  'if p_medidor is null then raise exception ''Informe o horímetro ou odômetro na movimentação.''; end if;
  if e.obra_id is not null and exists (select 1 from chk c where c.equipamento_id = p_equip and c.obra_id = e.obra_id and c.tipo = ''entrada'' and c.status = ''finalizado'')
     and not exists (select 1 from chk c where c.equipamento_id = p_equip and c.obra_id = e.obra_id and c.tipo = ''saida'' and c.status = ''finalizado''
                     and c.data_hora > (select max(c2.data_hora) from chk c2 where c2.equipamento_id = p_equip and c2.obra_id = e.obra_id and c2.tipo = ''entrada'' and c2.status = ''finalizado'')) then
    raise exception ''Faça e finalize o checklist de saída antes de retirar o equipamento da obra.''; end if;');

-- o medidor apontado não passa da leitura do checklist de saída
select pg_temp._troca('fn_apont_medidor()',
  'select e.medidor into med from equipamentos e where e.id = new.equipamento_id;',
  'select c.medidor into ent from chk c where c.equipamento_id = new.equipamento_id and c.obra_id = new.obra_id and c.tipo = ''saida'' and c.status = ''finalizado'' and c.data_hora::date >= new.data order by c.data_hora limit 1;
  if ent is not null and coalesce(new.medidor_fim, new.medidor_ini) > ent then
    raise exception ''Leitura (%) maior que a do checklist de saída do equipamento da obra (%). Confira o medidor ou informe a justificativa na observação da leitura.'', coalesce(new.medidor_fim, new.medidor_ini), ent; end if;
  select e.medidor into med from equipamentos e where e.id = new.equipamento_id;');
