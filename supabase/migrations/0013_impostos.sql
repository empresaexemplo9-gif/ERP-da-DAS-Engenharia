-- ERP DAS Engenharia · M9 Impostos
-- Módulo separado e configurável, porque o imposto varia por obra e por município. Toda alíquota tem vigência.
-- A obra passa a usar o módulo quando tem ao menos um município configurado; até lá vale o percentual do planejamento.

create table imp_municipios (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  municipio text not null,
  iss_aliquota numeric not null check (iss_aliquota >= 0 and iss_aliquota <= 100),
  deducao_materiais_pct numeric not null default 0 check (deducao_materiais_pct >= 0 and deducao_materiais_pct <= 100),  -- % da base deduzida como material (quando a lei municipal permite)
  participacao_pct numeric not null default 100 check (participacao_pct > 0 and participacao_pct <= 100),               -- parte do faturamento da obra neste município
  dia_vencimento int not null default 10 check (dia_vencimento between 1 and 28),
  vigencia_ini date not null default '2000-01-01', vigencia_fim date
);

create table imp_federais (
  id uuid primary key default gen_random_uuid(),
  tipo_obra text not null check (tipo_obra in ('obra','projeto')),
  descricao text not null,
  aliquota numeric not null check (aliquota >= 0 and aliquota <= 100),
  dia_vencimento int not null default 25 check (dia_vencimento between 1 and 28),
  vigencia_ini date not null default '2000-01-01', vigencia_fim date
);

create table imp_retencoes (
  id uuid primary key default gen_random_uuid(),
  cliente text,                                   -- vazio = vale para qualquer cliente
  tributo text not null check (tributo in ('iss','inss','ir','pcc')),
  aliquota numeric not null check (aliquota >= 0 and aliquota <= 100),
  base_pct numeric not null default 100 check (base_pct > 0 and base_pct <= 100),   -- % do valor da NF que é base da retenção
  vigencia_ini date not null default '2000-01-01', vigencia_fim date
);

do $$ declare t text; begin
  foreach t in array array['imp_municipios','imp_federais','imp_retencoes'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    execute format('create policy esc on %I for all to authenticated using (eh(''financeiro'',''diretor'')) with check (eh(''financeiro'',''diretor''))', t);
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;
create policy sel on imp_municipios for select to authenticated using (eh('financeiro','diretor') or (eh('engenheiro') and acesso_obra(obra_id)));
create policy sel on imp_federais for select to authenticated using (eh('financeiro','diretor','engenheiro'));
create policy sel on imp_retencoes for select to authenticated using (eh('financeiro','diretor'));

-- referência gerencial informada pelo diretor (seção 12.1): ISS + 6,73% em obras e ISS + 14,53% em projetos.
-- A abertura por tributo e as regras exatas devem ser validadas com a contabilidade.
insert into imp_federais (tipo_obra, descricao, aliquota) values
  ('obra', 'Tributos federais sobre o faturamento (referência gerencial)', 6.73),
  ('projeto', 'Tributos federais sobre o faturamento (referência gerencial)', 14.53);

-- alíquota efetiva sobre o faturamento da obra numa data
create function imposto_pct(p_obra uuid, p_data date) returns numeric
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from imp_municipios where obra_id = p_obra) then
    coalesce((select sum(participacao_pct / 100 * iss_aliquota * (1 - deducao_materiais_pct / 100)) from imp_municipios
              where obra_id = p_obra and vigencia_ini <= p_data and (vigencia_fim is null or vigencia_fim >= p_data)), 0)
    + coalesce((select sum(f.aliquota) from imp_federais f join obras o on o.tipo = f.tipo_obra
                where o.id = p_obra and f.vigencia_ini <= p_data and (f.vigencia_fim is null or f.vigencia_fim >= p_data)), 0)
  else coalesce((select imposto_pct from planejamentos where obra_id = p_obra and ano = extract(year from p_data) and status = 'aprovado'), 0) end
$$;

-- apuração do mês: imposto devido por tributo, retido na NF e a recolher
create function imp_apuracao(p_obra uuid, p_comp date) returns table (
  chave text, tributo text, base numeric, aliquota numeric, devido numeric, retido numeric, a_recolher numeric, vencimento date)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date comp),
  fat as (select coalesce(sum(vf.valor), 0) v from v_faturamento vf, c where vf.obra_id = p_obra and vf.competencia = c.comp),
  ret as (select coalesce(sum(n.iss_ret), 0) iss, coalesce(sum(n.ir_ret + n.pcc_ret), 0) fed
          from medicoes m join medicao_nf n on n.medicao_id = m.id, c where m.obra_id = p_obra and m.competencia = c.comp),
  mun as (select m.*, round(fat.v * m.participacao_pct / 100 * (1 - m.deducao_materiais_pct / 100), 2) b from imp_municipios m, fat, c
          where m.obra_id = p_obra and m.vigencia_ini <= c.comp and (m.vigencia_fim is null or m.vigencia_fim >= c.comp)),
  fed as (select f.* from imp_federais f join obras o on o.tipo = f.tipo_obra, c
          where o.id = p_obra and f.vigencia_ini <= c.comp and (f.vigencia_fim is null or f.vigencia_fim >= c.comp)),
  tfed as (select coalesce(sum(aliquota), 0) a from fed),
  linhas as (
    select 'IMP:' || p_obra || ':' || c.comp || ':ISS:' || mun.id k, 'ISSQN · ' || mun.municipio t, mun.b, mun.iss_aliquota al, round(mun.b * mun.iss_aliquota / 100, 2) dev,
           round(ret.iss * mun.participacao_pct / 100, 2) rt, (c.comp + interval '1 month')::date + (mun.dia_vencimento - 1) venc, 1 ord
    from mun, ret, c
    union all
    select 'IMP:' || p_obra || ':' || c.comp || ':FED:' || fed.id, fed.descricao, fat.v, fed.aliquota, round(fat.v * fed.aliquota / 100, 2),
           case when tfed.a > 0 then round(ret.fed * fed.aliquota / tfed.a, 2) else 0 end, (c.comp + interval '1 month')::date + (fed.dia_vencimento - 1), 2
    from fed, fat, ret, tfed, c)
  select k, t, b, al, dev, least(rt, dev), greatest(dev - rt, 0), venc from linhas
  where meu_perfil() in ('financeiro','diretor') and exists (select 1 from imp_municipios where obra_id = p_obra)
  order by ord, t
$$;

-- gera em contas a pagar as guias da apuração (uma por tributo), sem duplicar
create function imp_gerar_guias(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; cod text;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor gera as guias.'; end if;
  select codigo into cod from obras where id = p_obra;
  for r in select * from imp_apuracao(p_obra, p_comp) a where a.a_recolher > 0
           and not exists (select 1 from fin_avulsos f where f.documento = a.chave and not f.cancelado) loop
    insert into fin_avulsos (obra_id, categoria, descricao, favorecido, documento, vencimento, valor)
    values (p_obra, 'guia', r.tributo || ' · ' || cod || ' · ' || to_char(p_comp, 'MM/YYYY'), case when r.tributo like 'ISSQN%' then 'Prefeitura' else 'Receita Federal' end, r.chave, r.vencimento, r.a_recolher);
    n := n + 1;
  end loop;
  return n;
end $$;

-- retenções sugeridas para a NF de uma medição, pelas alíquotas cadastradas para o cliente
create function imp_retencoes_sugeridas(p_medicao uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when meu_perfil() in ('financeiro','diretor') then (
    select jsonb_object_agg(t.tributo, coalesce((
      select round(vf.valor * r.base_pct / 100 * r.aliquota / 100, 2) from imp_retencoes r
      where r.tributo = t.tributo and (r.cliente is null or lower(r.cliente) = lower(o.cliente))
        and r.vigencia_ini <= coalesce(m.nf_data, m.competencia) and (r.vigencia_fim is null or r.vigencia_fim >= coalesce(m.nf_data, m.competencia))
      order by r.cliente nulls last, r.vigencia_ini desc limit 1), 0))
    from medicoes m join obras o on o.id = m.obra_id join v_faturamento vf on vf.medicao_id = m.id, (values ('iss'), ('inss'), ('ir'), ('pcc')) t(tributo)
    where m.id = p_medicao) end
$$;

-- o resultado do mês (RD e projeção) passa a usar a alíquota do módulo de impostos
create or replace function resultado_mes(p_obra uuid, p_comp date) returns jsonb
language sql stable security definer set search_path = public as $$
  with fat as (select coalesce(sum(valor), 0) v from v_faturamento where obra_id = p_obra and competencia = p_comp),
       cus as (select coalesce(sum(valor), 0) v from v_custos where obra_id = p_obra and competencia = p_comp),
       pl as (select coalesce((select adm_central_pct from planejamentos where obra_id = p_obra and ano = extract(year from p_comp) and status = 'aprovado'), 0) a,
                     imposto_pct(p_obra, p_comp) i)
  select jsonb_build_object(
    'faturamento', fat.v,
    'custo_lancado', cus.v,
    'adm_central', round(fat.v * pl.a / 100, 2),
    'impostos',    round(fat.v * pl.i / 100, 2),
    'custo', cus.v + round(fat.v * pl.a / 100, 2) + round(fat.v * pl.i / 100, 2))
  from fat, cus, pl
  where auth.uid() is null or (acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller'))
$$;

-- o contábil também: troca, dentro das funções já existentes, o percentual do planejamento pela alíquota do módulo
do $$
declare d text; n text;
begin
  select pg_get_functiondef('ctb_lancamentos(date, date, uuid)'::regprocedure) into d;
  n := regexp_replace(d, 'join planejamentos pl on pl\.obra_id = m\.obra_id and pl\.ano = extract\(year from m\.competencia\) and pl\.status = ''aprovado''\s*', '', 'g');
  n := replace(n, 'pl.imposto_pct', 'imposto_pct(m.obra_id, m.competencia)');
  if n = d or n like '%planejamentos pl%' or n like '%pl.imposto_pct%' then raise exception 'ctb_lancamentos não foi atualizada como esperado.'; end if;
  execute n;
  select pg_get_functiondef('ctb_conciliacao(uuid, date)'::regprocedure) into d;
  n := replace(d, 'coalesce(max(imposto_pct), 0) i', 'imposto_pct(p_obra, p_comp) i');
  if n = d then raise exception 'ctb_conciliacao não foi atualizada como esperado.'; end if;
  execute n;
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function imposto_pct(uuid, date), imp_apuracao(uuid, date), imp_gerar_guias(uuid, date), imp_retencoes_sugeridas(uuid) to authenticated;
