-- Ponto e folha configuráveis: percentual da hora extra por tipo de dia, horário padrão por dia da semana
-- e incidências das rubricas (INSS, IRRF, FGTS, DSR, 13º e férias) usadas de fato no cálculo.
-- Com os valores padrão, o resultado da folha é o mesmo de antes.

alter table ponto_config
  add column he_pct_normal numeric not null default 50 check (he_pct_normal >= 0),
  add column he_pct_folga numeric not null default 100 check (he_pct_folga >= 0),
  add column horario_dias jsonb;   -- {"1": {"entrada":"07:00","saida":"17:00","intervalo":60}, ... "6": {...}} (0 = domingo)

alter table folha_rubricas add column inc_dsr boolean not null default false, add column inc_13 boolean not null default false, add column inc_ferias boolean not null default false;
update folha_rubricas set inc_dsr = true where chave in ('he50','he100','noturno');
update folha_rubricas set inc_13 = true, inc_ferias = true where chave in ('he50','he100','noturno','dsr');

-- soma os componentes da folha que têm a incidência pedida marcada na rubrica
create function folha_base(p_inc text, p_vals jsonb) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum((v.value)::numeric), 0)
  from jsonb_each_text(p_vals) v join folha_rubricas r on r.chave = v.key
  where case p_inc when 'inss' then r.inc_inss when 'irrf' then r.inc_irrf when 'fgts' then r.inc_fgts when 'dsr' then r.inc_dsr when '13' then r.inc_13 when 'ferias' then r.inc_ferias else false end
$$;
revoke execute on function folha_base(text, jsonb) from public, anon, authenticated;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('folha_calcular(uuid, date)', 'i folha_itens; v_banco boolean;', 'i folha_itens; v_banco boolean; v_comp jsonb; b_inss numeric; b_irrf numeric; b_fgts numeric;');
-- percentual da hora extra vem da configuração da obra
select pg_temp._troca('folha_calcular(uuid, date)', 'i.v_he50 := round(i.he50_h * hora * 1.5, 2);
    i.v_he100 := round(i.he100_h * hora * 2, 2);',
  'i.v_he50 := round(i.he50_h * hora * (1 + (select k.he_pct_normal from ponto_config k where k.obra_id = p_obra) / 100), 2);
    i.v_he100 := round(i.he100_h * hora * (1 + (select k.he_pct_folga from ponto_config k where k.obra_id = p_obra) / 100), 2);');
select pg_temp._troca('folha_calcular(uuid, date)', 'round(r.a50 * hora * 1.5 + r.a100 * hora * 2, 2)',
  'round(r.a50 * hora * (1 + (select k.he_pct_normal from ponto_config k where k.obra_id = p_obra) / 100) + r.a100 * hora * (1 + (select k.he_pct_folga from ponto_config k where k.obra_id = p_obra) / 100), 2)');
-- DSR sobre as rubricas marcadas com incidência de DSR
select pg_temp._troca('folha_calcular(uuid, date)',
  'i.v_dsr := case when uteis > 0 then round((i.v_he50 + i.v_he100 + i.v_noturno) / uteis * descansos, 2) else 0 end;',
  'i.v_dsr := case when uteis > 0 then round(folha_base(''dsr'', jsonb_build_object(''salario'', i.v_salario, ''insalubridade'', i.v_insalubridade, ''periculosidade'', i.v_periculosidade, ''he50'', i.v_he50, ''he100'', i.v_he100, ''noturno'', i.v_noturno)) / uteis * descansos, 2) else 0 end;');
-- bases de INSS, IRRF e FGTS pelas incidências de cada rubrica
select pg_temp._troca('folha_calcular(uuid, date)',
  'i.inss := folha_inss(base, v_ano);
    i.irrf := folha_irrf(base - i.inss - r.dependentes * par.deducao_dependente, v_ano);',
  'v_comp := jsonb_build_object(''salario'', i.v_salario, ''insalubridade'', i.v_insalubridade, ''periculosidade'', i.v_periculosidade, ''he50'', i.v_he50, ''he100'', i.v_he100,
                                 ''noturno'', i.v_noturno, ''dsr'', i.v_dsr, ''gratificacao'', i.v_gratificacao, ''reembolso'', i.v_reembolso);
    b_inss := folha_base(''inss'', v_comp); b_irrf := folha_base(''irrf'', v_comp); b_fgts := folha_base(''fgts'', v_comp);
    i.inss := folha_inss(b_inss, v_ano);
    i.irrf := folha_irrf(b_irrf - i.inss - r.dependentes * par.deducao_dependente, v_ano);');
select pg_temp._troca('folha_calcular(uuid, date)',
  'i.fgts := round(base * par.fgts_pct / 100, 2);
    i.encargos := i.fgts + round(base * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct + par.prov_ferias_pct + par.prov_13_pct) / 100, 2);
    i.inss_patronal := round(base * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct) / 100, 2);',
  'i.fgts := round(b_fgts * par.fgts_pct / 100, 2);
    i.encargos := i.fgts + round(b_inss * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct) / 100, 2) + round(base * (par.prov_ferias_pct + par.prov_13_pct) / 100, 2);
    i.inss_patronal := round(b_inss * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct) / 100, 2);');

-- média de variáveis para 13º, férias e rescisão: só as rubricas marcadas com reflexo
create or replace function media_variaveis(p_colab uuid, p_ate date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(round(sum(folha_base('13', jsonb_build_object('he50', fi.v_he50, 'he100', fi.v_he100, 'noturno', fi.v_noturno, 'dsr', fi.v_dsr, 'gratificacao', fi.v_gratificacao,
                                                                 'insalubridade', 0, 'periculosidade', 0))) / nullif(count(*), 0), 2), 0)
  from folha_itens fi join ponto_periodos pp on pp.obra_id = fi.obra_id and pp.competencia = fi.competencia and pp.status = 'folha_fechada'
  where fi.colaborador_id = p_colab and fi.competencia < date_trunc('month', p_ate)::date + interval '1 month' and fi.competencia >= date_trunc('month', p_ate)::date - interval '11 months'
    and meu_perfil() in ('dp','diretor')
$$;
