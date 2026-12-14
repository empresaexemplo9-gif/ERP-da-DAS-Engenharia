-- Dados FICTÍCIOS de pessoal na obra DEMO-001 (nenhum nome, CPF ou salário real).
do $$
declare o uuid; eq uuid; f1 uuid; f2 uuid; c uuid; d date; n int := 0; r record;
begin
  select id into o from obras where codigo = 'DEMO-001';
  if o is null then return; end if;
  insert into funcoes (nome, salario_ref, tipo) values ('Ajudante de produção (exemplo)', 2200, 'direto') returning id into f1;
  insert into funcoes (nome, salario_ref, tipo) values ('Encarregado de obras (exemplo)', 3500, 'direto') returning id into f2;
  insert into equipes (obra_id, nome, tipo, encarregado) values (o, 'Equipe demonstrativa', 'Produção', 'Colaborador C') returning id into eq;
  insert into feriados (obra_id, data, nome) values (null, '2026-12-25', 'Natal'), (null, '2027-01-01', 'Confraternização universal');
  for r in select * from (values ('Colaborador A', 'EX-01', 2200, 0), ('Colaborador B', 'EX-02', 2200, 1), ('Colaborador C', 'EX-03', 3500, 2)) v(nome, chapa, sal, dep) loop
    n := n + 1;
    insert into colaboradores (obra_id, equipe_id, chapa, nome, funcao_id, tipo, servico, admissao, situacao)
    values (o, eq, r.chapa, r.nome, case when n = 3 then f2 else f1 end, 'direto', 'SER.PAV', '2026-11-01', 'ativo') returning id into c;
    insert into colaborador_privado (colaborador_id, cpf, salario, dependentes) values (c, '000.000.000-0' || n, r.sal, r.dep);
    for d in select g::date from generate_series('2026-11-26'::date, '2026-12-12'::date, '1 day') g loop
      insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida, intervalo_min, cafe, almoco)
      values (o, c, d,
        case when extract(dow from d) = 0 then 'D' when n = 2 and d = '2026-12-03' then 'F' else 'T' end,
        case when extract(dow from d) = 0 or (n = 2 and d = '2026-12-03') then null else '07:00'::time end,
        case when extract(dow from d) = 0 or (n = 2 and d = '2026-12-03') then null
             when extract(dow from d) = 6 then '11:00'::time
             when n = 1 and d in ('2026-12-01', '2026-12-02') then '19:30'::time      -- passa do limite de 2 h
             when extract(dow from d) in (2, 4) then '17:00'::time else '16:00'::time end,
        case when extract(dow from d) = 6 then 0 else 60 end,
        extract(dow from d) <> 0, extract(dow from d) between 1 and 5);
    end loop;
  end loop;
end $$;
