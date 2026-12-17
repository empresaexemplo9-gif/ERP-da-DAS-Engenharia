-- Ponto e folha: limite próprio para folga trabalhada, horas acima do limite pagas como premiação ou gratificação,
-- média de horas extras e adicionais (dos últimos 12 meses de folha fechada) no 13º, nas férias e na rescisão.

alter table ponto_config add column limite_he_dt numeric check (limite_he_dt is null or limite_he_dt >= 0);
alter table folha_itens add column v_acima_premio numeric not null default 0;
alter table ponto_acima drop constraint ponto_acima_tratamento_check;
alter table ponto_acima add constraint ponto_acima_tratamento_check check (tratamento in ('pagar','banco','premiacao','gratificacao'));

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- folga trabalhada (DT) com limite próprio; em branco vale o de domingo e feriado
select pg_temp._troca('fn_ponto_calc()', 'lim := cfg.limite_he_folga;', 'lim := case when new.tipo = ''DT'' then coalesce(cfg.limite_he_dt, cfg.limite_he_folga) else cfg.limite_he_folga end;');

select pg_temp._troca('ponto_acima_definir(uuid, date, text, text)', 'if p_tratamento not in (''pagar'',''banco'') then', 'if p_tratamento not in (''pagar'',''banco'',''premiacao'',''gratificacao'') then');

-- premiação ou gratificação: as horas acima do limite saem das horas extras (sem DSR) e entram, pelo mesmo valor, na rubrica de gratificação
select pg_temp._troca('folha_calcular(uuid, date)',
  'v_banco := coalesce((select pa.tratamento = ''banco'' from ponto_acima pa where pa.obra_id = p_obra and pa.competencia = c), false);
    i.acima_banco_h := case when v_banco then r.acima else 0 end;',
  'v_banco := coalesce((select pa.tratamento in (''banco'',''premiacao'',''gratificacao'') from ponto_acima pa where pa.obra_id = p_obra and pa.competencia = c), false);
    i.acima_banco_h := case when (select pa.tratamento = ''banco'' from ponto_acima pa where pa.obra_id = p_obra and pa.competencia = c) then r.acima else 0 end;
    i.v_acima_premio := case when v_banco and i.acima_banco_h = 0 then round(r.a50 * hora * 1.5 + r.a100 * hora * 2, 2) else 0 end;');
select pg_temp._troca('folha_calcular(uuid, date)',
  'i.v_gratificacao := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = ''gratificacao''), 0);',
  'i.v_gratificacao := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = ''gratificacao''), 0) + i.v_acima_premio;');

-- média mensal de variáveis (horas extras, adicional noturno e DSR sobre eles) nas folhas fechadas dos 12 meses anteriores
create function media_variaveis(p_colab uuid, p_ate date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(round(sum(fi.v_he50 + fi.v_he100 + fi.v_noturno + fi.v_dsr) / nullif(count(*), 0), 2), 0)
  from folha_itens fi join ponto_periodos pp on pp.obra_id = fi.obra_id and pp.competencia = fi.competencia and pp.status = 'folha_fechada'
  where fi.colaborador_id = p_colab and fi.competencia < date_trunc('month', p_ate)::date + interval '1 month' and fi.competencia >= date_trunc('month', p_ate)::date - interval '11 months'
    and meu_perfil() in ('dp','diretor')
$$;
revoke execute on function media_variaveis(uuid, date) from public, anon;
grant execute on function media_variaveis(uuid, date) to authenticated;

select pg_temp._troca('decimo_gerar(uuid, integer, integer, date)', 'v13 := round(b.sal * avos / 12, 2);', 'v13 := round((b.sal + media_variaveis(r.id, make_date(p_ano, 12, 31))) * avos / 12, 2);');
select pg_temp._troca('decimo_gerar(uuid, integer, integer, date)', 'jsonb_build_object(''avos'', avos, ''salario'', b.sal),
        jsonb_build_array(', 'jsonb_build_object(''avos'', avos, ''salario'', b.sal, ''media'', media_variaveis(r.id, make_date(p_ano, 12, 31))),
        jsonb_build_array(');
select pg_temp._troca('decimo_gerar(uuid, integer, integer, date)', 'jsonb_build_object(''avos'', avos, ''salario'', b.sal),
        (select jsonb_agg(', 'jsonb_build_object(''avos'', avos, ''salario'', b.sal, ''media'', media_variaveis(r.id, make_date(p_ano, 12, 31))),
        (select jsonb_agg(');
