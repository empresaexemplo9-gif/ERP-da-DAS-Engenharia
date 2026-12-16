-- EAR · Rubricas da folha: cada verba calculada ganha código, descrição, natureza do eSocial e incidências (INSS, IRRF, FGTS),
-- cadastrados pelo DP; a folha do mês pode ser lida por rubrica (base do holerite, da conferência e do arquivo de remuneração)

create table folha_rubricas (
  chave text primary key check (chave in ('salario','insalubridade','periculosidade','he50','he100','noturno','dsr','gratificacao','reembolso','inss','irrf','desconto')),
  codigo text not null, descricao text not null,
  tipo text not null check (tipo in ('provento','desconto')),
  nat_esocial text, inc_inss boolean not null default false, inc_irrf boolean not null default false, inc_fgts boolean not null default false,
  exemplo boolean not null default true     -- true = código e natureza de referência, ainda não conferidos pelo DP
);
alter table folha_rubricas enable row level security;
revoke all on folha_rubricas from anon; grant select, update on folha_rubricas to authenticated;
create policy sel on folha_rubricas for select to authenticated using (eh('diretor','dp','financeiro'));
create policy upd on folha_rubricas for update to authenticated using (eh('diretor','dp')) with check (eh('diretor','dp'));
create trigger trg_audit after insert or update or delete on folha_rubricas for each row execute function fn_audit();
insert into folha_rubricas (chave, codigo, descricao, tipo, nat_esocial, inc_inss, inc_irrf, inc_fgts) values
  ('salario', '0001', 'Salário', 'provento', '1000', true, true, true),
  ('insalubridade', '0010', 'Adicional de insalubridade', 'provento', '1202', true, true, true),
  ('periculosidade', '0011', 'Adicional de periculosidade', 'provento', '1203', true, true, true),
  ('he50', '0020', 'Horas extras a 50%', 'provento', '1003', true, true, true),
  ('he100', '0021', 'Horas extras a 100%', 'provento', '1003', true, true, true),
  ('noturno', '0030', 'Adicional noturno', 'provento', '1205', true, true, true),
  ('dsr', '0040', 'DSR sobre horas extras e adicional noturno', 'provento', '1002', true, true, true),
  ('gratificacao', '0050', 'Gratificações e prêmios', 'provento', '1211', true, true, true),
  ('reembolso', '0060', 'Reembolso de passagem e alimentação', 'provento', '1299', false, false, false),
  ('inss', '0901', 'INSS', 'desconto', '9201', false, false, false),
  ('irrf', '0902', 'IRRF', 'desconto', '9203', false, false, false),
  ('desconto', '0950', 'Outros descontos', 'desconto', '9299', false, false, false);

create function folha_por_rubrica(p_obra uuid, p_comp date) returns table (
  colaborador_id uuid, chapa text, nome text, cpf text, chave text, codigo text, descricao text, tipo text, nat_esocial text, referencia numeric, valor numeric)
language sql stable security definer set search_path = public as $$
  select fi.colaborador_id, c.chapa, c.nome, p.cpf, r.chave, r.codigo, r.descricao, r.tipo, r.nat_esocial, v.ref, v.valor
  from folha_itens fi join colaboradores c on c.id = fi.colaborador_id left join colaborador_privado p on p.colaborador_id = c.id
  cross join lateral (values ('salario', fi.dias_pagos, fi.v_salario), ('insalubridade', null, fi.v_insalubridade), ('periculosidade', null, fi.v_periculosidade),
    ('he50', fi.he50_h, fi.v_he50), ('he100', fi.he100_h, fi.v_he100), ('noturno', fi.noturno_h, fi.v_noturno), ('dsr', null, fi.v_dsr), ('gratificacao', null, fi.v_gratificacao),
    ('reembolso', null, fi.v_reembolso), ('inss', null, fi.inss), ('irrf', null, fi.irrf), ('desconto', null, fi.v_desconto)) v(chave, ref, valor)
  join folha_rubricas r on r.chave = v.chave
  where fi.obra_id = p_obra and fi.competencia = date_trunc('month', p_comp)::date and v.valor <> 0 and meu_perfil() in ('diretor','dp')
  order by c.nome, r.codigo
$$;
revoke execute on function folha_por_rubrica(uuid, date) from public, anon;
grant execute on function folha_por_rubrica(uuid, date) to authenticated;
