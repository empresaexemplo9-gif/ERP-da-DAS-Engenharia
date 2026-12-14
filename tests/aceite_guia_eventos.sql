-- Teste de aceite: contribuição patronal de férias, 13º e rescisão nas guias (obra fictícia DEMO-001).
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000d','diretor@teste'),('00000000-0000-0000-0000-000000000001','dp@teste');
grant usage on schema public, auth to authenticated;
create or replace function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',false), set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000'||u,false) $$;
create or replace function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
select pg_temp.como('d');
select usuario_definir('00000000-0000-0000-0000-000000000001','dp','DP Teste', '{}');
reset role; select set_config('request.jwt.claim.sub','',false);
update folha_parametros set exemplo = false where ano = 2026;
update colaboradores set admissao = '2025-06-01' where chapa = 'EX-01';
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to authenticated;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to authenticated;
select pg_temp.como('1');
-- 13º: 1ª parcela em novembro (só FGTS), 2ª em dezembro (INSS em guia própria, vencimento 20/12 → sexta 18/12/2026)
select decimo_gerar((select id from o), 2026, 1, '2026-11-30'); select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'decimo1';
select pg_temp.confere((select count(*) = 1 and bool_and(tributo = 'FGTS') from folha_guias() where competencia = '2026-11-01'), '1ª parcela do 13º: só FGTS, sem INSS');
select decimo_gerar((select id from o), 2026, 2, '2026-12-18'); select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'decimo2';
create temp table d2 as select sum(inss) seg, sum(encargos - fgts) pat, sum(bruto) v13 from folha_eventos where tipo = 'decimo2'; grant select on d2 to authenticated;
select pg_temp.confere((select pat = (select sum(round(bruto * 28.8 / 100, 2)) from folha_eventos where tipo = 'decimo2') and pat > 0 from d2), 'parte patronal do 13º = 28,8% (20% + RAT 3% + terceiros 5,8%) do 13º cheio');
select pg_temp.confere((select valor = (select seg + pat from d2) and vencimento = '2026-12-18' and documento = 'DARF previdenciário do 13º 12/2026' from folha_guias() where tributo = 'INSS13'),
  'guia do INSS do 13º = segurados + empresa, vence em 20/12 (antecipado para sexta, 18/12/2026)');
select pg_temp.confere((select count(*) = 0 from folha_guias() where tributo = 'INSS' and competencia = '2026-12-01'), 'o INSS do 13º não se mistura com a guia mensal');
-- férias em dezembro: INSS retido + patronal na guia mensal
select ferias_calcular((select id from ids where chapa = 'EX-01'), '2026-12-28', 30); select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'ferias';
select pg_temp.confere((select valor = (select inss + round((bruto) * 28.8 / 100, 2) from folha_eventos where tipo = 'ferias') and vencimento = '2027-01-20' from folha_guias() where tributo = 'INSS' and competencia = '2026-12-01'),
  'férias: guia do INSS do mês = retido do colaborador + 28,8% da empresa sobre férias + 1/3');
-- rescisão em dezembro: 13º proporcional tributado entra na guia normal do mês; FGTS rescisório fica fora
create temp table antes as select coalesce(sum(valor) filter (where tributo = 'INSS'), 0) inss, coalesce(sum(valor) filter (where tributo = 'FGTS'), 0) fgts from folha_guias() where competencia = '2026-12-01'; grant select on antes to authenticated;
select rescisao_calcular((select id from ids where chapa = 'EX-03'), '2026-12-10', 'justa_causa', false, 1000, 0); 
select rescisao_calcular((select id from ids where chapa = 'EX-02'), '2026-12-10', 'sem_justa_causa', false, 1000, 0);
select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'rescisao';
create temp table r as select sum(inss) seg, sum(encargos - fgts) pat, sum(fgts) fgts from folha_eventos where tipo = 'rescisao'; grant select on r to authenticated;
select pg_temp.confere((select valor - (select inss from antes) = (select seg + pat from r) from folha_guias() where tributo = 'INSS' and competencia = '2026-12-01'), 'rescisão: INSS do 13º proporcional (retido + empresa) soma na guia do mês');
select pg_temp.confere((select fgts > 0 from r) and (select coalesce(sum(valor), 0) = (select fgts from antes) from folha_guias() where tributo = 'FGTS' and competencia = '2026-12-01'), 'FGTS da rescisão continua fora da guia mensal (guia rescisória)');
-- guia rescisória: uma por rescisão, FGTS das verbas + multa de 40% sobre o saldo de R$ 1.000, vence 10 dias depois do desligamento
select pg_temp.confere((select valor = (select fgts from folha_eventos where tipo = 'rescisao' and colaborador_id = (select id from ids where chapa = 'EX-02')) + 400
  and vencimento = '2026-12-20' and descricao like 'FGTS rescisório · Colaborador B (verbas rescisórias + multa)%' and favorecido = 'Caixa Econômica Federal'
  from folha_guias() where tributo like 'GRRF EX-02%'), 'sem justa causa: FGTS do aviso e do 13º + multa de 40% (R$ 400,00), vencimento em 20/12/2026');
select pg_temp.confere((select count(*) = 0 from folha_guias() where tributo like 'GRRF EX-03%'), 'justa causa sem verbas com FGTS: não gera guia rescisória');
select pg_temp.confere((select count(*) = 1 from folha_guias() where tributo like 'GRRF%'), 'uma guia por rescisão');
select pg_temp.como('d');
insert into fin_contas (id, nome, saldo_inicial, data_saldo) values ('44444444-4444-4444-4444-444444444444', 'Conta movimento', 100000, '2026-12-01');
create temp table gr as select origem_id, valor from fin_titulos() where origem = 'guia_folha' and origem_id like '%:GRRF EX-02%';
select fin_baixar('guia_folha', (select origem_id from gr), current_date, '44444444-4444-4444-4444-444444444444', (select valor from gr), 0, 0, 0, 'PIX');
select pg_temp.confere((select situacao = 'pago' from fin_titulos() where origem_id = (select origem_id from gr)) and (select historico like 'Guia de GRRF EX-02%' from ctb_lancamentos(current_date, current_date) where origem_id = 'guia_folha:' || (select origem_id from gr)),
  'guia rescisória é paga pelo financeiro e contabilizada');
select pg_temp.confere((select count(*) from fin_titulos() where origem = 'guia_folha') = (select count(*) from folha_guias()) and (select count(*) = 1 from fin_titulos() where origem = 'guia_folha' and origem_id like '%:INSS13'), 'guia do 13º aparece em contas a pagar');
\echo ACEITE GUIA PATRONAL DE FÉRIAS, 13º E RESCISÃO: TODOS OS TESTES PASSARAM
