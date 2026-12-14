-- ERP DAS Engenharia · férias, 13º salário e rescisão (pagamentos fora da folha mensal)
--
-- Regra de custo: a folha mensal já provisiona férias (11,11%) e 13º (8,33%) no custo da obra.
-- Por isso o pagamento de férias e de 13º NÃO gera novo custo do principal; entram como custo só os
-- encargos da empresa sobre esses pagamentos. Na rescisão entram aviso prévio indenizado, multa do FGTS e encargos.
-- O saldo de salário e as horas do período do desligamento continuam saindo pela folha mensal (proporcional).

create table folha_eventos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id),
  colaborador_id uuid not null references colaboradores(id),
  tipo text not null check (tipo in ('ferias','decimo1','decimo2','rescisao')),
  competencia date not null check (extract(day from competencia) = 1),
  data_ref date not null,                -- início do gozo, data de pagamento do 13º ou data de demissão
  parametros jsonb not null default '{}',
  rubricas jsonb not null default '[]',  -- [{r: rubrica, v: valor, t: 'p' provento | 'd' desconto | 'i' informativo}]
  bruto numeric not null default 0, inss numeric not null default 0, irrf numeric not null default 0,
  descontos numeric not null default 0, ajuste numeric not null default 0, ajuste_motivo text,
  liquido numeric not null default 0, fgts numeric not null default 0, encargos numeric not null default 0,
  custo numeric not null default 0,
  status text not null default 'calculado' check (status in ('calculado','aprovado','pago','cancelado')),
  exemplo boolean not null default false,
  criado_por text default meu_nome(), criado_em timestamptz not null default now(),
  aprovado_por text, aprovado_em timestamptz, pago_em date, motivo text
);
create index on folha_eventos (obra_id, tipo, competencia);
alter table folha_eventos enable row level security;
revoke all on folha_eventos from anon;
grant select on folha_eventos to authenticated;
create policy sel on folha_eventos for select to authenticated
  using ((eh('diretor','dp') and acesso_pessoal(obra_id)) or (eh('financeiro') and status in ('aprovado','pago')));
create trigger trg_audit after insert or update or delete on folha_eventos for each row execute function fn_audit();

-- meses com 15 dias ou mais de contrato dentro do intervalo, por mês civil (avos de 13º)
create function avos_civis(p_ini date, p_fim date) returns int
language sql immutable as $$
  select count(*)::int from generate_series(date_trunc('month', p_ini), date_trunc('month', p_fim), '1 month') m
  where least(p_fim, (m + interval '1 month - 1 day')::date) - greatest(p_ini, m::date) + 1 >= 15
$$;

create function evento_base(p_colab uuid, p_ano int, out col colaboradores, out sal numeric, out dep int, out par folha_parametros)
language plpgsql stable security definer set search_path = public as $$
begin
  if meu_perfil() not in ('dp','diretor') then raise exception 'Só o DP ou o diretor calcula férias, 13º e rescisão.'; end if;
  select * into col from colaboradores where id = p_colab;
  if not found or not acesso_pessoal(col.obra_id) then raise exception 'Colaborador não encontrado.'; end if;
  if col.admissao is null then raise exception 'Colaborador sem admissão finalizada.'; end if;
  select salario, dependentes into sal, dep from colaborador_privado where colaborador_id = p_colab;
  if coalesce(sal, 0) <= 0 then raise exception 'Colaborador sem salário cadastrado.'; end if;
  select * into par from folha_parametros where ano = p_ano;
  if not found then raise exception 'Cadastre os parâmetros e as tabelas de INSS e IRRF de %.', p_ano; end if;
end $$;

-- ---------------------------------------------------------------- férias
create function ferias_calcular(p_colab uuid, p_inicio date, p_dias int, p_abono int default 0, p_media numeric default 0) returns uuid
language plpgsql security definer set search_path = public as $$
declare b record; ano int := extract(year from p_inicio); v_fer numeric; v_med numeric; terco numeric; v_ab numeric; terco_ab numeric;
        base numeric; v_inss numeric; v_irrf numeric; v_fgts numeric; v_enc numeric; nid uuid; completos int; gozadas int; media numeric := coalesce(p_media, 0);
begin
  select * into b from evento_base(p_colab, ano);
  if (b.col).situacao <> 'ativo' then raise exception 'Só colaborador ativo entra em férias.'; end if;
  if p_dias < 5 or p_dias + coalesce(p_abono, 0) > 30 or coalesce(p_abono, 0) > 10 or coalesce(p_abono, 0) < 0 then
    raise exception 'Dias inválidos: mínimo de 5 dias de gozo, abono de até 10 dias e total de até 30 dias.'; end if;
  completos := extract(year from age(p_inicio, (b.col).admissao));
  select count(*) into gozadas from folha_eventos where colaborador_id = p_colab and tipo = 'ferias' and status in ('aprovado','pago');
  if completos - gozadas < 1 then raise exception 'O colaborador ainda não tem período aquisitivo completo de férias a gozar.'; end if;
  if exists (select 1 from folha_eventos where colaborador_id = p_colab and tipo = 'ferias' and status = 'calculado') then
    raise exception 'Já existe um cálculo de férias em aberto para este colaborador.'; end if;

  v_fer := round(b.sal / 30 * p_dias, 2);
  v_med := round(media / 30 * p_dias, 2);
  terco := round((v_fer + v_med) / 3, 2);
  v_ab := round((b.sal + media) / 30 * coalesce(p_abono, 0), 2);
  terco_ab := round(v_ab / 3, 2);
  base := v_fer + v_med + terco;                       -- abono pecuniário não é base de INSS nem de IRRF
  v_inss := folha_inss(base, ano);
  v_irrf := folha_irrf(base - v_inss - b.dep * (b.par).deducao_dependente, ano);
  v_fgts := round(base * (b.par).fgts_pct / 100, 2);
  v_enc := v_fgts + round(base * ((b.par).inss_patronal_pct + (b.par).rat_pct + (b.par).terceiros_pct) / 100, 2);
  insert into folha_eventos (obra_id, colaborador_id, tipo, competencia, data_ref, parametros, rubricas, bruto, inss, irrf, liquido, fgts, encargos, custo, exemplo)
  values ((b.col).obra_id, p_colab, 'ferias', date_trunc('month', p_inicio)::date, p_inicio,
    jsonb_build_object('dias', p_dias, 'abono', coalesce(p_abono, 0), 'media', media, 'fim', p_inicio + p_dias - 1, 'salario', b.sal),
    (select jsonb_agg(jsonb_build_object('r', r, 'v', v, 't', t)) from (values
      ('Férias (' || p_dias || ' dias)', v_fer, 'p'), ('Média de variáveis nas férias', v_med, 'p'), ('1/3 constitucional', terco, 'p'),
      ('Abono pecuniário (' || coalesce(p_abono, 0) || ' dias)', v_ab, 'p'), ('1/3 sobre o abono', terco_ab, 'p'),
      ('INSS', v_inss, 'd'), ('IRRF', v_irrf, 'd')) x(r, v, t) where v <> 0),
    base + v_ab + terco_ab, v_inss, v_irrf, base + v_ab + terco_ab - v_inss - v_irrf, v_fgts, v_enc, v_enc, (b.par).exemplo)
  returning id into nid;
  return nid;
end $$;

-- ---------------------------------------------------------------- 13º salário (1ª parcela até 30/11; 2ª até 20/12)
create function decimo_gerar(p_obra uuid, p_ano int, p_parcela int, p_data date) returns int
language plpgsql security definer set search_path = public as $$
declare r record; b record; n int := 0; avos int; v13 numeric; adiant numeric; v_inss numeric; v_irrf numeric; v_fgts numeric; v_enc numeric; t text := 'decimo' || p_parcela;
begin
  if meu_perfil() not in ('dp','diretor') or not acesso_pessoal(p_obra) then raise exception 'Só o DP ou o diretor gera o 13º.'; end if;
  if p_parcela not in (1, 2) or extract(year from p_data) <> p_ano then raise exception 'Parcela ou data de pagamento inválida para %.', p_ano; end if;
  for r in select id from colaboradores c where c.obra_id = p_obra and c.situacao = 'ativo' and c.admissao <= make_date(p_ano, 12, 31)
           and not exists (select 1 from folha_eventos e where e.colaborador_id = c.id and e.tipo = t and e.status <> 'cancelado' and extract(year from e.data_ref) = p_ano)
  loop
    select * into b from evento_base(r.id, p_ano);
    avos := avos_civis(greatest((b.col).admissao, make_date(p_ano, 1, 1)), make_date(p_ano, 12, 31));
    if avos = 0 then continue; end if;
    v13 := round(b.sal * avos / 12, 2);
    if p_parcela = 1 then
      v_fgts := round(v13 / 2 * (b.par).fgts_pct / 100, 2);
      insert into folha_eventos (obra_id, colaborador_id, tipo, competencia, data_ref, parametros, rubricas, bruto, liquido, fgts, encargos, custo, exemplo)
      values (p_obra, r.id, t, date_trunc('month', p_data)::date, p_data, jsonb_build_object('avos', avos, 'salario', b.sal),
        jsonb_build_array(jsonb_build_object('r', '1ª parcela do 13º (' || avos || '/12)', 'v', round(v13 / 2, 2), 't', 'p')),
        round(v13 / 2, 2), round(v13 / 2, 2), v_fgts, v_fgts, v_fgts, (b.par).exemplo);
    else
      select coalesce(sum(bruto), 0) into adiant from folha_eventos where colaborador_id = r.id and tipo = 'decimo1' and status in ('aprovado','pago') and extract(year from data_ref) = p_ano;
      v_inss := folha_inss(v13, p_ano);
      v_irrf := folha_irrf(v13 - v_inss - b.dep * (b.par).deducao_dependente, p_ano);     -- tributação exclusiva sobre o total do 13º
      v_fgts := round((v13 - adiant) * (b.par).fgts_pct / 100, 2);
      v_enc := v_fgts + round(v13 * ((b.par).inss_patronal_pct + (b.par).rat_pct + (b.par).terceiros_pct) / 100, 2);
      insert into folha_eventos (obra_id, colaborador_id, tipo, competencia, data_ref, parametros, rubricas, bruto, inss, irrf, descontos, liquido, fgts, encargos, custo, exemplo)
      values (p_obra, r.id, t, date_trunc('month', p_data)::date, p_data, jsonb_build_object('avos', avos, 'salario', b.sal),
        (select jsonb_agg(jsonb_build_object('r', rb, 'v', v, 't', tp)) from (values
          ('13º salário (' || avos || '/12)', v13, 'p'), ('Adiantamento da 1ª parcela', adiant, 'd'), ('INSS', v_inss, 'd'), ('IRRF', v_irrf, 'd')) x(rb, v, tp) where v <> 0),
        v13, v_inss, v_irrf, adiant, v13 - adiant - v_inss - v_irrf, v_fgts, v_enc, v_enc, (b.par).exemplo);
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- rescisão (verbas rescisórias)
create function rescisao_calcular(p_colab uuid, p_data date, p_tipo text, p_aviso_trabalhado boolean default false,
                                  p_saldo_fgts numeric default 0, p_media numeric default 0) returns uuid
language plpgsql security definer set search_path = public as $$
declare b record; ano int; anos int; aviso_dias int := 0; proj date; id_age interval; vencidas int; gozadas int; meses int; avos int := 0; y int;
        rem numeric; v_aviso numeric; v13 numeric := 0; v_fv numeric; v_fp numeric := 0; terco numeric; multa numeric := 0; adiant numeric := 0;
        v_inss numeric; v_irrf numeric; v_fgts numeric; v_enc numeric; v_bruto numeric; nid uuid;
begin
  if p_tipo not in ('sem_justa_causa','pedido','justa_causa','acordo') then raise exception 'Tipo de rescisão inválido.'; end if;
  ano := extract(year from p_data);
  select * into b from evento_base(p_colab, ano);
  if (b.col).situacao not in ('ativo','desligado') or p_data < (b.col).admissao then raise exception 'Data de demissão inválida para este colaborador.'; end if;
  if (b.col).demissao is not null and (b.col).demissao <> p_data then raise exception 'O colaborador já está desligado em outra data.'; end if;
  if exists (select 1 from folha_eventos where colaborador_id = p_colab and tipo = 'rescisao' and status <> 'cancelado') then
    raise exception 'Já existe rescisão para este colaborador.'; end if;
  if p_tipo in ('sem_justa_causa','acordo') and coalesce(p_saldo_fgts, 0) <= 0 then
    raise exception 'Informe o saldo do FGTS para fins rescisórios (base da multa).'; end if;
  rem := b.sal + coalesce(p_media, 0);
  anos := extract(year from age(p_data, (b.col).admissao));
  if not coalesce(p_aviso_trabalhado, false) then
    aviso_dias := case p_tipo when 'sem_justa_causa' then least(30 + 3 * anos, 90) when 'acordo' then least(30 + 3 * anos, 90) / 2 else 0 end;
  end if;
  proj := p_data + aviso_dias;                         -- o aviso indenizado projeta o contrato para 13º e férias
  id_age := age(proj + 1, (b.col).admissao);
  select count(*) into gozadas from folha_eventos where colaborador_id = p_colab and tipo = 'ferias' and status in ('aprovado','pago');
  vencidas := greatest(extract(year from id_age)::int - gozadas, 0);
  meses := least(extract(month from id_age)::int + case when extract(day from id_age) >= 15 then 1 else 0 end, 12);

  v_aviso := round(rem / 30 * aviso_dias, 2);
  v_fv := round(rem * vencidas, 2);
  if p_tipo <> 'justa_causa' then
    v_fp := round(rem * meses / 12, 2);
    -- 13º proporcional: soma os avos de cada ano entre a demissão e a data projetada, exceto ano com 13º já quitado
    for y in extract(year from p_data)::int .. extract(year from proj)::int loop
      if not exists (select 1 from folha_eventos where colaborador_id = p_colab and tipo = 'decimo2' and status in ('aprovado','pago') and extract(year from data_ref) = y) then
        avos := avos + avos_civis(greatest((b.col).admissao, make_date(y, 1, 1)), least(proj, make_date(y, 12, 31)));
        select adiant + coalesce(sum(bruto), 0) into adiant from folha_eventos where colaborador_id = p_colab and tipo = 'decimo1' and status in ('aprovado','pago') and extract(year from data_ref) = y;
      end if;
    end loop;
    v13 := round(rem * avos / 12, 2);
  end if;
  terco := round((v_fv + v_fp) / 3, 2);
  multa := round(coalesce(p_saldo_fgts, 0) * case p_tipo when 'sem_justa_causa' then 0.4 when 'acordo' then 0.2 else 0 end, 2);
  -- INSS e IRRF só sobre o 13º (tributação exclusiva); férias indenizadas e aviso indenizado tratados como não tributáveis
  v_inss := folha_inss(v13, ano);
  v_irrf := folha_irrf(v13 - v_inss - b.dep * (b.par).deducao_dependente, ano);
  v_fgts := round((v_aviso + v13) * (b.par).fgts_pct / 100, 2);
  v_enc := v_fgts + round(v13 * ((b.par).inss_patronal_pct + (b.par).rat_pct + (b.par).terceiros_pct) / 100, 2);
  v_bruto := v_aviso + v13 + v_fv + v_fp + terco;
  insert into folha_eventos (obra_id, colaborador_id, tipo, competencia, data_ref, parametros, rubricas, bruto, inss, irrf, descontos, liquido, fgts, encargos, custo, exemplo)
  values ((b.col).obra_id, p_colab, 'rescisao', date_trunc('month', p_data)::date, p_data,
    jsonb_build_object('tipo', p_tipo, 'aviso_trabalhado', coalesce(p_aviso_trabalhado, false), 'aviso_dias', aviso_dias, 'saldo_fgts', coalesce(p_saldo_fgts, 0),
                       'media', coalesce(p_media, 0), 'salario', b.sal, 'ferias_vencidas', vencidas, 'ferias_avos', meses, 'avos_13', avos, 'projecao', proj),
    coalesce((select jsonb_agg(jsonb_build_object('r', r, 'v', v, 't', t)) from (values
      ('Aviso prévio indenizado (' || aviso_dias || ' dias)', v_aviso, 'p'), ('13º salário proporcional (' || avos || '/12)', v13, 'p'),
      ('Férias vencidas (' || vencidas || ' período(s))', v_fv, 'p'), ('Férias proporcionais (' || meses || '/12)', v_fp, 'p'), ('1/3 constitucional sobre férias', terco, 'p'),
      ('Adiantamento de 13º já pago', adiant, 'd'), ('INSS sobre o 13º', v_inss, 'd'), ('IRRF sobre o 13º', v_irrf, 'd'),
      ('Multa do FGTS (depositada na conta vinculada)', multa, 'i')) x(r, v, t) where v <> 0), '[]'),
    v_bruto, v_inss, v_irrf, adiant, v_bruto - v_inss - v_irrf - adiant, v_fgts, v_enc, v_aviso + multa + v_enc, (b.par).exemplo)
  returning id into nid;
  return nid;
end $$;

-- ajuste manual do DP antes de aprovar (soma ou desconta do líquido e do custo), com motivo
create function evento_ajustar(p_id uuid, p_valor numeric, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare e folha_eventos;
begin
  select * into e from folha_eventos where id = p_id for update;
  if not found or meu_perfil() not in ('dp','diretor') or not acesso_pessoal(e.obra_id) then raise exception 'Cálculo não encontrado.'; end if;
  if e.status <> 'calculado' then raise exception 'Só é possível ajustar antes da aprovação.'; end if;
  if coalesce(p_valor, 0) <> 0 and coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo do ajuste.'; end if;
  update folha_eventos set liquido = liquido - ajuste + coalesce(p_valor, 0), custo = custo - ajuste + coalesce(p_valor, 0),
         ajuste = coalesce(p_valor, 0), ajuste_motivo = nullif(trim(p_motivo), '') where id = p_id;
end $$;

create function evento_transicao(p_id uuid, p_acao text, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare e folha_eventos; col colaboradores; p perfil_t := meu_perfil(); fim date; rot text; d date; aviso numeric;
begin
  select * into e from folha_eventos where id = p_id for update;
  if not found or not (acesso_pessoal(e.obra_id) or acesso_obra(e.obra_id)) then raise exception 'Cálculo não encontrado.'; end if;
  select * into col from colaboradores where id = e.colaborador_id;
  if p_acao = 'cancelar' and e.status = 'calculado' and p in ('dp','diretor') then
    update folha_eventos set status = 'cancelado', motivo = p_motivo where id = p_id;
    return 'cancelado';
  elsif p_acao = 'pagar' and e.status = 'aprovado' and p in ('financeiro','dp','diretor') then
    update folha_eventos set status = 'pago', pago_em = current_date where id = p_id;
    return 'pago';
  elsif p_acao = 'aprovar' and e.status = 'calculado' and p in ('dp','diretor') then
    if e.exemplo then raise exception 'Cálculo feito com tabelas de EXEMPLO. Confira INSS, IRRF e encargos do ano, desmarque "exemplo" e calcule de novo.'; end if;
    fim := (e.competencia + interval '1 month - 1 day')::date;
    if e.custo <> 0 and mes_fechado(e.obra_id, fim) then raise exception 'O RD deste mês já está fechado; peça ao diretor para reabrir antes de aprovar.'; end if;
    rot := case e.tipo when 'ferias' then 'Férias' when 'rescisao' then 'Rescisão' else '13º salário' end || ' · ' || to_char(e.competencia, 'MM/YYYY');
    perform set_config('app.rpc', '1', true);
    aviso := case when e.tipo = 'rescisao' then coalesce((select sum((x->>'v')::numeric) from jsonb_array_elements(e.rubricas) x where x->>'r' like 'Aviso prévio%'), 0) else 0 end;
    if aviso + e.ajuste <> 0 then
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
      values (e.obra_id, fim, col.servico, case col.tipo when 'direto' then 'CC0031' else 'CC0001' end, 'folha', rot || ' · aviso prévio indenizado e ajustes', aviso + e.ajuste, 'EVT ' || left(e.id::text, 8));
    end if;
    if e.custo - aviso - e.ajuste <> 0 then
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
      values (e.obra_id, fim, col.servico, case col.tipo when 'direto' then 'CC0032' else 'CC0002' end, 'folha', rot || ' · encargos' || case when e.tipo = 'rescisao' then ' e multa do FGTS' else '' end,
              e.custo - aviso - e.ajuste, 'EVT ' || left(e.id::text, 8));
    end if;
    if e.tipo = 'ferias' then      -- marca os dias de gozo no ponto (FE), onde o período ainda está aberto e sem lançamento
      for d in select g::date from generate_series(e.data_ref, (e.parametros->>'fim')::date, '1 day') g loop
        if not ponto_travado(e.obra_id, d) and (col.demissao is null or d <= col.demissao) then
          insert into ponto_dias (obra_id, colaborador_id, data, tipo, lancado_por) values (e.obra_id, e.colaborador_id, d, 'FE', 'Férias aprovadas')
          on conflict (colaborador_id, data) do update set tipo = 'FE', entrada = null, saida = null;
        end if;
      end loop;
    elsif e.tipo = 'rescisao' then
      if col.situacao = 'ativo' then
        update colaboradores set situacao = 'desligado', demissao = e.data_ref, motivo = 'Rescisão: ' || (e.parametros->>'tipo') where id = e.colaborador_id;
      end if;
      -- 13º ainda não aprovado do desligado é substituído pelo 13º proporcional da rescisão
      update folha_eventos set status = 'cancelado', motivo = 'Substituído pela rescisão' where colaborador_id = e.colaborador_id and tipo in ('decimo1','decimo2') and status = 'calculado';
    end if;
    update folha_eventos set status = 'aprovado', aprovado_por = meu_nome(), aprovado_em = now() where id = p_id;
    perform set_config('app.rpc', '', true);
    return 'aprovado';
  end if;
  raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, e.status;
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function avos_civis(date, date), ferias_calcular(uuid, date, int, int, numeric), decimo_gerar(uuid, int, int, date),
  rescisao_calcular(uuid, date, text, boolean, numeric, numeric), evento_ajustar(uuid, numeric, text), evento_transicao(uuid, text, text) to authenticated;

-- a folha mensal deixa de pagar os dias de férias (pagos no recibo de férias) e de afastamento pelo INSS
create or replace function folha_calcular(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date; v_ano int := extract(year from p_comp); pr record; par folha_parametros;
        r record; uteis int; descansos int; hora numeric; base numeric; n int := 0; dias numeric; i folha_itens;
begin
  if meu_perfil() not in ('dp','diretor') then raise exception 'Só o DP ou o diretor calcula a folha.'; end if;
  if coalesce((select status from ponto_periodos where obra_id = p_obra and competencia = c), 'aberto') <> 'aprovado' then
    raise exception 'A folha só é calculada com o ponto do período aprovado pelo engenheiro (e ainda não fechada).'; end if;
  select * into par from folha_parametros where folha_parametros.ano = v_ano;
  if not found then raise exception 'Cadastre os parâmetros e as tabelas de INSS e IRRF de %.', v_ano; end if;
  select * into pr from ponto_periodo(p_obra, c);
  select count(*) filter (where not folga), count(*) filter (where folga) into uteis, descansos
  from (select extract(dow from d) = 0 or exists (select 1 from feriados f where f.data = d::date and (f.obra_id is null or f.obra_id = p_obra)) folga
        from generate_series(pr.ini, pr.fim, '1 day') d) x;
  delete from folha_itens where obra_id = p_obra and competencia = c;

  for r in
    select col.id, pv.salario, pv.dependentes, col.admissao, col.demissao,
           coalesce(sum(pd.he50), 0) he50, coalesce(sum(pd.he100), 0) he100,
           coalesce(sum(pd.he50_acima + pd.he100_acima), 0) acima,
           count(*) filter (where pd.tipo = 'F') faltas,
           count(*) filter (where pd.tipo in ('FE','P')) afastado
    from colaboradores col
    join colaborador_privado pv on pv.colaborador_id = col.id
    left join ponto_dias pd on pd.colaborador_id = col.id and pd.data between pr.ini and pr.fim
    where col.obra_id = p_obra and col.situacao in ('ativo','desligado')
      and col.admissao <= pr.fim and (col.demissao is null or col.demissao >= pr.ini)
    group by col.id, pv.salario, pv.dependentes
  loop
    i := null;
    i.obra_id := p_obra; i.competencia := c; i.colaborador_id := r.id; i.salario_base := r.salario; i.faltas := r.faltas;
    dias := case when r.admissao <= pr.ini and (r.demissao is null or r.demissao >= pr.fim) then 30
                 else least(30, least(coalesce(r.demissao, pr.fim), pr.fim) - greatest(r.admissao, pr.ini) + 1) end;
    i.dias_pagos := greatest(dias - r.faltas - r.afastado, 0);
    hora := r.salario / 220;
    i.he50_h := r.he50 + coalesce((select sum(quantidade) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'he50'), 0);
    i.he100_h := r.he100 + coalesce((select sum(quantidade) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'he100'), 0);
    i.acima_h := r.acima;
    i.v_salario := round(r.salario / 30 * i.dias_pagos, 2);
    i.v_he50 := round(i.he50_h * hora * 1.5, 2);
    i.v_he100 := round(i.he100_h * hora * 2, 2);
    i.v_dsr := case when uteis > 0 then round((i.v_he50 + i.v_he100) / uteis * descansos, 2) else 0 end;
    i.v_gratificacao := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'gratificacao'), 0);
    i.v_reembolso := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'reembolso'), 0);
    i.v_desconto := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'desconto'), 0);
    base := i.v_salario + i.v_he50 + i.v_he100 + i.v_dsr + i.v_gratificacao;
    i.bruto := base + i.v_reembolso;
    i.inss := folha_inss(base, v_ano);
    i.irrf := folha_irrf(base - i.inss - r.dependentes * par.deducao_dependente, v_ano);
    i.liquido := i.bruto - i.inss - i.irrf - i.v_desconto;
    i.fgts := round(base * par.fgts_pct / 100, 2);
    i.encargos := i.fgts + round(base * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct + par.prov_ferias_pct + par.prov_13_pct) / 100, 2);
    i.custo_total := i.bruto + i.encargos;
    i.exemplo := par.exemplo;
    insert into folha_itens values (i.*);
    n := n + 1;
  end loop;
  return n;
end $$;

-- o financeiro precisa do nome do colaborador nos recibos que vai pagar (regra adicional, soma-se à existente)
create policy sel_financeiro_recibos on colaboradores for select to authenticated
  using (eh('financeiro') and exists (select 1 from folha_eventos e where e.colaborador_id = id and e.status in ('aprovado','pago')));
