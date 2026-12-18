-- Correções da revisão independente dos lotes 23 a 29.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. fechamento: a folha fechada grava 'folha_fechada' (o teste usava um valor que não existe e o mês nunca fecharia sem ressalva)
select pg_temp._troca('fechar_pendencias(uuid, date)'::regprocedure, 'x.status = ''fechado''', 'x.status = ''folha_fechada''');
-- a ressalva de um fechamento anterior não fica no mês fechado de novo
select pg_temp._troca('fechar_mes(uuid, date)'::regprocedure, 'set status = ''fechado'', fechado_por = excluded.fechado_por,', 'set status = ''fechado'', ressalvas = null, fechado_por = excluded.fechado_por,');

-- 2. segunda etapa obrigatória: sem ela, o acesso por obra também fecha (antes só o perfil virava pendente)
create or replace function acesso_obra(o uuid) returns boolean language sql stable security definer set search_path = public as $$
  select meu_perfil() <> 'pendente' and (meu_perfil() in ('diretor','financeiro')
      or exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o))
$$;
create or replace function acesso_pessoal(o uuid) returns boolean language sql stable security definer set search_path = public as $$
  select meu_perfil() <> 'pendente' and (meu_perfil() in ('diretor','dp') or exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o))
$$;
-- horas acima do limite: só os perfis que lidam com pessoal ou com o resultado da obra
select pg_temp._troca('he_acima_colab_mensal(uuid[], integer)'::regprocedure, '(acesso_pessoal(o.id) or (meu_perfil() in (''engenheiro'',''controller'') and acesso_obra(o.id)))',
  '(meu_perfil() in (''diretor'',''dp'') or (meu_perfil() in (''adm'',''engenheiro'',''controller'') and acesso_obra(o.id)))');
select pg_temp._troca('he_acima_mensal(uuid[], integer)'::regprocedure, '(acesso_pessoal(o.id) or (meu_perfil() in (''engenheiro'',''controller'') and acesso_obra(o.id)))',
  '(meu_perfil() in (''diretor'',''dp'') or (meu_perfil() in (''adm'',''engenheiro'',''controller'') and acesso_obra(o.id)))');

-- 3. RD com "projetado pela projeção": só nos meses em que a projeção tem custo; nesses, adm. central e impostos vêm da projeção, sem somar os do plano
create function rd_usa_projecao(p_obra uuid, p_comp date) returns boolean language sql stable security definer set search_path = public as $$
  select regra_t('rd_projetado', 'plano', p_obra) = 'projecao'
     and exists (select 1 from projecao_custo_cc((select pj.id from projecoes pj where pj.obra_id = p_obra and pj.ano = extract(year from p_comp) and pj.status = 'salva' order by pj.numero desc limit 1)) x
                 where x.mes = extract(month from p_comp))
$$;
revoke execute on function rd_usa_projecao(uuid, date) from public, anon;
grant execute on function rd_usa_projecao(uuid, date) to authenticated;
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure,
  'where not (regra_t(''rd_projetado'', ''plano'', p_obra) = ''projecao'' and exists (select 1 from projecoes pj, c where pj.obra_id = p_obra and pj.ano = extract(year from c.comp) and pj.status = ''salva'')) group by 1, 2',
  'where not rd_usa_projecao(p_obra, (select comp from c)) group by 1, 2');
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure, 'where regra_t(''rd_projetado'', ''plano'', p_obra) = ''projecao'' and x.mes = extract(month from c.comp) group by 1, 2',
  'where rd_usa_projecao(p_obra, c.comp) and x.mes = extract(month from c.comp) group by 1, 2');
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure, 'fat.p1 * coalesce((select adm_central_pct from pl), 0) / 100, fat.p2 * coalesce((select adm_central_pct from pl), 0) / 100 from fat',
  'case when rd_usa_projecao(p_obra, (select comp from c)) then 0 else fat.p1 * coalesce((select adm_central_pct from pl), 0) / 100 end, case when rd_usa_projecao(p_obra, (select comp from c)) then 0 else fat.p2 * coalesce((select adm_central_pct from pl), 0) / 100 end from fat');
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure, 'fat.p1 * coalesce((select imposto_pct from pl), 0) / 100, fat.p2 * coalesce((select imposto_pct from pl), 0) / 100 from fat)',
  'case when rd_usa_projecao(p_obra, (select comp from c)) then 0 else fat.p1 * coalesce((select imposto_pct from pl), 0) / 100 end, case when rd_usa_projecao(p_obra, (select comp from c)) then 0 else fat.p2 * coalesce((select imposto_pct from pl), 0) / 100 end from fat)');

-- 4. garantia de horas também na cópia do plano dentro da projeção
alter table projecao_recursos add column garantia_h numeric;
update projecao_recursos r set garantia_h = p.garantia_h from plan_recursos p where p.id = r.plan_recurso_id and p.garantia_h is not null;
select pg_temp._troca('projecao_copiar_plano(uuid)'::regprocedure, 'insert into projecao_recursos (projecao_servico_id, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, incluido)
        select nsid, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, incluido from projecao_recursos',
  'insert into projecao_recursos (projecao_servico_id, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, incluido, garantia_h)
        select nsid, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, incluido, garantia_h from projecao_recursos');
select pg_temp._troca('projecao_copiar_plano(uuid)'::regprocedure, 'insert into projecao_recursos (projecao_servico_id, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      select nsid, id, cc, tipo, descricao, base, quantidade, coef, preco, meses from plan_recursos',
  'insert into projecao_recursos (projecao_servico_id, plan_recurso_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, garantia_h)
      select nsid, id, cc, tipo, descricao, base, quantidade, coef, preco, meses, garantia_h from plan_recursos');
select pg_temp._troca('projecao_custo_cc(uuid)'::regprocedure, 'from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id, usa where usa.u',
  'from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id
          cross join lateral (select case when r.tipo = ''equipamento'' and r.base = ''dia'' and coalesce(r.garantia_h, 0) > 0 and r.coef > 0 and (select fator_dias from pl) > 0
                                          then greatest(1, r.garantia_h / (r.coef * 30 / (select fator_dias from pl))) else 1 end f) gf, usa where usa.u');
select pg_temp._troca('projecao_custo_cc(uuid)'::regprocedure, 'r.quantidade * r.coef * r.preco * coalesce(s.quantidade / nullif(s.producao_dia, 0), 0)', 'r.quantidade * r.coef * r.preco * coalesce(s.quantidade / nullif(s.producao_dia, 0), 0) * gf.f');
select pg_temp._troca('projecao_custo_cc(uuid)'::regprocedure, 'r.quantidade * r.coef * r.preco * 30 / (select fator_dias from pl)', 'r.quantidade * r.coef * r.preco * 30 / (select fator_dias from pl) * gf.f');

-- 5. checklist: o prazo de resposta conta do primeiro envio registrado do link, não da finalização
alter table chk add column link_enviado_em timestamptz;
create or replace function chk_registrar_envio(p_id uuid) returns timestamptz language plpgsql security definer set search_path = public as $$
declare c chk; v_prazo int;
begin
  select * into c from chk where id = p_id for update;
  if not found or meu_perfil() not in ('adm_equip','engenheiro','diretor') or not acesso_obra(c.obra_id) then raise exception 'Sem permissão.'; end if;
  if c.status <> 'finalizado' or c.tipo not in ('entrada','saida') or c.validacao <> 'pendente' then return c.enviado_em; end if;
  select chk_prazo_dias into v_prazo from obras where id = c.obra_id;
  -- já houve envio registrado e o prazo dele venceu: validado por falta de resposta, reenviar não reabre
  if c.link_enviado_em is not null and c.enviado_em is not null and now() > c.enviado_em + v_prazo * interval '1 day' then return c.enviado_em; end if;
  perform set_config('app.rpc', '1', true);
  update chk set enviado_em = now(), link_enviado_em = coalesce(link_enviado_em, now()) where id = p_id;
  perform set_config('app.rpc', '', true);
  return now();
end $$;

-- 6. medição de locação gerada de novo: o desconto por parada mecânica calculado pela regra acompanha as horas paradas
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'chk_entrada = excluded.chk_entrada, chk_saida = excluded.chk_saida;',
  'chk_entrada = excluded.chk_entrada, chk_saida = excluded.chk_saida,
                  desc_paradas = case when r.parada_franquia_h is not null then excluded.desc_paradas else equip_medicoes.desc_paradas end,
                  obs = case when r.parada_franquia_h is null then equip_medicoes.obs when excluded.obs is not null then excluded.obs
                             when equip_medicoes.obs like ''Desconto por parada mecânica:%'' then null else equip_medicoes.obs end;');

-- 7. diária dividida entre serviços: a maior parcela fecha o total (dias × diária). As três trocas vão juntas, porque a função só é válida com todas
do $$
declare d text := pg_get_functiondef('equip_fechar_medicao(uuid, date)'::regprocedure); t text[] := array[
  'for r in select x.servico, round(sum(x.f), 4) d from (', 'for r in with y as (select x.servico, sum(x.f) d from (',
  'group by a.data, a.servico) x group by 1 loop', 'group by a.data, a.servico) x group by 1),
        z as (select y.servico, y.d, round(y.d * e.valor, 2) v from y)
        select z.servico, round(z.d, 4) d, z.v + case when row_number() over (order by z.d desc, z.servico) = 1 then round((select sum(y.d) from y) * e.valor, 2) - (select sum(z2.v) from z z2) else 0 end v from z loop',
  'v := round(r.d * e.valor, 2);', 'v := r.v;'];
begin
  for k in 1..3 loop
    if position(t[2 * k - 1] in d) = 0 then raise exception 'trecho não encontrado em equip_fechar_medicao: %', t[2 * k - 1]; end if;
    d := replace(d, t[2 * k - 1], t[2 * k]);
  end loop;
  execute d;
end $$;

-- 8. carreteiro por diária, hora ou viagem: terra e massa no mesmo período ficam numa linha só (uma diária por dia)
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure, 'case when v.unb = ''t·km'' then ''t·km'' else', 'case when (case when v.modal = ''momento'' then v.unb end) = ''t·km'' then ''t·km'' else');
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure, 'group by v.contratada, v.placa, v.forn, v.vid, v.modal, v.unb)', 'group by v.contratada, v.placa, v.forn, v.vid, v.modal, case when v.modal = ''momento'' then v.unb end)');
