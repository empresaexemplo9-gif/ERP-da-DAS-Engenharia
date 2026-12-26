-- Teste de aceite da revisão 4 · pessoal, ponto, alimentação e folha (migração 0113), sobre a obra fictícia DEMO-001.
-- Roda inteiro dentro de uma transação desfeita no fim: psql erp -v ON_ERROR_STOP=1 -f tests/aceite_revisao4_pessoal.sql
\set ON_ERROR_STOP 1
begin;
insert into auth.users (id, email) values ('a4000000-0000-0000-0000-00000000000d','r4d@teste'),('a4000000-0000-0000-0000-00000000000e','r4e@teste'),('a4000000-0000-0000-0000-000000000001','r4dp@teste'),
  ('a4000000-0000-0000-0000-000000000002','r4adm@teste'),('a4000000-0000-0000-0000-000000000003','r4fin@teste') on conflict do nothing;
insert into perfis (user_id, nome, perfil) values ('a4000000-0000-0000-0000-00000000000d','Dir R4','diretor'),('a4000000-0000-0000-0000-00000000000e','Eng R4','engenheiro'),('a4000000-0000-0000-0000-000000000001','DP R4','dp'),
  ('a4000000-0000-0000-0000-000000000002','ADM R4','adm'),('a4000000-0000-0000-0000-000000000003','Fin R4','financeiro') on conflict (user_id) do update set perfil = excluded.perfil, nome = excluded.nome;
insert into usuario_obras (user_id, obra_id) select u, o.id from obras o, unnest(array['a4000000-0000-0000-0000-00000000000e','a4000000-0000-0000-0000-000000000002']::uuid[]) u where o.codigo = 'DEMO-001' on conflict do nothing;
grant usage on schema public, auth to authenticated;
create function pg_temp.como(u text) returns void language sql as $$
  select set_config('role','authenticated',true), set_config('request.jwt.claim.sub','a4000000-0000-0000-0000-00000000000'||u,true) $$;
create function pg_temp.root() returns void language sql as $$ select set_config('role','postgres',true), set_config('request.jwt.claim.sub','',true) $$;
create function pg_temp.deve_falhar(q text, rotulo text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK  bloqueado: % → %', rotulo, sqlerrm; return; end;
  raise exception 'FALHA: "%" deveria ter sido bloqueado', rotulo;
end $$;
create function pg_temp.confere(cond boolean, rotulo text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALHA: %', rotulo; end if; raise notice 'OK  %', rotulo; end $$;
create temp table o as select id from obras where codigo = 'DEMO-001'; grant select on o to public;
create temp table ids as select chapa, id, obra_id from colaboradores; grant select on ids to public;
update folha_parametros set exemplo = false;

-- 1. ADM não altera salário, conta nem cadastro de colaborador ativo; equipe, serviço e alojamento continuam com a obra
select pg_temp.como('2');
select pg_temp.deve_falhar($$update colaborador_privado set salario = 9999 where colaborador_id = (select id from ids where chapa = 'EX-01')$$, 'ADM muda o salário de colaborador ativo');
select pg_temp.deve_falhar($$update colaborador_privado set pix_tipo = 'email', pix_chave = 'x@y' where colaborador_id = (select id from ids where chapa = 'EX-01')$$, 'ADM muda o PIX de colaborador ativo');
select pg_temp.deve_falhar($$update colaboradores set nome = 'Outro', esocial_recibo = 'X' where chapa = 'EX-01'$$, 'ADM muda nome e recibo do eSocial de colaborador ativo');
update colaboradores set alojado = true where chapa = 'EX-01';
update colaborador_privado set salario = salario where colaborador_id = (select id from ids where chapa = 'EX-01');
select pg_temp.confere((select alojado from colaboradores where chapa = 'EX-01'), 'ADM segue alterando alojamento (e equipe e serviço) do colaborador ativo');
select pg_temp.como('1');
update colaborador_privado set dependentes = dependentes where colaborador_id = (select id from ids where chapa = 'EX-01');
update colaborador_privado set banco = 'Banco fictício' where colaborador_id = (select id from ids where chapa = 'EX-01');
select pg_temp.confere((select banco = 'Banco fictício' from colaborador_privado p join ids on ids.id = p.colaborador_id where chapa = 'EX-01'), 'DP altera os dados privados do colaborador ativo');

-- 3 e 13. anexos do fluxo para engenheiro e financeiro; financeiro vê o nome nos DGP
select pg_temp.root();
select pg_temp.confere((select count(*) = 1 from pg_policies where schemaname = 'storage' and policyname = 'pessoal_sel_fluxo' and qual like '%engenheiro%' and qual like '%financeiro%' and qual like '%dgp%' and qual like '%ponto%'),
  'bucket pessoal: engenheiro lê dgp/ e ponto/, financeiro lê dgp/');

-- 4 e 14. ponto: período travado, data futura e envio antes do fim do período
insert into ponto_periodos (obra_id, competencia, status) select id, '2026-11-01', 'folha_fechada' from o;
select set_config('app.rpc', '1', true);
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, '2026-11-20', 'T', '07:00', '16:00' from ids where chapa = 'EX-01';
insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, valor, memoria) select obra_id, id, '2026-11-01', 'gratificacao', 500, 'prêmio de novembro (r4)' from ids where chapa = 'EX-01';
select set_config('app.rpc', '', true);
select pg_temp.como('2');
select pg_temp.deve_falhar($$update ponto_dias set data = current_date where data = '2026-11-20'$$, 'mover dia de período fechado para período aberto');
select pg_temp.deve_falhar($$update ponto_extras set competencia = '2026-12-01' where memoria = 'prêmio de novembro (r4)'$$, 'mover lançamento complementar de período fechado para aberto');
select pg_temp.deve_falhar($$insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, current_date + 30, 'T', '07:00', '16:00' from ids where chapa = 'EX-01'$$, 'ponto em data futura');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida)
  select i.obra_id, i.id, d::date, case when extract(dow from d) = 0 then 'D' else 'T' end, case when extract(dow from d) = 0 then null else '07:00'::time end, case when extract(dow from d) = 0 then null else '11:00'::time end
  from ids i, generate_series('2026-11-26'::date, least(current_date, '2026-12-24'::date), '1 day') d where d::date <> '2026-12-25' on conflict do nothing;
do $$ begin
  if current_date < '2026-12-25' then
    perform pg_temp.deve_falhar($q$select ponto_transicao((select id from o), '2026-12-01', 'enviar')$q$, 'enviar o ponto antes do último dia do período');
  end if;
end $$;
select pg_temp.root();
insert into regras (chave, valor) values ('ponto_antecipado', 'true') on conflict do nothing;
select pg_temp.como('2');
insert into ponto_dias (obra_id, colaborador_id, data, tipo, entrada, saida) select obra_id, id, current_date + 30, 'T', '07:00', '16:00' from ids where chapa = 'EX-02';
select pg_temp.confere((select count(*) = 1 from ponto_dias where data = current_date + 30), 'com a regra "ponto_antecipado", o ponto em data futura é aceito');
delete from ponto_dias where data = current_date + 30;

-- 2. folha usa a configuração vigente no fim do período de ponto
select pg_temp.root(); insert into ponto_periodos (obra_id, competencia, status) select id, '2026-12-01', 'aprovado' from o;
select pg_temp.como('1');
select folha_calcular((select id from o), '2026-12-01');
create temp table antes as select colaborador_id, he50_h, v_he50 from folha_itens where competencia = '2026-12-01'; grant select on antes to public;
update ponto_config set he_pct_normal = he_pct_normal + 20 where obra_id = (select id from o);   -- vale só para os períodos ainda abertos
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select bool_and(f.v_he50 = a.v_he50) and sum(a.v_he50) > 0 from folha_itens f join antes a using (colaborador_id) where f.competencia = '2026-12-01'),
  'mudar o percentual da hora extra não altera a folha de período já aprovado');

-- 19. folha por rubrica separa a premiação
select ponto_acima_definir((select id from o), '2026-12-01', 'premiacao', 'teste da rubrica de premiação');
select pg_temp.root();
update ponto_dias set saida = '20:00' where data = '2026-12-01' and colaborador_id = (select id from ids where chapa = 'EX-01');
select pg_temp.como('1');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select sum(valor) filter (where chave = 'premiacao') > 0 and sum(valor) filter (where chave = 'premiacao') = (select v_premiacao from folha_itens f join ids on ids.id = f.colaborador_id where chapa = 'EX-01' and competencia = '2026-12-01')
  and coalesce(sum(valor) filter (where chave = 'gratificacao'), 0) = 0 from folha_por_rubrica((select id from o), '2026-12-01') where chapa = 'EX-01'), 'folha por rubrica: premiação na rubrica própria, fora de gratificações');
select ponto_acima_definir((select id from o), '2026-12-01', 'pagar', 'volta ao padrão');

-- 5, 6, 7 e 8. DGP
select pg_temp.root(); delete from ponto_periodos where competencia = '2026-12-01'; delete from folha_itens where competencia = '2026-12-01';
-- O DGP "na próxima folha" entra na competência em que o dia de hoje cai. O teste confere a folha de 12/2026: fixa o "hoje" dentro dela
-- para não depender do dia em que roda (a partir do dia 26 a folha aberta já é a do mês seguinte). Desfeito no fim do bloco.
create or replace function hoje_br() returns date language sql stable as $$ select date '2026-12-20' $$;
select set_config('app.rpc', '1', true);
delete from ponto_dias where colaborador_id = (select id from ids where chapa = 'EX-03') and data > '2026-11-20';
update colaboradores set situacao = 'desligado', demissao = '2026-11-20' where chapa = 'EX-03';
select set_config('app.rpc', '', true);
select pg_temp.como('2');
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, valor, motivo, anexo_path, forma, cc) select 'a4333333-0000-0000-0000-000000000001', obra_id, id, '2026-11-01', 'valor', 300, 'passagem não reembolsada', 'x/dgp/p.pdf', 'proxima_folha', 'CC0023' from ids where chapa = 'EX-01';
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, valor, motivo, anexo_path, forma) select 'a4333333-0000-0000-0000-000000000002', obra_id, id, '2026-11-01', 'desconto', 200, 'vale não descontado', 'x/dgp/p.pdf', 'avulso' from ids where chapa = 'EX-02';
insert into dgp (id, obra_id, colaborador_id, competencia_ref, tipo, quantidade, motivo, anexo_path, forma) select 'a4333333-0000-0000-0000-000000000003', obra_id, id, '2026-11-01', 'he50', 10, 'horas do ex-colaborador', 'x/dgp/p.pdf', 'proxima_folha' from ids where chapa = 'EX-03';
select pg_temp.confere((select forma = 'proxima_folha' from dgp where id = 'a4333333-0000-0000-0000-000000000002'), 'DGP de desconto vai sempre para a próxima folha');
select pg_temp.como('e'); select dgp_transicao(id, 'aprovar') from dgp where id::text like 'a4333333-0000%';
select pg_temp.como('1');
select dgp_transicao('a4333333-0000-0000-0000-000000000001', 'programar'), dgp_transicao('a4333333-0000-0000-0000-000000000002', 'programar');
select pg_temp.deve_falhar($$select dgp_transicao('a4333333-0000-0000-0000-000000000003', 'programar')$$, 'DGP na próxima folha de quem foi desligado antes do período');
select pg_temp.confere((select count(*) filter (where tipo = 'reembolso' and valor = 300) = 1 and count(*) filter (where tipo = 'desconto' and valor = 200) = 1 from ponto_extras where subtipo = 'DGP'),
  'DGP com centro de custo entra na folha como reembolso; o desconto entra como desconto');
select pg_temp.como('2');
select pg_temp.deve_falhar($$update ponto_extras set valor = 5000 where subtipo = 'DGP'$$, 'ADM altera o lançamento gerado pelo DGP');
select set_config('app.motivo', 'teste', true);
select pg_temp.deve_falhar($$delete from ponto_extras where subtipo = 'DGP'$$, 'ADM exclui o lançamento gerado pelo DGP');
select pg_temp.deve_falhar($$insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, subtipo, valor, memoria) select obra_id, id, '2026-12-01', 'gratificacao', 'DGP', 10, 'x' from ids where chapa = 'EX-01'$$, 'lançar à mão com o detalhe DGP');
select set_config('app.motivo', '', true);
select pg_temp.como('3');
select pg_temp.confere((select count(*) = 2 from dgp d join colaboradores c on c.id = d.colaborador_id where d.status = 'programado'), 'financeiro vê o nome do colaborador dos DGP');
select pg_temp.root(); insert into ponto_periodos (obra_id, competencia, status) select id, '2026-12-01', 'aprovado' from o;
-- um DGP programado cujo colaborador não está na folha (caso antigo) não é baixado no fechamento
select set_config('app.rpc', '1', true);
update dgp set status = 'programado', folha_competencia = '2026-12-01', valor_calculado = 1 where id = 'a4333333-0000-0000-0000-000000000003';
select set_config('app.rpc', '', true);
select pg_temp.como('1');
select folha_calcular((select id from o), '2026-12-01');
select pg_temp.confere((select f.v_reembolso = 300 and f.v_gratificacao = 0 and f.inss = folha_inss(f.bruto - 300, 2026) from folha_itens f join ids on ids.id = f.colaborador_id where chapa = 'EX-01' and competencia = '2026-12-01'),
  'reembolso do DGP na folha sem INSS');
select pg_temp.confere((select f.v_desconto = 200 from folha_itens f join ids on ids.id = f.colaborador_id where chapa = 'EX-02' and competencia = '2026-12-01'), 'desconto do DGP descontado na folha');
select folha_fechar((select id from o), '2026-12-01');
select pg_temp.root();
create or replace function hoje_br() returns date language sql stable as $$ select (now() at time zone 'America/Sao_Paulo')::date $$;
select pg_temp.confere((select count(*) filter (where status = 'pago') = 2 and bool_or(status = 'programado' and id = 'a4333333-0000-0000-0000-000000000003') from dgp where id::text like 'a4333333-0000%'),
  'fechar a folha baixa só os DGP de quem está nela');
select pg_temp.confere((select coalesce(sum(valor), 0) = 0 from lancamentos_custo where origem = 'folha' and cc = 'CC0023' and data = '2026-12-31')
  and (select sum(valor) = 300 from lancamentos_custo where origem = 'folha' and cc = 'CC0023' and data = '2026-11-30' and ref like 'DGP %'), 'custo do reembolso fica só no mês do erro, no centro de custo do DGP');

-- 9. férias fracionadas: saldo em dias
select set_config('app.rpc', '1', true);
update colaboradores set admissao = '2024-11-01' where chapa = 'EX-02';
select set_config('app.rpc', '', true);
select pg_temp.como('1');
select evento_transicao(ferias_calcular((select id from ids where chapa = 'EX-02'), '2027-02-01', 15), 'aprovar');
select evento_transicao(ferias_calcular((select id from ids where chapa = 'EX-02'), '2027-03-01', 15), 'aprovar');
select evento_transicao(ferias_calcular((select id from ids where chapa = 'EX-02'), '2027-04-01', 20), 'aprovar');
select pg_temp.deve_falhar($$select ferias_calcular((select id from ids where chapa = 'EX-02'), '2027-05-03', 20)$$, 'férias além do saldo (restam 10 dias de 60)');
select rescisao_calcular((select id from ids where chapa = 'EX-02'), '2027-05-10', 'sem_justa_causa', true, 1000);
select pg_temp.confere((select (parametros->>'ferias_vencidas')::int = 10 and exists (select 1 from jsonb_array_elements(rubricas) x where x->>'r' = 'Férias vencidas (10 dia(s))' and (x->>'v')::numeric = round((parametros->>'salario')::numeric * 10 / 30, 2))
  from folha_eventos where tipo = 'rescisao' and colaborador_id = (select id from ids where chapa = 'EX-02')), 'rescisão indeniza os 10 dias de férias vencidas que restaram');
-- férias com gozo em período de ponto já enviado
select pg_temp.root(); insert into ponto_periodos (obra_id, competencia, status) select id, '2027-07-01', 'enviado' from o;
select set_config('app.rpc', '1', true); update colaboradores set admissao = '2025-06-01' where chapa = 'EX-01'; select set_config('app.rpc', '', true);
select pg_temp.como('1');
select ferias_calcular((select id from ids where chapa = 'EX-01'), '2027-07-01', 10);
select pg_temp.deve_falhar($$select evento_transicao(id, 'aprovar') from folha_eventos where tipo = 'ferias' and status = 'calculado'$$, 'aprovar férias com gozo em período de ponto já enviado');

-- 10 e 16. alimentação
select pg_temp.root(); select set_config('app.rpc', '1', true);
insert into alim_contratos (obra_id, fornecedor_id, refeicao, preco, inicio) select o.id, (select id from fornecedores order by razao limit 1), 'almoco', 20, '2026-11-01' from o;
update ponto_dias set almoco = true where data between '2026-12-07' and '2026-12-11' and colaborador_id in (select id from ids where chapa in ('EX-01','EX-02'));   -- 10 almoços = R$ 200
insert into compras (id, obra_id, fornecedor_id, numero, data_emissao, status, obs) select x.id, o.id, (select id from fornecedores order by razao limit 1), x.n, '2026-12-12', 'aguardando_diretor', 'Refeições de 07 a 11/12'
  from o, (values ('a4777777-0000-0000-0000-000000000001'::uuid, 'R4-901'), ('a4777777-0000-0000-0000-000000000002', 'R4-902'), ('a4777777-0000-0000-0000-000000000003', 'R4-903')) x(id, n);
insert into compra_itens (compra_id, descricao, quantidade, valor_unit, servico, cc) select id, 'almoços', case numero when 'R4-903' then 10 else 5 end, 20, 'SER.PAV', 'CC0003' from compras where numero like 'R4-90%';
insert into alim_nf (compra_id, obra_id, ini, fim) select id, obra_id, '2026-12-07', '2026-12-11' from compras where numero in ('R4-901','R4-902');
update compras set status = 'rascunho' where numero = 'R4-903';
select set_config('app.rpc', '', true);
select pg_temp.como('d');
select pg_temp.confere(compra_transicao('a4777777-0000-0000-0000-000000000001', 'aprovar') = 'aprovada' and compra_transicao('a4777777-0000-0000-0000-000000000002', 'aprovar') = 'aprovada', 'duas notas que somam o apurado no período são aprovadas');
select pg_temp.root(); select set_config('app.rpc', '1', true);
insert into alim_nf (compra_id, obra_id, ini, fim) select id, obra_id, '2026-12-07', '2026-12-11' from compras where numero = 'R4-903';
update compras set status = 'aguardando_diretor' where numero = 'R4-903';
select set_config('app.rpc', '', true);
select pg_temp.como('d');
select pg_temp.deve_falhar($$select compra_transicao('a4777777-0000-0000-0000-000000000003', 'aprovar')$$, 'terceira nota do mesmo fornecedor e período, acima do apurado no ponto');
select pg_temp.root(); select set_config('app.rpc', '1', true); update compras set status = 'rascunho' where numero = 'R4-903'; select set_config('app.rpc', '', true);
select pg_temp.como('1');
select pg_temp.confere(alim_ratear_nota('a4777777-0000-0000-0000-000000000003') >= 1, 'DP rateia a nota de alimentação por serviço');

-- 20. banco de horas: crédito pela regra do dia da semana aparece na coluna de crédito
select pg_temp.root();
select pg_temp.confere(position('filter (where d.banco_h > 0)' in pg_get_functiondef('banco_horas(uuid)'::regprocedure)) > 0, 'banco de horas soma o crédito por dia da semana na coluna de crédito');

-- 21. desligamento
select pg_temp.como('1');
select pg_temp.deve_falhar($$select colaborador_transicao((select id from ids where chapa = 'EX-01'), 'desligar', '{"demissao":"2026-12-10"}')$$, 'desligar sem o recibo do eSocial');
select pg_temp.deve_falhar($$select colaborador_transicao((select id from ids where chapa = 'EX-01'), 'desligar', '{"demissao":"2020-01-01","recibo":"R-1"}')$$, 'demissão anterior à admissão');
select pg_temp.deve_falhar($$select colaborador_transicao((select id from ids where chapa = 'EX-01'), 'desligar', '{"demissao":"2026-12-01","recibo":"R-1"}')$$, 'demissão com dia trabalhado lançado depois');
select pg_temp.confere(colaborador_transicao((select id from ids where chapa = 'EX-01'), 'desligar', format('{"demissao":"%s","recibo":"R-1"}', current_date + 40)::jsonb) = 'desligado', 'desligamento com recibo e data válida');
select pg_temp.root();
rollback;
select 'ACEITE REVISAO 4 PESSOAL: TODOS OS TESTES PASSARAM' as resultado;
