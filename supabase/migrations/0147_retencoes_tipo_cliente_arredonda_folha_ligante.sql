-- Revisão contra a especificação (seções 12, 14 e 15) e a planilha-modelo:
--  1. retenções na fonte por TIPO de cliente (além do cliente pelo nome);
--  2. arredondamento (dinheiro com 2 casas, quantidades com 4) nas tabelas que ainda não arredondavam;
--  3. relatório de apoio da folha para a contabilidade (totais por rubrica, sem valor por pessoa);
--  4. taxas de ligante fora da tolerância nas pendências do painel (tolerância configurável);
--  5. hora da cubagem do caminhão, como na ficha em papel.

-- 1. tipo de cliente na obra e na regra de retenção
alter table obras add column tipo_cliente text check (tipo_cliente in ('federal','estadual','municipal','concessionaria','privado'));
alter table imp_retencoes add column tipo_cliente text check (tipo_cliente in ('federal','estadual','municipal','concessionaria','privado'));
comment on column imp_retencoes.tipo_cliente is 'Em branco = qualquer tipo. A regra com o nome do cliente tem prioridade sobre a regra por tipo, e esta sobre a geral.';

create or replace function imp_retencoes_sugeridas(p_medicao uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when meu_perfil() in ('financeiro','diretor') then (
    select jsonb_object_agg(t.tributo, coalesce((
      select round(vf.valor * r.base_pct / 100 * r.aliquota / 100, 2) from imp_retencoes r
      where r.tributo = t.tributo and (r.cliente is null or lower(r.cliente) = lower(o.cliente)) and (r.tipo_cliente is null or r.tipo_cliente = o.tipo_cliente)
        and r.vigencia_ini <= coalesce(m.nf_data, m.competencia) and (r.vigencia_fim is null or r.vigencia_fim >= coalesce(m.nf_data, m.competencia))
      order by r.cliente nulls last, r.tipo_cliente nulls last, r.vigencia_ini desc limit 1), 0))
    from medicoes m join obras o on o.id = m.obra_id join v_faturamento vf on vf.medicao_id = m.id, (values ('iss'), ('inss'), ('ir'), ('pcc')) t(tributo)
    where m.id = p_medicao) end
$$;

-- 2. arredondamento: valores em reais com 2 casas e quantidades com até 4 (mesmo gatilho das compras, da produção e dos lançamentos)
create trigger trg_0arredonda before insert or update on medicoes for each row execute function fn_arredonda('nf_valor');
create trigger trg_0arredonda before insert or update on medicao_nf for each row execute function fn_arredonda('iss_ret,inss_ret,ir_ret,pcc_ret,glosa,material_aplicado');
create trigger trg_0arredonda before insert or update on fin_parciais for each row execute function fn_arredonda('valor');
create trigger trg_0arredonda before insert or update on fin_movimentos for each row execute function fn_arredonda('valor');
create trigger trg_0arredonda before insert or update on fin_estado for each row execute function fn_arredonda('valor_pago,juros,multa,desconto');
create trigger trg_0arredonda before insert or update on fin_boletos for each row execute function fn_arredonda('valor');
create trigger trg_0arredonda before insert or update on caixa_reposicoes for each row execute function fn_arredonda('valor');
create trigger trg_0arredonda before insert or update on requisicoes for each row execute function fn_arredonda('valor');
create trigger trg_0arredonda before insert or update on terc_medicao_ajustes for each row execute function fn_arredonda('valor');
create trigger trg_0arredonda before insert or update on terc_medicao_itens for each row execute function fn_arredonda('', 'quantidade');

-- 3. apoio à contabilidade: folha fechada do mês por rubrica (totais; nenhum valor por pessoa)
create function ctb_apoio_folha(p_comp date, p_obra uuid default null) returns table (ordem int, grupo text, rubrica text, valor numeric, pessoas int)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date d),
  fi as (select i.* from folha_itens i join ponto_periodos pp on pp.obra_id = i.obra_id and pp.competencia = i.competencia and pp.status = 'folha_fechada', c
         where i.competencia = c.d and (p_obra is null or i.obra_id = p_obra) and meu_perfil() in ('financeiro','diretor')),
  ev as (select e.* from folha_eventos e, c where e.competencia = c.d and e.status in ('aprovado','pago')
         and (p_obra is null or e.obra_id = p_obra) and meu_perfil() in ('financeiro','diretor')),
  l as (
    select case x.g when 'Proventos' then 1 when 'Descontos' then 2 else 3 end ordem, x.g grupo, coalesce(r.codigo || ' · ' || r.descricao, x.rotulo) rubrica, sum(x.v) valor, count(*) filter (where x.v <> 0)::int pessoas
    from fi cross join lateral (values
           ('Proventos', 'salario', 'Salários', fi.v_salario), ('Proventos', 'he50', 'Horas extras a 50%', fi.v_he50), ('Proventos', 'he100', 'Horas extras a 100%', fi.v_he100),
           ('Proventos', 'dsr', 'Descanso semanal remunerado', fi.v_dsr), ('Proventos', 'noturno', 'Adicional noturno', fi.v_noturno),
           ('Proventos', 'insalubridade', 'Adicional de insalubridade', fi.v_insalubridade), ('Proventos', 'periculosidade', 'Adicional de periculosidade', fi.v_periculosidade),
           ('Proventos', 'gratificacao', 'Gratificações e prêmios', fi.v_gratificacao), ('Proventos', 'premiacao', 'Premiação (horas acima do limite)', coalesce(fi.v_acima_premio, 0) + coalesce(fi.v_premiacao, 0)),
           ('Proventos', 'reembolso', 'Reembolsos', fi.v_reembolso),
           ('Descontos', 'inss', 'INSS do colaborador', fi.inss), ('Descontos', 'irrf', 'IRRF', fi.irrf), ('Descontos', 'desconto', 'Outros descontos', fi.v_desconto),
           ('Encargos da empresa', '', 'FGTS', fi.fgts), ('Encargos da empresa', '', 'INSS patronal, RAT e terceiros', fi.inss_patronal),
           ('Encargos da empresa', '', 'Provisões de férias e 13º salário', coalesce(fi.encargos, 0) - coalesce(fi.fgts, 0) - coalesce(fi.inss_patronal, 0))) x(g, chave, rotulo, v)
      left join folha_rubricas r on r.chave = x.chave
    group by x.g, coalesce(r.codigo || ' · ' || r.descricao, x.rotulo)
    union all
    select 4, 'Totais da folha mensal', x.rubrica, sum(x.v), count(*)::int
    from fi cross join lateral (values ('1 · Bruto', fi.bruto), ('2 · Líquido a pagar', fi.liquido), ('3 · Custo total (bruto + encargos)', fi.custo_total)) x(rubrica, v) group by x.rubrica
    union all
    select 5, 'Férias, 13º e rescisões aprovados no mês', case ev.tipo when 'ferias' then 'Férias' when 'decimo1' then '13º salário, 1ª parcela' when 'decimo2' then '13º salário, 2ª parcela' else 'Rescisões' end || ' · ' || x.rubrica, sum(x.v), count(*)::int
    from ev cross join lateral (values ('bruto', ev.bruto), ('líquido', ev.liquido), ('custo', ev.custo)) x(rubrica, v) group by ev.tipo, x.rubrica)
  select l.ordem, l.grupo, l.rubrica, round(coalesce(l.valor, 0), 2), l.pessoas from l where coalesce(l.valor, 0) <> 0 order by l.ordem, l.rubrica
$$;
revoke execute on function ctb_apoio_folha(date, uuid) from public, anon;
grant execute on function ctb_apoio_folha(date, uuid) to authenticated;

-- 4. painel: trechos de imprimação, pintura e tratamento com a taxa aplicada fora da tolerância do projeto
--    (regra "ligante_tolerancia_pct", padrão 10%, a mesma que a ficha usa para avisar)
do $m$
declare d text; a text;
begin
  d := pg_get_functiondef('rel_painel(uuid,date,date)'::regprocedure);
  a := '''cargas_fora'', (v_cargas->>''total'')::int - (v_cargas->>''ok'')::int,';
  if position(a in d) = 0 then raise exception 'rel_painel: pendências não encontradas'; end if;
  execute replace(d, a, a || E'\n    ''taxas_fora'', (select count(*) from rel_segmentos_mat(p_obra, p_fim) s where s.data >= p_ini and s.mat_un is not null and s.mat_un not in (''t'', ''m³'') and s.mat_prev > 0'
    || E'\n                     and abs(s.mat_real - s.mat_prev) / s.mat_prev * 100 > regra_num(''ligante_tolerancia_pct'', p_obra, 10)),');
end $m$;

-- 5. hora da cubagem (a ficha de controle de cubagem em papel traz data e hora)
alter table cubagens add column hora time;
