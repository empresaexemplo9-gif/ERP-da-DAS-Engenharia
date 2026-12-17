-- Pessoal: quadro por função previsto × pago, comparativo por colaborador (serviço, dias, horas extras),
-- horas extras previstas × realizadas por mês e estimativa do custo de pessoal enquanto a folha do mês não fecha.

-- 1. por função: quantidade, salário, horas extras e encargos, previsto (plano aprovado, mês cheio) × pago (folha do mês)
create function pessoal_quadro_funcao(p_obra uuid, p_comp date) returns table (funcao text, prev_pessoas numeric, pago_pessoas int, prev_salario numeric, pago_salario numeric,
  prev_he numeric, pago_he numeric, prev_encargos numeric, pago_encargos numeric, prev_total numeric, pago_total numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  pl as (select p.id from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = 'aprovado' order by p.versao desc limit 1),
  -- a função é o nome do vínculo; sem vínculo, o texto depois do último " · " da descrição da linha
  r as (select coalesce((select f.nome from plan_recurso_vinculo v join funcoes f on f.id = v.funcao_id where v.plan_recurso_id = x.id), trim(regexp_replace(x.descricao, '^.* · ', ''))) fn,
               x.descricao d, x.quantidade q, x.custo_30d v
        from v_plan_recursos x where x.plan_id = (select id from pl) and x.tipo = 'mao_de_obra'),
  prev as (select lower(r.fn) k, max(r.fn) fn,
                  sum(r.q) filter (where r.d !~* 'leis sociais|encargos|horas extras') pessoas,
                  sum(r.v) filter (where r.d !~* 'leis sociais|encargos|horas extras') sal,
                  sum(r.v) filter (where r.d ~* 'horas extras' and r.d !~* 'leis sociais|encargos') he,
                  sum(r.v) filter (where r.d ~* 'leis sociais|encargos') enc
           from r group by 1),
  pg as (select lower(coalesce(f.nome, 'Sem função')) k, max(coalesce(f.nome, 'Sem função')) fn, count(*)::int n,
                sum(fi.v_salario + fi.v_insalubridade + fi.v_periculosidade + fi.v_gratificacao) sal, sum(fi.v_he50 + fi.v_he100 + fi.v_noturno + fi.v_dsr) he, sum(fi.encargos) enc
         from folha_itens fi join colaboradores co on co.id = fi.colaborador_id left join funcoes f on f.id = co.funcao_id, c
         where fi.obra_id = p_obra and fi.competencia = c.comp group by 1)
  select coalesce(pg.fn, prev.fn), coalesce(prev.pessoas, 0), coalesce(pg.n, 0), round(coalesce(prev.sal, 0), 2), round(coalesce(pg.sal, 0), 2), round(coalesce(prev.he, 0), 2), round(coalesce(pg.he, 0), 2),
         round(coalesce(prev.enc, 0), 2), round(coalesce(pg.enc, 0), 2),
         round(coalesce(prev.sal, 0) + coalesce(prev.he, 0) + coalesce(prev.enc, 0), 2), round(coalesce(pg.sal, 0) + coalesce(pg.he, 0) + coalesce(pg.enc, 0), 2)
  from prev full join pg on pg.k = prev.k
  where meu_perfil() in ('diretor','dp') and acesso_pessoal(p_obra)
  order by 1
$$;

-- 2. por colaborador no período de ponto: serviços, dias e horas extras (sem valores em reais)
create function pessoal_colaborador_mes(p_obra uuid, p_comp date) returns table (colaborador_id uuid, chapa text, nome text, funcao text, tipo text, servicos text, dias int, faltas int,
  he50 numeric, he100 numeric, acima numeric)
language sql stable security definer set search_path = public as $$
  select co.id, co.chapa, co.nome, f.nome, co.tipo, string_agg(distinct coalesce(pd.servico, co.servico), ', '),
         (count(*) filter (where pd.tipo in ('T','DT')))::int, (count(*) filter (where pd.tipo = 'F'))::int,
         coalesce(sum(pd.he50), 0), coalesce(sum(pd.he100), 0), coalesce(sum(pd.he50_acima + pd.he100_acima), 0)
  from ponto_periodo(p_obra, date_trunc('month', p_comp)::date) pr
  join ponto_dias pd on pd.obra_id = p_obra and pd.data between pr.ini and pr.fim
  join colaboradores co on co.id = pd.colaborador_id left join funcoes f on f.id = co.funcao_id
  where (acesso_pessoal(p_obra) or (meu_perfil() = 'engenheiro' and acesso_obra(p_obra)))
  group by co.id, co.chapa, co.nome, f.nome, co.tipo order by co.nome
$$;

-- 3. horas extras previstas no plano × realizadas no ponto, mês a mês
create function he_prevista_real(p_obra uuid, p_ano int) returns table (mes int, previstas numeric, realizadas numeric, acima numeric)
language sql stable security definer set search_path = public as $$
  with pl as (select p.id from planejamentos p where p.obra_id = p_obra and p.ano = p_ano and p.status = 'aprovado' order by p.versao desc limit 1),
  pv as (select d.mes, sum(r.quantidade * r.he_dia * coalesce(nullif(d.dias_trab, 0), coalesce(s.quantidade / nullif(s.producao_dia, 0), 0) * d.pct_custo / 100)) h
         from plan_servicos s join plan_recursos r on r.plan_servico_id = s.id join plan_dist d on d.plan_servico_id = s.id
         where s.plan_id = (select id from pl) and r.tipo = 'mao_de_obra' and coalesce(r.he_dia, 0) > 0 group by 1),
  rl as (select extract(month from pd.data)::int mes, sum(pd.he50 + pd.he100) h, sum(pd.he50_acima + pd.he100_acima) a
         from ponto_dias pd where pd.obra_id = p_obra and extract(year from pd.data) = p_ano group by 1)
  select m, round(coalesce(pv.h, 0), 1), coalesce(rl.h, 0), coalesce(rl.a, 0)
  from generate_series(1, 12) m left join pv on pv.mes = m left join rl on rl.mes = m
  where (acesso_pessoal(p_obra) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(p_obra))) and (coalesce(pv.h, 0) <> 0 or coalesce(rl.h, 0) <> 0)
  order by 1
$$;

-- 4. enquanto a folha do mês não fecha: estimativa do custo de pessoal (salários + horas extras do ponto + leis sociais do plano)
create function folha_estimativa(p_obra uuid, p_comp date) returns jsonb
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  pr as (select * from c, ponto_periodo(p_obra, c.comp)),
  st as (select coalesce((select status from ponto_periodos pp, c where pp.obra_id = p_obra and pp.competencia = c.comp), 'aberto') s),
  ls as (select coalesce((select p.leis_sociais_pct from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = 'aprovado' order by p.versao desc limit 1), 0) pct),
  base as (select co.id, cp.salario,
                  (select coalesce(sum(pd.he50), 0) from ponto_dias pd, pr where pd.colaborador_id = co.id and pd.obra_id = p_obra and pd.data between pr.ini and pr.fim) h50,
                  (select coalesce(sum(pd.he100), 0) from ponto_dias pd, pr where pd.colaborador_id = co.id and pd.obra_id = p_obra and pd.data between pr.ini and pr.fim) h100
           from colaboradores co join colaborador_privado cp on cp.colaborador_id = co.id, pr
           where co.obra_id = p_obra and co.situacao = 'ativo' and (co.admissao is null or co.admissao <= pr.fim)),
  t as (select count(*) n, coalesce(sum(salario), 0) sal, coalesce(sum(salario / 220 * 1.5 * h50 + salario / 220 * 2 * h100), 0) he from base)
  select case when (select s from st) = 'folha_fechada' then jsonb_build_object('folha_fechada', true)
              else jsonb_build_object('folha_fechada', false, 'pessoas', t.n, 'salarios', round(t.sal, 2), 'horas_extras', round(t.he, 2), 'leis_sociais_pct', (select pct from ls),
                                      'encargos', round((t.sal + t.he) * (select pct from ls) / 100, 2), 'total', round((t.sal + t.he) * (1 + (select pct from ls) / 100), 2)) end
  from t where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

revoke execute on function pessoal_quadro_funcao(uuid, date), pessoal_colaborador_mes(uuid, date), he_prevista_real(uuid, int), folha_estimativa(uuid, date) from public, anon;
grant execute on function pessoal_quadro_funcao(uuid, date), pessoal_colaborador_mes(uuid, date), he_prevista_real(uuid, int), folha_estimativa(uuid, date) to authenticated;
