-- Teste de aceite: projeção com cópia editável do planejamento (cenário do custo por CC, DEMO-001).
\set ON_ERROR_STOP 1
\set QUIET 1
\o /dev/null
\i tests/aceite_projecao_custo.sql
\o
select pg_temp.como('e');
create temp table c0 as select * from projecao_custo_cc((select id from pj2)); grant select on c0 to authenticated;
select pg_temp.confere((select count(*) > 0 from c0), 'cenário: projeção em rascunho com custo calculado pelo plano');
select pg_temp.confere(projecao_copiar_plano((select id from pj2)) = (select count(*) from plan_servicos ps join planejamentos p on p.id = ps.plan_id where p.status = 'aprovado'), 'cópia traz todos os serviços do planejamento aprovado');
select pg_temp.confere((select count(*) = 0 from (select mes, servico, cc, custo from projecao_custo_cc((select id from pj2)) except select mes, servico, cc, custo from c0) x)
  and (select count(*) = 0 from projecao_plano_mudancas((select id from pj2))), 'logo depois da cópia o custo é o mesmo e não há mudança em relação ao plano');
-- produção por dia dobra: recursos por dia custam a metade; material por unidade não muda
update projecao_servicos set producao_dia = producao_dia * 2 where projecao_id = (select id from pj2) and servico = 'SER.PAV';
select pg_temp.confere((select bool_and(case when n.cc = 'CC0045' then n.custo = o.custo else n.custo = round(o.custo / 2, 2) end) and count(*) = 3 from projecao_custo_cc((select id from pj2)) n join c0 o using (mes, servico, cc) where n.servico = 'SER.PAV' and n.mes = 11),
  'com o dobro de produção por dia, equipamento e mão de obra por dia caem à metade e o material por unidade fica igual');
-- preço do material dobra
update projecao_recursos set preco = preco * 2 where cc = 'CC0045' and projecao_servico_id in (select id from projecao_servicos where projecao_id = (select id from pj2));
select pg_temp.confere((select n.custo = o.custo * 2 from projecao_custo_cc((select id from pj2)) n join c0 o using (mes, servico, cc) where n.cc = 'CC0045' and n.mes = 11), 'preço do material atualizado dobra o custo do material no saldo');
select pg_temp.confere((select count(*) = 2 and count(*) filter (where campo = 'produção por dia') = 1 and count(*) filter (where campo = 'preço' and recurso is not null) = 1 from projecao_plano_mudancas((select id from pj2))), 'registro do que mudou em relação ao plano: produção por dia e preço');
-- percentual de custo separado do de faturamento
select projecao_item_dist_custo((select id from pj2), (select item_id from projecao_itens where projecao_id = (select id from pj2)), '{0,0,0,0,0,0,0,0,0,0,0,75}');
select pg_temp.confere((select coalesce(sum(custo) filter (where mes = 11 and servico = 'SER.PAV'), 0) = 0 and sum(custo) filter (where mes = 12 and servico = 'SER.PAV') > 0 from projecao_custo_cc((select id from pj2))),
  'com o percentual de custo em dezembro, o custo direto sai de novembro (o faturamento continua em novembro)');
select pg_temp.confere((select custo > 0 from projecao_custo_cc((select id from pj2)) where mes = 11 and cc = 'CC0028'), 'adm. central continua no mês do faturamento');
select pg_temp.deve_falhar('select projecao_item_dist_custo((select id from pj2), (select item_id from projecao_itens where projecao_id = (select id from pj2)), ''{0,0,0,0,0,0,0,0,0,0,60,60}'')', 'percentual de custo acima de 100%');
-- serviço retirado e recurso incluído
update projecao_servicos set incluido = false where projecao_id = (select id from pj2) and servico = 'SER.PAV';
select pg_temp.confere((select count(*) = 0 from projecao_custo_cc((select id from pj2)) where servico = 'SER.PAV'), 'serviço retirado da projeção deixa de gerar custo');
update projecao_servicos set incluido = true where projecao_id = (select id from pj2) and servico = 'SER.PAV';
insert into projecao_recursos (projecao_servico_id, cc, tipo, descricao, base, quantidade, coef, preco) select id, 'CC0047', 'terceiro', 'Equipe extra de acabamento', 'unidade', 1, 1, 10 from projecao_servicos where projecao_id = (select id from pj2) and servico = 'SER.PAV';
select pg_temp.confere((select count(*) = 1 from projecao_custo_cc((select id from pj2)) where cc = 'CC0047' and mes = 12) and (select count(*) = 1 from projecao_plano_mudancas((select id from pj2)) where campo = 'recurso incluído'), 'recurso incluído na projeção entra no custo e no registro de mudanças');
select pg_temp.como('c');
select pg_temp.deve_falhar('insert into projecao_recursos (projecao_servico_id, cc, tipo, descricao, base) select id, ''CC0047'', ''terceiro'', ''x'', ''unidade'' from projecao_servicos limit 1', 'controller alterar a cópia do plano');
select pg_temp.confere((select count(*) > 0 from projecao_servicos), 'controller consulta a cópia');
-- salvar congela; a próxima projeção herda a cópia ajustada
select pg_temp.como('e'); select projecao_salvar((select id from pj2));
update projecao_servicos set producao_dia = 1 where projecao_id = (select id from pj2);
select pg_temp.confere((select count(*) = 0 from projecao_servicos where projecao_id = (select id from pj2) and producao_dia = 1), 'cópia de projeção salva não muda mais');
create temp table pj3 as select projecao_nova((select id from o), 2026) id; grant select on pj3 to authenticated;
select projecao_copiar_plano((select id from pj3));
select pg_temp.confere((select count(*) = 1 from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id where s.projecao_id = (select id from pj3) and r.descricao = 'Equipe extra de acabamento'), 'a projeção seguinte parte da cópia já ajustada da anterior');
-- comparação entre duas versões salvas, recurso a recurso
select pg_temp.confere((select count(*) = 0 from projecao_recursos_mudancas((select id from pj3))), 'cópia recém-criada não tem diferença para a versão anterior');
create temp table rx as select r.id, r.preco, r.descricao, r.projecao_servico_id sid from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id where s.projecao_id = (select id from pj3) and r.incluido and r.preco > 0 order by r.descricao limit 1; grant select on rx to authenticated;
update projecao_recursos set preco = preco + 10 where id = (select id from rx);
update projecao_servicos set producao_dia = producao_dia + 5 where id = (select sid from rx);
insert into projecao_recursos (projecao_servico_id, cc, tipo, descricao, base, quantidade, coef, preco) select sid, 'CC0033', 'equipamento', 'Rolo extra de exemplo', 'dia', 1, 1, 500 from rx;
delete from projecao_recursos where id = (select r.id from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id where s.projecao_id = (select id from pj3) and r.id <> (select id from rx) and r.descricao <> 'Rolo extra de exemplo' order by r.descricao limit 1);
create temp table mx as select * from projecao_recursos_mudancas((select id from pj3));
select pg_temp.confere((select count(*) = 1 from mx where campo = 'preço' and recurso = (select descricao from rx) and depois::numeric = antes::numeric + 10) and (select count(*) = 1 from mx where campo = 'produção por dia')
  and (select count(*) = 1 from mx where campo = 'recurso incluído' and recurso = 'Rolo extra de exemplo' and depois::numeric = 500) and (select count(*) = 1 from mx where campo = 'recurso retirado') and (select count(*) = 4 from mx),
  'a comparação lista preço alterado, produção alterada, recurso incluído e recurso retirado, e nada além disso');
select pg_temp.como('3'); select pg_temp.confere((select count(*) = 0 from projecao_recursos_mudancas((select id from pj3))), 'financeiro não vê a comparação');
-- RD com "projetado pela projeção": adm. central e impostos vêm da projeção, sem somar os do plano; mês sem custo na projeção segue pelo plano
reset role;
create temp table pm (mes int, adm numeric, tot numeric); create temp table rd0 (p1 numeric); grant all on pm, rd0 to authenticated;
select pg_temp.como('d');
insert into pm select x.mes, sum(x.custo) filter (where x.cc = 'CC0028'), sum(x.custo) from projecao_custo_cc((select id from projecoes where status = 'salva' order by numero desc limit 1)) x group by 1 order by 1 limit 1;
select pg_temp.confere((select count(*) = 1 from pm), 'cenário tem mês com custo na projeção salva');
insert into rd0 select coalesce(sum(projetado1), 0) from rd_mes((select id from o), make_date(2026, (select mes from pm), 1));
insert into regras (chave, valor) values ('rd_projetado', '"projecao"');
select pg_temp.confere((select coalesce(sum(projetado1), 0) from rd_mes((select id from o), make_date(2026, (select mes from pm), 1))) = (select tot from pm)
  and (select coalesce(sum(projetado1), 0) from rd_mes((select id from o), make_date(2026, (select mes from pm), 1)) where cc = 'CC0028') = (select coalesce(adm, 0) from pm), 'com a regra, o projetado do mês é o custo da projeção, com a adm. central contada uma vez só');
select pg_temp.confere(not rd_usa_projecao((select id from o), '2025-01-01'), 'ano sem projeção salva segue pelo planejamento');
delete from regras where chave = 'rd_projetado';
select pg_temp.confere((select coalesce(sum(projetado1), 0) from rd_mes((select id from o), make_date(2026, (select mes from pm), 1))) = (select p1 from rd0), 'sem a regra, volta o projetado do planejamento');
reset role;
\echo ACEITE PROJEÇÃO EDITÁVEL: TODOS OS TESTES PASSARAM
