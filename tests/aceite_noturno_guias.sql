-- Teste de aceite: adicional noturno, guias da folha em contas a pagar e conferência de alimentação (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-000000000002','adm@teste');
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
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
select usuario_definir('00000000-0000-0000-0000-00000000000c','controller','Controller Teste', array(select id from obras));
select usuario_definir('00000000-0000-0000-0000-000000000002','adm','ADM Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
insert into regras (chave, valor) values ('ponto_antecipado', 'true'::jsonb) on conflict do nothing;   -- o cenário envia o ponto de dezembro antes de 25/12 (revisão 4: por padrão, só depois do fim do período)
update folha_parametros set exemplo = false where ano = 2026;
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;

-- ------------------------------------------------------------ adicional noturno
select pg_temp.como('2');
update ponto_dias set entrada = '19:00', saida = '04:00', intervalo_min = 60 where data = '2026-12-07' and colaborador_id = (select id from ids where chapa = 'EX-01');
update ponto_dias set entrada = '03:00', saida = '12:00', intervalo_min = 60 where data = '2026-12-08' and colaborador_id = (select id from ids where chapa = 'EX-02');
select pg_temp.confere((select horas_trab = 8 and h_noturnas = 6 from ponto_dias where data = '2026-12-07' and colaborador_id = (select id from ids where chapa = 'EX-01')), 'turno 19h–04h: 6 h dentro da janela 22h–05h');
select pg_temp.confere((select h_noturnas = 2 from ponto_dias where data = '2026-12-08' and colaborador_id = (select id from ids where chapa = 'EX-02')), 'turno 03h–12h: 2 h noturnas (madrugada do mesmo dia)');
select pg_temp.confere((select sum(h_noturnas) = 8 from ponto_dias), 'turno diurno não gera hora noturna');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select c.obra_id, c.id, d::date, case when extract(dow from d) = 0 then 'D' else 'T' end,
         case when extract(dow from d) = 0 then null else '07:00'::time end, case when extract(dow from d) = 0 then null else '16:00'::time end
  from ids c, generate_series('2026-12-13'::date, current_date, '1 day') d
  where not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date);
select ponto_transicao((select id from o), '2026-12-01', 'enviar');
select pg_temp.como('d'); select ponto_transicao((select id from o), '2026-12-01', 'aprovar');
select pg_temp.como('1'); select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select noturno_h = 6 and v_noturno = 13.71 from folha_itens where colaborador_id = (select id from ids where chapa = 'EX-01')),
  'adicional noturno: 6 h × 60/52,5 (hora reduzida) × R$ 10,00 × 20% = R$ 13,71');
select pg_temp.confere((select bool_and(bruto = v_salario + v_he50 + v_he100 + v_noturno + v_dsr + v_gratificacao + v_reembolso) from folha_itens), 'adicional noturno compõe o bruto');
select pg_temp.confere((select bool_and(inss = folha_inss(bruto - v_reembolso, 2026) and inss_patronal = round((bruto - v_reembolso) * 28.8 / 100, 2)) from folha_itens),
  'adicional noturno entra na base do INSS; parte patronal (20% + RAT 3% + terceiros 5,8%) guardada para a guia');
update ponto_config set noturno_hora_reduzida = false, noturno_pct = 25 where obra_id = (select id from o);
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select v_noturno = 13.71 from folha_itens where colaborador_id = (select id from ids where chapa = 'EX-01')), 'período de ponto já aprovado segue a configuração antiga do noturno');
select pg_temp.confere((select noturno_pct = 25 and not noturno_hora_reduzida from ponto_cfg((select id from o), date '2027-01-10')), 'percentual e hora reduzida são configuráveis por obra e valem para os períodos seguintes');
update ponto_config set noturno_hora_reduzida = true, noturno_pct = 20 where obra_id = (select id from o);
select folha_calcular((select id from o), '2026-12-01');

-- ------------------------------------------------------------ guias da folha
select pg_temp.confere((select count(*) = 0 from folha_guias()), 'antes de fechar a folha não existe guia');
select folha_fechar((select id from o), '2026-12-01');
select pg_temp.confere((select valor = (select sum(inss + inss_patronal) from folha_itens) and vencimento = '2027-01-20' and favorecido = 'Receita Federal' from folha_guias() where tributo = 'INSS'),
  'guia do INSS = segurados + patronal, vence em 20/01/2027');
select pg_temp.confere((select valor = (select sum(fgts) from folha_itens) from folha_guias() where tributo = 'FGTS'), 'guia do FGTS = 8% da base');
select pg_temp.confere((select count(*) from folha_guias() where tributo = 'IRRF') = (select (sum(irrf) > 0)::int from folha_itens), 'guia de IRRF só existe quando há imposto retido');
select decimo_gerar((select id from o), 2026, 1, '2026-11-30');
select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'decimo1';
select pg_temp.confere((select vencimento = '2026-12-18' and valor = (select sum(fgts) from folha_eventos where tipo = 'decimo1') from folha_guias() where tributo = 'FGTS' and competencia = '2026-11-01'),
  'FGTS do 13º entra na guia do mês; dia 20 no domingo antecipa para a sexta (18/12/2026)');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from folha_guias()), 'controller não enxerga as guias da folha');
select pg_temp.como('d');
select pg_temp.confere((select count(*) from fin_titulos() where origem = 'guia_folha') = (select count(*) from folha_guias()), 'guias aparecem em contas a pagar');
insert into fin_contas (id, nome, banco, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 'Banco de exemplo', 100000, '2026-12-01');
create temp table g as select origem_id, valor from fin_titulos() where origem = 'guia_folha' and documento like 'Guia do FGTS Digital 12/2026';
select fin_baixar('guia_folha', (select origem_id from g), current_date, '44444444-4444-4444-4444-444444444444', (select valor from g), 0, 0, 0, 'PIX');
select pg_temp.confere((select situacao = 'pago' from fin_titulos() where origem = 'guia_folha' and origem_id = (select origem_id from g)), 'guia baixada fica paga');
select pg_temp.deve_falhar('select fin_baixar(''guia_folha'', (select origem_id from g), current_date, ''44444444-4444-4444-4444-444444444444'', 10)', 'pagar a mesma guia duas vezes');
select pg_temp.confere((select historico = 'Guia de FGTS · folha 12/2026' and debito = '2.1.02' and valor = (select valor from g)
  from ctb_lancamentos(current_date, current_date) where origem_id = 'guia_folha:' || (select origem_id from g)), 'pagamento da guia baixa "salários e encargos a pagar" na contabilidade');

-- ------------------------------------------------------------ alimentação por fornecedor
reset role; select set_config('request.jwt.claim.sub','',false);
insert into fornecedores (id, razao) values ('55555555-5555-5555-5555-555555555555', 'Restaurante de exemplo'), ('66666666-6666-6666-6666-666666666666', 'Marmitaria de exemplo');
create temp table n as select count(*) filter (where almoco and data < '2026-12-07') antes, count(*) filter (where almoco and data >= '2026-12-07') depois, count(*) filter (where cafe) cafes
  from ponto_dias where data between '2026-11-26' and '2026-12-12';
grant select on n to authenticated;
select pg_temp.como('c'); select pg_temp.deve_falhar('insert into alim_contratos (obra_id, fornecedor_id, refeicao, preco, inicio) values ((select id from o), ''55555555-5555-5555-5555-555555555555'', ''almoco'', 20, ''2026-11-01'')', 'controller cadastrar fornecedor de refeição');
select pg_temp.como('2');
insert into alim_contratos (obra_id, fornecedor_id, refeicao, preco, inicio) values ((select id from o), '55555555-5555-5555-5555-555555555555', 'almoco', 20, '2026-11-01');
select pg_temp.confere((select sum(qtd) = (select antes + depois from n) and sum(valor) = (select (antes + depois) * 20 from n) from alim_mapa((select id from o), '2026-11-26', '2026-12-12') where refeicao = 'almoco' and fornecedor = 'Restaurante de exemplo'),
  'almoços marcados no ponto × preço do fornecedor');
select pg_temp.confere((select sum(qtd) = (select cafes from n) and bool_and(fornecedor_id is null) and sum(valor) = 0 from alim_mapa((select id from o), '2026-11-26', '2026-12-12') where refeicao = 'cafe'),
  'refeição sem fornecedor definido aparece em separado, sem valor');
insert into alim_contratos (obra_id, fornecedor_id, equipe_id, refeicao, preco, inicio) select (select id from o), '66666666-6666-6666-6666-666666666666', id, 'almoco', 25, '2026-12-07' from equipes;
select pg_temp.confere((select sum(valor) filter (where fornecedor = 'Restaurante de exemplo') = (select antes * 20 from n) and sum(valor) filter (where fornecedor = 'Marmitaria de exemplo') = (select depois * 25 from n)
  from alim_mapa((select id from o), '2026-11-26', '2026-12-12') where refeicao = 'almoco'), 'regra da equipe e do período prevalece sobre a regra geral');
reset role; select set_config('request.jwt.claim.sub','',false);
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) values ('77777777-7777-7777-7777-777777777777', (select id from o), '55555555-5555-5555-5555-555555555555', '901', '2026-12-10', 'aprovada', 'Refeições da 1ª quinzena');
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) values ('77777777-7777-7777-7777-777777777777', 'Almoço', 1, 500, 'SER.PAV', 'CC0003');
select pg_temp.como('2');
select pg_temp.confere((select valor = 500 and ini is null from alim_nfs((select id from o)) where compra_id = '77777777-7777-7777-7777-777777777777'), 'NF de alimentação aparece para conferência, ainda sem período');
insert into alim_nf (compra_id, obra_id, ini, fim) values ('77777777-7777-7777-7777-777777777777', (select id from o), '2026-11-26', '2026-12-06');
select pg_temp.confere((select ini = '2026-11-26' and fim = '2026-12-06' from alim_nfs((select id from o)) where compra_id = '77777777-7777-7777-7777-777777777777'), 'NF vinculada ao período de refeições que ela cobra');
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 1 from alim_nfs((select id from o))), 'controller consulta a conferência');
delete from alim_nf;
select pg_temp.confere((select count(*) = 1 from alim_nfs((select id from o)) where ini is not null), 'controller não consegue desfazer o vínculo da NF');
\echo ACEITE NOTURNO, GUIAS E ALIMENTAÇÃO: TODOS OS TESTES PASSARAM
