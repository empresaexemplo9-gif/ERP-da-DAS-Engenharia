-- ERP DAS Engenharia · M11 Contábil
-- Os lançamentos contábeis não são digitados: são gerados, em partida dobrada, dos mesmos eventos das outras telas
-- (compra aprovada, pagamento, NF de medição, recebimento, folha, caixa da obra). O plano de contas e o de-para
-- vêm como EXEMPLO e precisam ser validados pelo contador (seção 14 da especificação).

create table ctb_contas (
  codigo text primary key,
  nome text not null,
  tipo text not null check (tipo in ('ativo','passivo','receita','deducao','custo','despesa')),
  ativo boolean not null default true
);

-- de-para: cada centro de custo aponta para uma conta de custo
create table ctb_de_para (
  cc text primary key references centros_custo(codigo),
  conta text not null references ctb_contas(codigo) on update cascade
);

-- contas usadas pelos lançamentos automáticos (fornecedores, bancos, clientes, receita...)
create table ctb_param (
  chave text primary key,
  descricao text not null,
  conta text not null references ctb_contas(codigo) on update cascade
);

create table ctb_config (
  id boolean primary key default true check (id),
  validado boolean not null default false,       -- false = plano e de-para ainda são o exemplo, não conferidos pelo contador
  validado_por text, validado_em timestamptz
);
insert into ctb_config default values;

alter table fin_contas add column conta_contabil text references ctb_contas(codigo) on update cascade;

do $$ declare t text; begin
  foreach t in array array['ctb_contas','ctb_de_para','ctb_param','ctb_config'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    execute format('create policy sel on %I for select to authenticated using (eh(''financeiro'',''diretor''))', t);
    execute format('create policy esc on %I for all to authenticated using (eh(''financeiro'',''diretor'')) with check (eh(''financeiro'',''diretor''))', t);
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;

create function fn_ctb_config() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.validado is distinct from old.validado then new.validado_por := meu_nome(); new.validado_em := now(); end if;
  return new;
end $$;
create trigger trg_config before update on ctb_config for each row execute function fn_ctb_config();

-- ---------------------------------------------------------------- plano de contas de EXEMPLO
insert into ctb_contas (codigo, nome, tipo) values
 ('1.1.01', 'Caixa da obra', 'ativo'), ('1.1.02', 'Bancos conta movimento', 'ativo'), ('1.1.03', 'Clientes', 'ativo'),
 ('1.1.04', 'Impostos a recuperar ou compensar', 'ativo'), ('1.1.09', 'Conta transitória (a classificar)', 'ativo'),
 ('2.1.01', 'Fornecedores', 'passivo'), ('2.1.02', 'Salários e encargos a pagar', 'passivo'), ('2.1.03', 'Impostos a recolher', 'passivo'),
 ('3.1.01', 'Receita de serviços', 'receita'), ('3.2.01', 'Impostos sobre o faturamento', 'deducao'), ('3.2.02', 'Glosas e abatimentos', 'deducao'),
 ('4.1.01', 'Custo com pessoal', 'custo'), ('4.1.02', 'Custo com serviços de terceiros', 'custo'), ('4.1.03', 'Custo com canteiro e infraestrutura', 'custo'),
 ('4.1.04', 'Custo com locação de equipamentos', 'custo'), ('4.1.05', 'Custo com materiais', 'custo'), ('4.1.06', 'Custo com combustíveis e lubrificantes', 'custo'),
 ('5.1.01', 'Juros e multas passivos', 'despesa'), ('5.1.02', 'Despesas bancárias', 'despesa'),
 ('6.1.01', 'Descontos obtidos', 'receita'), ('6.1.02', 'Rendimentos financeiros', 'receita');

insert into ctb_de_para (cc, conta)
select codigo, case gcc when 'Pessoal' then '4.1.01' when 'Infraestrutura' then '4.1.03' when 'Equipamentos' then '4.1.04'
                        when 'Materiais' then '4.1.05' when 'Combustíveis' then '4.1.06' else '4.1.02' end from centros_custo;

insert into ctb_param (chave, descricao, conta) values
 ('fornecedores', 'Fornecedores (compras aprovadas e medições de terceiros)', '2.1.01'),
 ('bancos', 'Banco, quando a conta bancária não tem conta contábil própria', '1.1.02'),
 ('clientes', 'Clientes (NF de medição)', '1.1.03'),
 ('receita', 'Receita de serviços', '3.1.01'),
 ('impostos_recuperar', 'Retenções na NF de serviço', '1.1.04'),
 ('deducoes_impostos', 'Impostos sobre o faturamento (dedução da receita)', '3.2.01'),
 ('impostos_recolher', 'Impostos a recolher e guias pagas', '2.1.03'),
 ('glosas', 'Glosas e diferenças no recebimento', '3.2.02'),
 ('salarios_pagar', 'Salários e encargos a pagar (folha, férias, 13º, rescisão, DGP)', '2.1.02'),
 ('caixa_obra', 'Caixa da obra (fundo fixo)', '1.1.01'),
 ('juros_multas', 'Juros e multas pagos', '5.1.01'),
 ('descontos_obtidos', 'Descontos obtidos no pagamento', '6.1.01'),
 ('despesas_bancarias', 'Tarifas bancárias', '5.1.02'),
 ('rendimentos', 'Rendimentos financeiros', '6.1.02'),
 ('transitoria', 'Transferências, aportes, ajustes e o que não tem classificação', '1.1.09');

create function ctb_p(k text) returns text language sql stable security definer set search_path = public as $$
  select conta from ctb_param where chave = k
$$;

-- ---------------------------------------------------------------- lançamentos por evento (uma linha = um débito e um crédito)
create function ctb_lancamentos(p_ini date, p_fim date, p_obra uuid default null) returns table (
  data date, obra_id uuid, evento text, historico text, debito text, credito text, valor numeric, origem text, origem_id text)
language sql stable security definer set search_path = public as $$
  with pg as (   -- baixas do financeiro, com a conta do banco
    select e.*, coalesce(fc.conta_contabil, ctb_p('bancos')) banco from fin_estado e left join fin_contas fc on fc.id = e.conta_id where e.pago_em is not null),
  passivo as (   -- conta que a baixa de um título a pagar quita, e o histórico
    select pg.*, case pg.origem when 'compra' then ctb_p('fornecedores') when 'avulso' then
             case (select categoria from fin_avulsos a where a.id::text = pg.origem_id) when 'reposicao_caixa' then ctb_p('caixa_obra') when 'guia' then ctb_p('impostos_recolher') else ctb_p('transitoria') end
           else ctb_p('salarios_pagar') end conta_baixa,
           case pg.origem when 'compra' then (select c.tipo_doc || ' ' || c.numero || ' · parcela ' || p.numero || ' · ' || f.razao from compra_parcelas p join compras c on c.id = p.compra_id join fornecedores f on f.id = c.fornecedor_id where p.id::text = pg.origem_id)
             when 'avulso' then (select descricao from fin_avulsos a where a.id::text = pg.origem_id)
             when 'folha' then 'Folha ' || to_char(split_part(pg.origem_id, ':', 2)::date, 'MM/YYYY')
             when 'evento' then (select case e.tipo when 'ferias' then 'Férias' when 'rescisao' then 'Rescisão' else '13º salário' end || ' · ' || co.chapa from folha_eventos e join colaboradores co on co.id = e.colaborador_id where e.id::text = pg.origem_id)
             else 'DGP' end hist
    from pg where pg.origem <> 'medicao' and not (pg.origem = 'avulso' and (select tipo from fin_avulsos a where a.id::text = pg.origem_id) = 'receber')),
  partidas as (
    -- 1. compra aprovada: custo do CC a fornecedores, na data do documento (competência)
    select c.data_emissao data, c.obra_id, 'Compra aprovada' evento, c.tipo_doc || ' ' || c.numero || ' · ' || f.razao || ' · ' || i.descricao historico,
           coalesce(dp.conta, ctb_p('transitoria')) debito, ctb_p('fornecedores') credito, i.valor_total valor, 'compra' origem, c.id::text origem_id
    from compra_itens i join compras c on c.id = i.compra_id join fornecedores f on f.id = c.fornecedor_id left join ctb_de_para dp on dp.cc = i.cc
    where c.status in ('aprovada','programada','paga')
    union all
    -- 2. folha, DGP, encargos de férias/13º/rescisão, caixa da obra, terceiros e ajustes (o aluguel interno de equipamento próprio é só gerencial)
    select l.data, l.obra_id, case l.origem when 'folha' then 'Folha e encargos' when 'caixa' then 'Caixa da obra' when 'terceiro' then 'Medição de terceiro' when 'equipamento' then 'Locação de equipamento' else 'Ajuste' end,
           l.descricao, coalesce(dp.conta, ctb_p('transitoria')),
           case l.origem when 'folha' then ctb_p('salarios_pagar') when 'caixa' then ctb_p('caixa_obra') when 'ajuste' then ctb_p('transitoria') else ctb_p('fornecedores') end,
           l.valor, 'custo', l.id::text
    from lancamentos_custo l left join ctb_de_para dp on dp.cc = l.cc
    where not l.cancelado and l.valor <> 0 and not (l.origem = 'equipamento' and l.descricao like '%(aluguel interno)')
    union all
    -- 3. pagamentos: quita o passivo pelo principal; juros e multa vão para despesa; desconto obtido é receita
    select pago_em, obra_id, 'Pagamento', hist, conta_baixa, banco, valor_pago - juros - multa, 'pagamento', origem || ':' || origem_id from passivo where valor_pago - juros - multa <> 0
    union all
    select pago_em, obra_id, 'Juros e multa', hist, ctb_p('juros_multas'), banco, juros + multa, 'pagamento', origem || ':' || origem_id from passivo where juros + multa <> 0
    union all
    select pago_em, obra_id, 'Desconto obtido', hist, conta_baixa, ctb_p('descontos_obtidos'), desconto, 'pagamento', origem || ':' || origem_id from passivo where desconto <> 0
    union all
    -- 4. NF de serviço da medição: clientes a receita; retenções; glosas; impostos sobre o faturamento
    select m.nf_data, m.obra_id, 'NF de serviço emitida', 'NF ' || m.nf_numero || ' · medição ' || to_char(m.competencia, 'MM/YYYY'), ctb_p('clientes'), ctb_p('receita'), vf.valor, 'medicao', m.id::text
    from medicoes m join v_faturamento vf on vf.medicao_id = m.id where m.status = 'aprovada' and m.nf_data is not null and vf.valor <> 0
    union all
    select m.nf_data, m.obra_id, 'Retenções na NF', 'NF ' || m.nf_numero || ' · ISS, INSS, IR e PIS/COFINS/CSLL retidos', ctb_p('impostos_recuperar'), ctb_p('clientes'), n.iss_ret + n.inss_ret + n.ir_ret + n.pcc_ret, 'medicao', m.id::text
    from medicoes m join medicao_nf n on n.medicao_id = m.id where m.status = 'aprovada' and m.nf_data is not null and n.iss_ret + n.inss_ret + n.ir_ret + n.pcc_ret <> 0
    union all
    select m.nf_data, m.obra_id, 'Glosa', 'NF ' || m.nf_numero || ' · glosa', ctb_p('glosas'), ctb_p('clientes'), n.glosa, 'medicao', m.id::text
    from medicoes m join medicao_nf n on n.medicao_id = m.id where m.status = 'aprovada' and m.nf_data is not null and n.glosa <> 0
    union all
    select m.nf_data, m.obra_id, 'Impostos sobre o faturamento', 'NF ' || m.nf_numero || ' · ' || pl.imposto_pct || '% sobre o faturamento', ctb_p('deducoes_impostos'), ctb_p('impostos_recolher'), round(vf.valor * pl.imposto_pct / 100, 2), 'medicao', m.id::text
    from medicoes m join v_faturamento vf on vf.medicao_id = m.id
    join planejamentos pl on pl.obra_id = m.obra_id and pl.ano = extract(year from m.competencia) and pl.status = 'aprovado'
    where m.status = 'aprovada' and m.nf_data is not null and round(vf.valor * pl.imposto_pct / 100, 2) <> 0
    union all
    -- 5. recebimentos
    select pg.pago_em, pg.obra_id, 'Recebimento', 'NF ' || m.nf_numero, pg.banco, ctb_p('clientes'), pg.valor_pago, 'recebimento', pg.origem_id from pg join medicoes m on m.id::text = pg.origem_id where pg.origem = 'medicao'
    union all
    select pg.pago_em, pg.obra_id, 'Diferença no recebimento', 'NF ' || m.nf_numero, ctb_p('glosas'), ctb_p('clientes'), pg.desconto, 'recebimento', pg.origem_id from pg join medicoes m on m.id::text = pg.origem_id where pg.origem = 'medicao' and pg.desconto <> 0
    union all
    select pg.pago_em, pg.obra_id, 'Recebimento avulso', a.descricao, pg.banco, ctb_p('transitoria'), pg.valor_pago, 'recebimento', pg.origem_id from pg join fin_avulsos a on a.id::text = pg.origem_id where pg.origem = 'avulso' and a.tipo = 'receber'
    union all
    -- 6. movimentos bancários que não são de obra
    select mv.data, null, case mv.tipo when 'tarifa' then 'Tarifa bancária' when 'rendimento' then 'Rendimento' else 'Movimento bancário' end, mv.descricao,
           case when mv.valor > 0 then coalesce(fc.conta_contabil, ctb_p('bancos')) when mv.tipo = 'tarifa' then ctb_p('despesas_bancarias') else ctb_p('transitoria') end,
           case when mv.valor < 0 then coalesce(fc.conta_contabil, ctb_p('bancos')) when mv.tipo = 'rendimento' then ctb_p('rendimentos') else ctb_p('transitoria') end,
           abs(mv.valor), 'movimento', mv.id::text
    from fin_movimentos mv join fin_contas fc on fc.id = mv.conta_id
  )
  select * from partidas p
  where meu_perfil() in ('financeiro','diretor') and p.data between p_ini and p_fim and (p_obra is null or p.obra_id = p_obra)
$$;

-- balancete: saldo anterior, débitos, créditos e saldo final por conta (saldo positivo = devedor)
create function ctb_balancete(p_ini date, p_fim date, p_obra uuid default null) returns table (
  conta text, nome text, tipo text, saldo_anterior numeric, debitos numeric, creditos numeric, saldo_final numeric)
language sql stable security definer set search_path = public as $$
  with l as (select * from ctb_lancamentos('1900-01-01', p_fim, p_obra)),
  pernas as (select data, debito conta, valor d, 0::numeric c from l union all select data, credito, 0, valor from l)
  select c.codigo, c.nome, c.tipo,
         coalesce(sum(p.d - p.c) filter (where p.data < p_ini), 0), coalesce(sum(p.d) filter (where p.data >= p_ini), 0),
         coalesce(sum(p.c) filter (where p.data >= p_ini), 0), coalesce(sum(p.d - p.c), 0)
  from ctb_contas c left join pernas p on p.conta = c.codigo
  where meu_perfil() in ('financeiro','diretor')
  group by c.codigo, c.nome, c.tipo having count(p.conta) > 0 order by c.codigo
$$;

-- conciliação: por que o custo do relatório gerencial (RD) difere do custo contábil do mês
create function ctb_conciliacao(p_obra uuid, p_comp date) returns jsonb
language sql stable security definer set search_path = public as $$
  with per as (select date_trunc('month', p_comp)::date ini, (date_trunc('month', p_comp) + interval '1 month - 1 day')::date fim),
  ger as (select coalesce(sum(valor), 0) v, coalesce(sum(valor) filter (where pendente), 0) pend,
                 coalesce(sum(valor) filter (where origem = 'equipamento' and descricao like '%(aluguel interno)'), 0) interno
          from v_custos, per where obra_id = p_obra and competencia = per.ini),
  fat as (select coalesce(sum(valor), 0) v from v_faturamento, per where obra_id = p_obra and competencia = per.ini),
  pl as (select coalesce(max(adm_central_pct), 0) a, coalesce(max(imposto_pct), 0) i from planejamentos where obra_id = p_obra and ano = extract(year from p_comp) and status = 'aprovado'),
  ctb as (select coalesce(sum(l.valor) filter (where c.tipo = 'custo'), 0) custo, coalesce(sum(l.valor) filter (where l.debito = ctb_p('deducoes_impostos')), 0) imp
          from per, ctb_lancamentos(per.ini, per.fim, p_obra) l join ctb_contas c on c.codigo = l.debito)
  select case when meu_perfil() in ('financeiro','diretor') then jsonb_build_object(
    'gerencial', ger.v + round(fat.v * (pl.a + pl.i) / 100, 2),
    'adm_central', round(fat.v * pl.a / 100, 2),
    'aluguel_interno', ger.interno,
    'pendentes', ger.pend,
    'impostos_gerencial', round(fat.v * pl.i / 100, 2),
    'impostos_contabil', ctb.imp,
    'contabil_custo', ctb.custo,
    'contabil', ctb.custo + ctb.imp) end
  from ger, fat, pl, ctb
$$;

revoke execute on all functions in schema public from public, anon;
grant execute on function ctb_lancamentos(date, date, uuid), ctb_balancete(date, date, uuid), ctb_conciliacao(uuid, date) to authenticated;
revoke execute on function fn_ctb_config(), ctb_p(text) from authenticated;
