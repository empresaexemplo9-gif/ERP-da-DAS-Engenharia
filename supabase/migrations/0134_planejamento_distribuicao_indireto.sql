-- 0134 · Planejamento: serviço sem dias (custo indireto, mobilização lançada como serviço) entra na distribuição mensal,
-- e o plano não segue para aprovação com custo fora dos meses.
-- Motivo: "Distribuir pelos meses" só repartia serviços com quantidade e produção por dia. O custo indireto ficava com 0% em
-- todos os meses, e o que parte da distribuição (fluxo mensal do plano, linha "Planejamento inicial" da projeção, fluxo de caixa
-- projetado) saía menor que o total do plano, sem nenhum aviso.

create or replace function plan_distribuir(p_plan uuid) returns int
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; s record; resto numeric; m int; d numeric; n int := 0; m1 int; m2 int; mi int; k int; acum numeric;
begin
  select * into pl from planejamentos where id = p_plan;
  if not found or not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Sem permissão para distribuir o plano.'; end if;
  if pl.status <> 'rascunho' then raise exception 'Só o rascunho pode ser redistribuído.'; end if;
  for s in select * from v_plan_servicos where plan_id = p_plan and dias_corridos > 0 and coalesce((select ps.mes_inicio from plan_servicos ps where ps.id = v_plan_servicos.id), pl.mes_inicio) is not null loop
    delete from plan_dist where plan_servico_id = s.id;
    resto := s.dias_corridos; m := coalesce((select ps.mes_inicio from plan_servicos ps where ps.id = s.id), pl.mes_inicio);
    while resto > 0.0001 and m <= 12 loop
      d := least(resto, 30);
      insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat, qtd_fisica, dias_trab)
      values (s.id, m, round(d / s.dias_corridos * 100, 2), round(d / s.dias_corridos * 100, 2), round(s.quantidade * d / s.dias_corridos, 2), round(s.dias_trab * d / s.dias_corridos, 2));
      resto := resto - d; m := m + 1;
    end loop;
    if resto <= 0.0001 then
      update plan_dist d2 set pct_custo = d2.pct_custo + 100 - t.sc, pct_fat = d2.pct_fat + 100 - t.sc
      from (select sum(pct_custo) sc, max(mes) mm from plan_dist where plan_servico_id = s.id) t where d2.plan_servico_id = s.id and d2.mes = t.mm;
    end if;
    n := n + 1;
  end loop;
  -- serviços sem dias corridos e com custo ou faturamento: partes iguais nos meses que o plano ocupa (do primeiro ao último mês
  -- dos serviços com prazo), a partir do mês de início do próprio serviço quando informado. O que o engenheiro já distribuiu à
  -- mão não é alterado.
  select min(dd.mes), max(dd.mes) into m1, m2 from plan_dist dd join plan_servicos ps on ps.id = dd.plan_servico_id
   where ps.plan_id = p_plan and (dd.pct_custo > 0 or dd.pct_fat > 0);
  if m1 is null then m1 := least(greatest(coalesce(pl.mes_inicio, 1), 1), 12); m2 := m1; end if;
  for s in select v.id, (select ps.mes_inicio from plan_servicos ps where ps.id = v.id) as mes_ini from v_plan_servicos v
            where v.plan_id = p_plan and coalesce(v.dias_corridos, 0) <= 0 and (coalesce(v.custo_total, 0) > 0 or coalesce(v.faturamento, 0) > 0)
              and not exists (select 1 from plan_dist dd where dd.plan_servico_id = v.id and (dd.pct_custo > 0 or dd.pct_fat > 0)) loop
    delete from plan_dist where plan_servico_id = s.id;
    mi := least(greatest(coalesce(s.mes_ini, m1), 1), 12); k := greatest(m2, mi) - mi + 1; acum := 0;
    for m in mi..greatest(m2, mi) loop
      d := case when m = greatest(m2, mi) then 100 - acum else round(100.0 / k, 2) end; acum := acum + d;
      insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat, qtd_fisica, dias_trab) values (s.id, m, d, d, 0, 0);
    end loop;
    n := n + 1;
  end loop;
  return n;   -- o que não couber até dezembro fica sem distribuir (segue para o plano do ano seguinte)
end $$;

create or replace function plan_transicao(p_id uuid, p_acao text) returns text
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; p perfil_t := meu_perfil(); novo text; falt text;
begin
  select * into pl from planejamentos where id = p_id for update;
  if not found or not acesso_obra(pl.obra_id) then raise exception 'Planejamento não encontrado.'; end if;
  if p_acao = 'enviar' and pl.status = 'rascunho' and p in ('engenheiro','diretor') then
    -- custo ou faturamento sem nenhum mês some do fluxo mensal, da projeção e do fluxo de caixa projetado
    select string_agg(v.servico, ', ' order by v.servico) into falt from v_plan_servicos v
     where v.plan_id = p_id and (
       (coalesce(v.custo_total, 0) > 0 and coalesce((select sum(dd.pct_custo) from plan_dist dd where dd.plan_servico_id = v.id), 0) <= 0) or
       (coalesce(v.faturamento, 0) > 0 and coalesce((select sum(dd.pct_fat) from plan_dist dd where dd.plan_servico_id = v.id), 0) <= 0));
    if falt is not null then
      raise exception 'Distribuição mensal incompleta: % tem custo ou faturamento e nenhum mês informado. Use “Distribuir pelos meses” ou preencha os percentuais antes de enviar.', falt;
    end if;
    select string_agg(v.servico, ', ' order by v.servico) into falt from v_plan_servicos v
     where v.plan_id = p_id and (
       coalesce((select sum(dd.pct_custo) from plan_dist dd where dd.plan_servico_id = v.id), 0) > 100.5 or
       coalesce((select sum(dd.pct_fat) from plan_dist dd where dd.plan_servico_id = v.id), 0) > 100.5);
    if falt is not null then raise exception 'Distribuição mensal acima de 100%% em: %. Ajuste os percentuais antes de enviar.', falt; end if;
    novo := 'enviado';
  elsif p_acao = 'devolver' and pl.status = 'enviado' and p = 'diretor' then novo := 'rascunho';
  elsif p_acao = 'aprovar' and pl.status = 'enviado' and p = 'diretor' then
    if exists (select 1 from planejamentos where obra_id = pl.obra_id and ano = pl.ano and status = 'aprovado') then
      raise exception 'Já existe planejamento aprovado para esta obra em %.', pl.ano; end if;
    novo := 'aprovado';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, pl.status;
  end if;
  perform set_config('app.rpc', '1', true);
  update planejamentos set status = novo,
    aprovado_por = case when novo = 'aprovado' then meu_nome() end,
    aprovado_em  = case when novo = 'aprovado' then now() end
  where id = p_id;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;
