-- Teste de aceite do módulo de pessoal (ponto, folha, DGP) sobre a obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),
 ('00000000-0000-0000-0000-000000000002','adm@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
insert into regras (chave, valor) values ('ponto_antecipado', 'true'::jsonb) on conflict do nothing;   -- o cenário envia o ponto de dezembro antes de 25/12 (revisão 4: por padrão, só depois do fim do período)

select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));

-- cálculo do ponto: 07:00–19:30 com 1 h de intervalo = 11,5 h; carga 8 h → 3,5 h extras, 1,5 h acima do limite de 2 h
select pg_temp.como('2');
select pg_temp.confere((select horas_trab = 11.5 and he50 = 3.5 and he50_acima = 1.5 from ponto_dias p join colaboradores c on c.id = p.colaborador_id
  where c.chapa = 'EX-01' and data = '2026-12-01'), 'ponto guarda as horas reais e separa o que passa do limite diário');
select pg_temp.confere((select he50 = 0 and horas_trab = 4 from ponto_dias p join colaboradores c on c.id = p.colaborador_id
  where c.chapa = 'EX-01' and data = '2026-11-28'), 'sábado de 4 h não gera hora extra');
select pg_temp.deve_falhar('insert into ponto_dias (obra_id, colaborador_id, data, tipo) select obra_id, id, ''2026-12-14'', ''D'' from colaboradores where chapa = ''EX-01''', 'lançar "D" em dia útil');

-- admissão: sem checklist completo não vai ao DP; sem finalizar no DP não recebe ponto
insert into colaboradores (id, obra_id, nome, tipo, servico) select '22222222-2222-2222-2222-222222222222', id, 'Colaborador D', 'direto', 'SER.PAV' from obras;
insert into colaborador_privado (colaborador_id, salario, cpf) values ('22222222-2222-2222-2222-222222222222', 2000, '000.000.000-00');
select pg_temp.deve_falhar('select colaborador_transicao(''22222222-2222-2222-2222-222222222222'', ''enviar'')', 'enviar admissão com checklist incompleto');
select pg_temp.deve_falhar('insert into admissao_docs values (''22222222-2222-2222-2222-222222222222'', 1, null, true)', 'obra marcar CPF como "não se aplica"');
insert into admissao_docs select '22222222-2222-2222-2222-222222222222', d, 'x/y/doc' || d, false from generate_series(1, 14) d;
select colaborador_transicao('22222222-2222-2222-2222-222222222222', 'enviar');
select pg_temp.deve_falhar('update colaboradores set situacao = ''ativo'' where nome = ''Colaborador D''', 'obra ativar colaborador sem o DP');
select pg_temp.deve_falhar('insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, ''2026-12-14'', ''T'', ''07:00'', ''16:00'' from colaboradores where nome = ''Colaborador D''', 'ponto de colaborador com admissão não finalizada');
select pg_temp.como('1');
select pg_temp.deve_falhar('select colaborador_transicao(''22222222-2222-2222-2222-222222222222'', ''finalizar'', ''{"chapa":"EX-04","admissao":"2026-12-14"}'')', 'finalizar a admissão sem o recibo do eSocial');
select colaborador_transicao('22222222-2222-2222-2222-222222222222', 'finalizar', '{"chapa":"EX-04","admissao":"2026-12-14","recibo":"R-1"}');
select pg_temp.confere((select situacao = 'ativo' and chapa = 'EX-04' from colaboradores where nome = 'Colaborador D'), 'DP finaliza a admissão e o colaborador fica ativo');

-- envio e aprovação do ponto
select pg_temp.como('2');
select pg_temp.deve_falhar('select ponto_transicao((select id from obras), ''2026-12-01'', ''enviar'')', 'enviar ponto com dias sem lançamento');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select c.obra_id, c.id, d::date, case when extract(dow from d) = 0 then 'D' else 'T' end,
         case when extract(dow from d) = 0 then null else '07:00'::time end, case when extract(dow from d) = 0 then null else '16:00'::time end
  from colaboradores c, generate_series('2026-12-13'::date, current_date, '1 day') d
  where c.situacao = 'ativo' and d::date >= c.admissao and not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date);
insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, valor, memoria) select obra_id, id, '2026-12-01', 'reembolso', 150, 'Passagem de visita familiar' from colaboradores where chapa = 'EX-03';
select ponto_transicao((select id from obras), '2026-12-01', 'enviar');
select pg_temp.deve_falhar('update ponto_dias set saida = ''20:00'' where data = ''2026-12-01''', 'alterar ponto depois de enviado');
select pg_temp.deve_falhar('select ponto_transicao((select id from obras), ''2026-12-01'', ''aprovar'')', 'ADM aprovar o próprio ponto');
select pg_temp.como('1');
select pg_temp.deve_falhar('select folha_calcular((select id from obras), ''2026-12-01'')', 'calcular folha antes da aprovação do engenheiro');
select pg_temp.como('e'); select ponto_transicao((select id from obras), '2026-12-01', 'aprovar');
select pg_temp.confere((select count(*) = 0 from colaborador_privado) and (select count(*) = 0 from folha_itens), 'engenheiro aprova o ponto sem ver salários nem holerites');

-- folha
select pg_temp.como('1');
select folha_calcular((select id from obras), '2026-12-01');
select pg_temp.confere((select count(*) = 4 and bool_and(liquido = bruto - inss - irrf - v_desconto) and bool_and(custo_total = bruto + encargos) from folha_itens), 'folha calculada para os 4 colaboradores, com líquido e custo coerentes');
select pg_temp.confere((select faltas = 1 and dsr_perdidos = 1 and dias_pagos = 28 and v_salario = round(2200.0 / 30 * 28, 2) from folha_itens f join colaboradores c on c.id = f.colaborador_id where chapa = 'EX-02'), 'falta desconta o dia e o descanso semanal da semana');
select pg_temp.confere((select v_he50 = round(he50_h * 2200 / 220 * 1.5, 2) and acima_h >= 3 and v_dsr > 0 from folha_itens f join colaboradores c on c.id = f.colaborador_id where chapa = 'EX-01'), 'hora extra a 50% com DSR; horas acima do limite pagas como hora extra');
select pg_temp.confere((select v_reembolso = 150 and inss = folha_inss(bruto - 150, 2026) from folha_itens f join colaboradores c on c.id = f.colaborador_id where chapa = 'EX-03'), 'reembolso entra no bruto mas não é base de INSS');
select pg_temp.confere((select dias_pagos < 30 from folha_itens f join colaboradores c on c.id = f.colaborador_id where chapa = 'EX-04'), 'admitido no meio do período recebe proporcional');
select pg_temp.deve_falhar('select folha_fechar((select id from obras), ''2026-12-01'')', 'fechar folha calculada com tabelas de exemplo');
update folha_parametros set exemplo = false where ano = 2026;
select folha_calcular((select id from obras), '2026-12-01');
reset role; set session_replication_role = replica;
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, valor, motivo, anexo_path, forma, status, folha_competencia) select 'dddddddd-0000-0000-0000-000000000001', obra_id, id, '2026-11-01', 'valor', 10, 'teste de baixa pela folha', 'x', 'proxima_folha', 'programado', '2026-12-01' from colaboradores limit 1;
set session_replication_role = origin;
begin;   -- cenário à parte (desfeito no fim): colaborador que trabalhou parte do mês em outra obra antes de ser transferido para esta
set local session_replication_role = replica;
insert into obras (id, codigo, nome) values ('0b0a0000-0000-0000-0000-000000000002', 'DEMO-002', 'Segunda obra fictícia');
update ponto_dias set obra_id = '0b0a0000-0000-0000-0000-000000000002' where tipo in ('T','DT') and data <= '2026-12-03' and colaborador_id = (select colaborador_id from ponto_dias where tipo in ('T','DT') and data >= '2026-12-01' group by 1 order by count(*) desc limit 1);
set local session_replication_role = origin; select pg_temp.como('d');
select folha_fechar((select id from obras where codigo = 'DEMO-001'), '2026-12-01');
reset role;
select pg_temp.confere((select count(*) > 0 and sum(valor) > 0 from lancamentos_custo where obra_id = '0b0a0000-0000-0000-0000-000000000002' and ref = 'FOLHA 12/2026 · transferidos de DEMO-001'), 'dias trabalhados em outra obra levam a parte do custo da folha para ela');
select pg_temp.confere((select round(sum(valor), 2) from lancamentos_custo where ref like 'FOLHA 12/2026%' and origem = 'folha' and descricao not like 'DGP%') = (select round(sum(bruto + encargos), 2) from folha_itens where competencia = '2026-12-01'), 'a soma do custo nas duas obras é o total da folha');
rollback;
select pg_temp.como('d');
select folha_fechar((select id from obras), '2026-12-01');
reset role; select pg_temp.confere((select status = 'pago' and pago_em is not null from dgp where id = 'dddddddd-0000-0000-0000-000000000001'), 'DGP pago na folha vira pago quando a folha é fechada'); set session_replication_role = replica; delete from dgp where id = 'dddddddd-0000-0000-0000-000000000001'; set session_replication_role = origin; select pg_temp.como('d');
select pg_temp.como('d');
select pg_temp.confere(abs((select sum(valor) from lancamentos_custo where ref = 'FOLHA 12/2026') - (select sum(custo_total) from folha_itens)) < 0.05
  and (select bool_and(data = '2026-12-31') from lancamentos_custo where ref = 'FOLHA 12/2026'), 'custo de pessoal gerado no mês de referência, igual ao total da folha');
select pg_temp.como('1');
select pg_temp.deve_falhar('select folha_calcular((select id from obras), ''2026-12-01'')', 'recalcular folha fechada');

-- acesso: controller não vê pessoal; vê só o custo agregado
select pg_temp.como('c');
select pg_temp.confere((select count(*) = 0 from colaboradores) and (select count(*) = 0 from colaborador_privado) and (select count(*) = 0 from ponto_dias)
  and (select count(*) = 0 from folha_itens) and (select count(*) = 0 from dgp), 'controller não vê colaboradores, salários, ponto, holerites nem DGP');
select pg_temp.confere((select count(*) > 0 from lancamentos_custo where ref = 'FOLHA 12/2026'), 'controller vê o custo de pessoal agregado por serviço e CC');

-- DGP: custo no mês do erro, mesmo com o RD fechado
select pg_temp.como('e'); insert into justificativas (obra_id, competencia, servico, cc, texto) select (select id from obras), '2026-11-01', servico, cc, 'Desvio conferido com a produção do mês' from rd_pendencias((select id from obras), '2026-11-01'); insert into est_justificativas (obra_id, competencia, insumo_id, texto) select o.id, '2026-11-01', s.insumo_id, 'Estoque de segurança para o mês seguinte' from obras o, lateral est_sem_justificativa(o.id, '2026-11-01') s where o.codigo = 'DEMO-001'; select fechar_mes((select id from obras), '2026-11-01');
select pg_temp.como('2');
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, quantidade, motivo, anexo_path)
  select '33333333-3333-3333-3333-333333333333', obra_id, id, '2026-11-01', 'he50', 2, '2 h em 03/11 não digitadas', 'x/dgp/folha.pdf' from colaboradores where chapa = 'EX-01';
select pg_temp.deve_falhar('select dgp_transicao(''33333333-3333-3333-3333-333333333333'', ''aprovar'')', 'ADM aprovar o próprio DGP');
select pg_temp.como('1'); select pg_temp.deve_falhar('select dgp_transicao(''33333333-3333-3333-3333-333333333333'', ''programar'')', 'DP programar DGP sem aprovação do engenheiro');
select pg_temp.como('e'); select dgp_transicao('33333333-3333-3333-3333-333333333333', 'aprovar');
select pg_temp.como('1'); select dgp_transicao('33333333-3333-3333-3333-333333333333', 'programar');
select pg_temp.confere((select valor_calculado = 34.44 and status = 'programado' from dgp), 'DGP de 2 h a 50% calculado como na folha: R$ 30,00 mais o DSR (R$ 34,44)');
select pg_temp.como('e');
select pg_temp.confere((select bool_and(l.servico = coalesce((select pd.servico from ponto_dias pd where pd.colaborador_id = (select id from colaboradores where chapa = 'EX-01') and pd.data between '2026-11-01' and '2026-11-30' and pd.servico is not null group by pd.servico order by count(*) desc, pd.servico limit 1), (select servico from colaboradores where chapa = 'EX-01'))) from lancamentos_custo l where l.ref like 'DGP %'), 'o custo do DGP vai para o serviço do mês do erro (pelo ponto) ou, sem ponto, o do cadastro');
select pg_temp.confere((select bool_and(data = '2026-11-30') and sum(valor) = 53.81 from lancamentos_custo where ref like 'DGP %'), 'custo do DGP (R$ 34,44 + R$ 19,37 de encargos) entra em novembro, mês do erro, mesmo já fechado');
select pg_temp.confere((select (snapshot->>'custo')::numeric + 53.81 = (resultado_mes(obra_id, competencia)->>'custo')::numeric from fechamentos), 'RD guarda a versão fechada original e mostra a diferença do ajuste');
reset role;
-- quadros de pessoal
select pg_temp.como('1');
select pg_temp.confere((select sum(pago_pessoas) = (select count(*) from folha_itens where competencia = '2026-12-01') and sum(pago_total) = (select round(sum(v_salario + v_insalubridade + v_periculosidade + v_gratificacao + v_he50 + v_he100 + v_noturno + v_dsr + encargos), 2) from folha_itens where competencia = '2026-12-01')
  and sum(prev_pessoas) > 0 from pessoal_quadro_funcao((select id from obras), '2026-12-01')), 'quadro por função: pago fecha com a folha do mês e o previsto vem do plano');
select pg_temp.confere((select count(*) = (select count(distinct pd.colaborador_id) from ponto_dias pd, ponto_periodo((select id from obras), '2026-12-01') pr where pd.data between pr.ini and pr.fim) and sum(he50) = (select sum(pd.he50) from ponto_dias pd, ponto_periodo((select id from obras), '2026-12-01') pr where pd.data between pr.ini and pr.fim) and bool_and(servicos is not null)
  from pessoal_colaborador_mes((select id from obras), '2026-12-01')), 'comparativo por colaborador: serviço, dias e horas extras do período');
select pg_temp.confere((select sum(realizadas) = (select sum(he50 + he100) from ponto_dias where extract(year from data) = 2026) from he_prevista_real((select id from obras), 2026)), 'horas extras realizadas por mês fecham com o ponto');
select pg_temp.como('e');
select pg_temp.confere((select count(*) = 0 from pessoal_quadro_funcao((select id from obras), '2026-12-01')), 'engenheiro não vê o quadro com valores por função');
select pg_temp.confere((folha_estimativa((select id from obras), '2026-12-01')->>'folha_fechada')::boolean, 'mês com folha fechada não tem estimativa');
reset role;
create temp table est as select (select sum(cp.salario) from colaboradores co join colaborador_privado cp on cp.colaborador_id = co.id where co.situacao = 'ativo') sal, (select leis_sociais_pct from planejamentos where status = 'aprovado' and ano = 2027) pct; grant select on est to authenticated;
select pg_temp.como('e');
select pg_temp.confere((select (j->>'folha_fechada')::boolean = false and (j->>'salarios')::numeric = (select sal from est) and (j->>'total')::numeric = round(((j->>'salarios')::numeric + (j->>'horas_extras')::numeric) * (1 + coalesce((select pct from est), 0) / 100), 2)
  from (select folha_estimativa((select id from obras), '2027-02-01') j) x), 'mês sem folha: estimativa = salários + horas extras do ponto + leis sociais do plano');
-- média de variáveis para 13º, férias e rescisão
select pg_temp.como('1');
select pg_temp.confere((select bool_and(media_variaveis(fi.colaborador_id, '2026-12-31') = round(fi.v_he50 + fi.v_he100 + fi.v_noturno + fi.v_dsr, 2)) and sum(fi.v_he50 + fi.v_he100) > 0 from folha_itens fi where fi.competencia = '2026-12-01'), 'média de variáveis = horas extras, noturno e DSR das folhas fechadas (um mês fechado: o próprio valor)');
select pg_temp.confere((select bool_and(media_variaveis(fi.colaborador_id, '2025-12-31') = 0) from folha_itens fi), 'sem folha fechada no período a média é zero');
select pg_temp.como('e'); select pg_temp.confere((select bool_and(media_variaveis(c.id, '2026-12-31') = 0) from colaboradores c), 'engenheiro não consulta a média (dado de folha)');
reset role;
-- DGP de reembolso de passagem: vai para o centro de custo do componente, sem encargos
select pg_temp.como('2');
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, valor, motivo, anexo_path, cc) select '33333333-3333-3333-3333-33333333333c', obra_id, id, '2026-11-01', 'valor', 80, 'Passagem não reembolsada', 'x/dgp/passagem.pdf', 'CC0023' from colaboradores where chapa = 'EX-01';
select pg_temp.como('e'); select dgp_transicao('33333333-3333-3333-3333-33333333333c', 'aprovar');
select pg_temp.como('1'); select dgp_transicao('33333333-3333-3333-3333-33333333333c', 'programar');
reset role;
select pg_temp.confere((select count(*) = 1 and bool_and(cc = 'CC0023' and valor = 80) from lancamentos_custo where ref = 'DGP 33333333' and descricao like '%Passagem%'), 'DGP com centro de custo informado vai para ele, sem encargos');
select 'ACEITE PESSOAL: TODOS OS TESTES PASSARAM' as resultado;
