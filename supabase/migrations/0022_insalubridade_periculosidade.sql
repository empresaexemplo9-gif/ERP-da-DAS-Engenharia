-- ERP DAS Engenharia · Folha: adicionais de insalubridade e de periculosidade
-- O adicional é definido por colaborador (dado de remuneração, na tabela restrita). Os dois não se acumulam (CLT, art. 193, § 2º).

alter table colaborador_privado
  add column adicional text not null default 'nenhum' check (adicional in ('nenhum','insalubridade','periculosidade')),
  add column insalubridade_grau int check (insalubridade_grau in (10, 20, 40)),
  add constraint colaborador_privado_grau_check check ((adicional = 'insalubridade') = (insalubridade_grau is not null));
alter table folha_parametros
  add column salario_minimo numeric not null default 0 check (salario_minimo >= 0),
  add column insalubridade_base text not null default 'minimo' check (insalubridade_base in ('minimo','salario')),   -- convenção coletiva pode fixar outra base
  add column periculosidade_pct numeric not null default 30 check (periculosidade_pct >= 0);
update folha_parametros set salario_minimo = 1621 where ano in (2026, 2027) and exemplo;   -- referência; o DP confere junto com as demais tabelas do ano
alter table folha_itens
  add column v_insalubridade numeric not null default 0,
  add column v_periculosidade numeric not null default 0;

-- valor mensal cheio do adicional do colaborador (uso interno das rotinas da folha)
create function folha_adicional(p_colab uuid, p_ano int, out tipo text, out valor numeric)
language plpgsql stable security definer set search_path = public as $$
declare pv colaborador_privado; par folha_parametros;
begin
  select * into pv from colaborador_privado where colaborador_id = p_colab;
  select * into par from folha_parametros where ano = p_ano;
  tipo := coalesce(pv.adicional, 'nenhum'); valor := 0;
  if tipo = 'insalubridade' then
    if par.insalubridade_base = 'minimo' and coalesce(par.salario_minimo, 0) <= 0 then
      raise exception 'Cadastre o salário mínimo de % em "Tabelas e encargos": ele é a base do adicional de insalubridade.', p_ano; end if;
    valor := round(case par.insalubridade_base when 'minimo' then par.salario_minimo else pv.salario end * pv.insalubridade_grau / 100, 2);
  elsif tipo = 'periculosidade' then
    valor := round(pv.salario * par.periculosidade_pct / 100, 2);
  end if;
end $$;
revoke execute on function folha_adicional(uuid, int) from public, anon, authenticated;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- folha mensal: adicional proporcional aos dias pagos; o valor cheio integra a hora que paga extras e adicional noturno
select pg_temp._troca('folha_calcular(uuid, date)', '    hora := r.salario / 220;',
$t$    select case a.tipo when 'insalubridade' then a.valor else 0 end, case a.tipo when 'periculosidade' then a.valor else 0 end
      into i.v_insalubridade, i.v_periculosidade from folha_adicional(r.id, v_ano) a;
    hora := (r.salario + i.v_insalubridade + i.v_periculosidade) / 220;
    i.v_insalubridade := round(i.v_insalubridade / 30 * i.dias_pagos, 2);
    i.v_periculosidade := round(i.v_periculosidade / 30 * i.dias_pagos, 2);$t$);
select pg_temp._troca('folha_calcular(uuid, date)', 'base := i.v_salario + i.v_he50 + i.v_he100 + i.v_noturno + i.v_dsr + i.v_gratificacao;',
  'base := i.v_salario + i.v_insalubridade + i.v_periculosidade + i.v_he50 + i.v_he100 + i.v_noturno + i.v_dsr + i.v_gratificacao;');

-- férias, 13º e rescisão passam a ser calculados sobre o salário mais o adicional
select pg_temp._troca('evento_base(uuid, int)', '  if not found then raise exception ''Cadastre os parâmetros e as tabelas de INSS e IRRF de %.'', p_ano; end if;',
$t$  if not found then raise exception 'Cadastre os parâmetros e as tabelas de INSS e IRRF de %.', p_ano; end if;
  sal := sal + (select a.valor from folha_adicional(p_colab, p_ano) a);$t$);
