-- Teste de aceite de férias, 13º e rescisão sobre a obra fictícia DEMO-001.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste'),
 ('00000000-0000-0000-0000-00000000000c','controller@teste'),('00000000-0000-0000-0000-00000000000e','eng@teste');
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
select usuario_definir('00000000-0000-0000-0000-00000000000e','engenheiro','Eng Teste', array(select id from obras));
reset role; select set_config('request.jwt.claim.sub','',false);
-- cenário: Colaborador A admitido em 01/06/2025 (1 ano completo em 2026); B e C admitidos em 01/11/2026
update colaboradores set admissao = '2025-06-01' where chapa = 'EX-01';
update folha_parametros set exemplo = false where ano = 2026;
create temp table ids as select chapa, id from colaboradores; grant select on ids to authenticated;

select pg_temp.confere(avos_civis('2026-11-01', '2026-12-31') = 2 and avos_civis('2026-01-01', '2026-12-31') = 12 and avos_civis('2026-11-20', '2026-12-31') = 1, 'avos de 13º: mês conta com 15 dias ou mais');

-- 13º
select pg_temp.como('e'); select pg_temp.deve_falhar('select decimo_gerar((select id from obras), 2026, 1, ''2026-11-30'')', 'engenheiro gerar 13º');
select pg_temp.como('1');
select pg_temp.confere(decimo_gerar((select id from obras), 2026, 1, '2026-11-30') = 3, '1ª parcela gerada para os 3 colaboradores ativos');
select pg_temp.confere((select bruto = 1100 and liquido = 1100 and inss = 0 from folha_eventos e join ids on ids.id = e.colaborador_id where chapa = 'EX-01' and tipo = 'decimo1'), '1ª parcela = metade do 13º, sem descontos (12/12 de R$ 2.200)');
select pg_temp.confere((select bruto = round(3500.0 * 2 / 12 / 2, 2) from folha_eventos e join ids on ids.id = e.colaborador_id where chapa = 'EX-03' and tipo = 'decimo1'), 'admitido em novembro recebe 2/12');
select pg_temp.confere(decimo_gerar((select id from obras), 2026, 1, '2026-11-30') = 0, 'gerar de novo não duplica a parcela');
select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'decimo1';
select pg_temp.confere(decimo_gerar((select id from obras), 2026, 2, '2026-12-18') = 3, '2ª parcela gerada');
select pg_temp.confere((select bruto = 2200 and descontos = 1100 and inss = folha_inss(2200, 2026) and liquido = 2200 - 1100 - inss - irrf from folha_eventos e join ids on ids.id = e.colaborador_id where chapa = 'EX-01' and tipo = 'decimo2'),
  '2ª parcela = 13º cheio − adiantamento − INSS − IRRF');

-- férias
select pg_temp.deve_falhar('select ferias_calcular((select id from ids where chapa = ''EX-02''), ''2026-12-28'', 30)', 'férias sem período aquisitivo completo');
select pg_temp.deve_falhar('select ferias_calcular((select id from ids where chapa = ''EX-01''), ''2026-12-28'', 25, 10)', 'férias com mais de 30 dias somando o abono');
select ferias_calcular((select id from ids where chapa = 'EX-01'), '2026-12-28', 20, 10);
select pg_temp.confere((select bruto = round(2200.0/30*20, 2) + round(round(2200.0/30*20, 2)/3, 2) + round(2200.0/30*10, 2) + round(round(2200.0/30*10, 2)/3, 2)
  and inss = folha_inss(round(2200.0/30*20, 2) + round(round(2200.0/30*20, 2)/3, 2), 2026) and custo = encargos from folha_eventos where tipo = 'ferias'),
  'férias de 20 dias + 1/3 + abono de 10 dias; abono fora da base do INSS; custo só dos encargos');
select evento_ajustar(id, 50, 'Diferença de média de horas extras') from folha_eventos where tipo = 'ferias';
select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'ferias';
select pg_temp.como('d');
select pg_temp.confere((select count(*) = 20 from ponto_dias p join ids on ids.id = p.colaborador_id where chapa = 'EX-01' and tipo = 'FE' and data between '2026-12-28' and '2027-01-16'), 'aprovar férias marca os 20 dias de gozo como FE no ponto');
select pg_temp.confere((select round(sum(valor), 2) from lancamentos_custo where ref like 'EVT %' and descricao like 'Férias%') = (select custo from folha_eventos where tipo = 'ferias'), 'custo das férias (encargos + ajuste) lançado na obra');

-- rescisão sem justa causa do Colaborador A em 15/12/2026 (1 ano completo → aviso de 33 dias)
select pg_temp.como('1');
select pg_temp.deve_falhar('select rescisao_calcular((select id from ids where chapa = ''EX-02''), ''2026-12-15'', ''sem_justa_causa'')', 'rescisão sem justa causa sem informar o saldo do FGTS');
select rescisao_calcular((select id from ids where chapa = 'EX-02'), '2026-12-15', 'sem_justa_causa', false, 400);
select pg_temp.confere((select (parametros->>'aviso_dias')::int = 30 and (parametros->>'ferias_vencidas')::int = 0 and (parametros->>'ferias_avos')::int = 2 and (parametros->>'avos_13')::int = 2
  and (parametros->>'projecao')::date = '2027-01-14' from folha_eventos where tipo = 'rescisao'), 'aviso de 30 dias projeta o contrato para 14/01/2027: 2/12 de férias e 2/12 de 13º (o de 2026 ainda não quitado)');
select pg_temp.confere((select custo = 2200 + 160 + encargos and bruto = 2200 + round(2200.0*2/12, 2) + round(2200.0*2/12, 2) + round(round(2200.0*2/12, 2)/3, 2) and descontos = round(round(2200.0*2/12, 2)/2, 2) from folha_eventos where tipo = 'rescisao'),
  'verbas: aviso + 13º proporcional (descontada a 1ª parcela) + férias proporcionais + 1/3; custo = aviso + multa de 40% do FGTS + encargos');
select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'rescisao';
select pg_temp.confere((select situacao = 'desligado' and demissao = '2026-12-15' from colaboradores where chapa = 'EX-02'), 'aprovar a rescisão desliga o colaborador na data informada');
select pg_temp.confere((select status = 'cancelado' from folha_eventos e join ids on ids.id = e.colaborador_id where chapa = 'EX-02' and tipo = 'decimo2'), '2ª parcela pendente do desligado é cancelada (substituída pela rescisão)');
select pg_temp.deve_falhar('select rescisao_calcular((select id from ids where chapa = ''EX-02''), ''2026-12-15'', ''pedido'')', 'segunda rescisão do mesmo colaborador');
select rescisao_calcular((select id from ids where chapa = 'EX-03'), '2026-12-15', 'justa_causa');
select pg_temp.confere((select bruto = 0 and custo = 0 from folha_eventos e join ids on ids.id = e.colaborador_id where chapa = 'EX-03' and tipo = 'rescisao'), 'justa causa sem férias vencidas: nenhuma verba rescisória');
select evento_transicao(e.id, 'cancelar', 'Cálculo de teste') from folha_eventos e join ids on ids.id = e.colaborador_id where chapa = 'EX-03' and tipo = 'rescisao';

-- acesso e tabelas de exemplo
select pg_temp.como('c'); select pg_temp.confere((select count(*) = 0 from folha_eventos), 'controller não vê recibos de férias, 13º nem rescisão');
select pg_temp.como('e'); select pg_temp.confere((select count(*) = 0 from folha_eventos), 'engenheiro não vê recibos individuais');
reset role; select set_config('request.jwt.claim.sub','',false); update folha_parametros set exemplo = true where ano = 2027;
select pg_temp.como('1'); select decimo_gerar((select id from obras), 2027, 1, '2027-11-30');
select pg_temp.deve_falhar('select evento_transicao((select id from folha_eventos where tipo = ''decimo1'' and status = ''calculado'' limit 1), ''aprovar'')', 'aprovar cálculo feito com tabelas de exemplo');
reset role;
select 'ACEITE FÉRIAS/13º/RESCISÃO: TODOS OS TESTES PASSARAM' as resultado;
