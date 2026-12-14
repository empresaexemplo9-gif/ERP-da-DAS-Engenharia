-- ERP DAS Engenharia · Pessoal: adicional noturno, conferência de alimentação por fornecedor e guias da folha

-- ---------------------------------------------------------------- adicional noturno
alter table ponto_config
  add column noturno_ini time not null default '22:00',
  add column noturno_fim time not null default '05:00',
  add column noturno_pct numeric not null default 20 check (noturno_pct >= 0),
  add column noturno_hora_reduzida boolean not null default true;   -- hora noturna de 52min30s (CLT art. 73)
alter table ponto_dias add column h_noturnas numeric not null default 0;
alter table folha_itens
  add column noturno_h numeric not null default 0,
  add column v_noturno numeric not null default 0,
  add column inss_patronal numeric not null default 0;   -- INSS empresa + RAT + terceiros (vai na guia da previdência)

-- as funções longas são alteradas no lugar, com conferência de que cada trecho foi encontrado (função temporária, some ao fim da sessão)
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- horas dentro da janela noturna, pelo relógio (limitadas às horas trabalhadas do dia)
select pg_temp._troca('fn_ponto_calc()', 'new.banco_h := 0;', 'new.banco_h := 0; new.h_noturnas := 0;');
select pg_temp._troca('fn_ponto_calc()', '    if not tem_he then he := 0; end if;',
$t$    new.h_noturnas := (select least(new.horas_trab, round((coalesce(sum(greatest(least(t.b, n.b) - greatest(t.a, n.a), 0)), 0) / 60)::numeric, 2))
      from (select extract(epoch from new.entrada) / 60 a, extract(epoch from new.saida) / 60 + case when new.saida < new.entrada then 1440 else 0 end b) t,
           (select extract(epoch from cfg.noturno_ini) / 60 + k * 1440 a,
                   extract(epoch from cfg.noturno_ini) / 60 + k * 1440 + mod((extract(epoch from cfg.noturno_fim - cfg.noturno_ini) / 60)::int + 1440, 1440) b
            from generate_series(-1, 1) k) n);
    if not tem_he then he := 0; end if;$t$);

select pg_temp._troca('folha_calcular(uuid, date)', 'count(*) filter (where pd.tipo in (''FE'',''P'')) afastado',
  'count(*) filter (where pd.tipo in (''FE'',''P'')) afastado, coalesce(sum(pd.h_noturnas), 0) noturno');
select pg_temp._troca('folha_calcular(uuid, date)', '    i.v_dsr := case when uteis > 0 then round((i.v_he50 + i.v_he100) / uteis * descansos, 2) else 0 end;',
$t$    i.noturno_h := r.noturno;
    i.v_noturno := (select round(r.noturno * case when k.noturno_hora_reduzida then 60 / 52.5 else 1 end * hora * k.noturno_pct / 100, 2) from ponto_config k where k.obra_id = p_obra);
    i.v_dsr := case when uteis > 0 then round((i.v_he50 + i.v_he100 + i.v_noturno) / uteis * descansos, 2) else 0 end;$t$);
select pg_temp._troca('folha_calcular(uuid, date)', 'base := i.v_salario + i.v_he50 + i.v_he100 + i.v_dsr + i.v_gratificacao;',
  'base := i.v_salario + i.v_he50 + i.v_he100 + i.v_noturno + i.v_dsr + i.v_gratificacao;');
select pg_temp._troca('folha_calcular(uuid, date)', '    i.custo_total := i.bruto + i.encargos;',
$t$    i.inss_patronal := round(base * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct) / 100, 2);
    i.custo_total := i.bruto + i.encargos;$t$);

-- folhas já calculadas: recompõe a parte patronal a partir dos parâmetros do ano
update folha_itens fi set inss_patronal = round((fi.bruto - fi.v_reembolso) * (p.inss_patronal_pct + p.rat_pct + p.terceiros_pct) / 100, 2)
from folha_parametros p where p.ano = extract(year from fi.competencia) and fi.inss_patronal = 0;

-- ---------------------------------------------------------------- guias da folha → contas a pagar
-- Derivadas da folha fechada e dos recibos aprovados (férias, 13º, rescisão); nada é digitado.
-- Vencimento no dia 20 do mês seguinte, antecipado quando cai em sábado ou domingo.
create function folha_guias(p_obra uuid default null) returns table (
  obra_id uuid, competencia date, tributo text, descricao text, favorecido text, documento text, vencimento date, valor numeric)
language sql stable security definer set search_path = public as $$
  with partes as (
    select fi.obra_id, fi.competencia, sum(fi.inss + fi.inss_patronal) inss, sum(fi.irrf) irrf, sum(fi.fgts) fgts
    from folha_itens fi join ponto_periodos pp on pp.obra_id = fi.obra_id and pp.competencia = fi.competencia and pp.status = 'folha_fechada'
    group by 1, 2
    union all
    select e.obra_id, e.competencia, sum(e.inss), sum(e.irrf), sum(case when e.tipo <> 'rescisao' then e.fgts else 0 end)   -- FGTS da rescisão vai em guia rescisória própria
    from folha_eventos e where e.status in ('aprovado','pago') group by 1, 2),
  tot as (
    select t.obra_id, t.competencia, sum(t.inss) inss, sum(t.irrf) irrf, sum(t.fgts) fgts,
           (t.competencia + interval '1 month' + interval '19 days')::date d20
    from partes t group by 1, 2)
  select t.obra_id, t.competencia, g.tributo, g.descricao || ' · folha de ' || to_char(t.competencia, 'MM/YYYY'), g.favorecido,
         g.documento || ' ' || to_char(t.competencia, 'MM/YYYY'),
         t.d20 - case extract(dow from t.d20) when 6 then 1 when 0 then 2 else 0 end, g.valor
  from tot t cross join lateral (values
    ('INSS', 'INSS (segurados, empresa, RAT e terceiros)', 'Receita Federal', 'DARF previdenciário', t.inss),
    ('FGTS', 'FGTS mensal', 'Caixa Econômica Federal', 'Guia do FGTS Digital', t.fgts),
    ('IRRF', 'IRRF sobre salários (código 0561)', 'Receita Federal', 'DARF 0561', t.irrf)) g(tributo, descricao, favorecido, documento, valor)
  where meu_perfil() in ('dp','diretor','financeiro') and g.valor > 0 and (p_obra is null or t.obra_id = p_obra)
$$;

alter table fin_estado drop constraint fin_estado_origem_check;
alter table fin_estado add constraint fin_estado_origem_check check (origem in ('compra','folha','evento','dgp','avulso','medicao','guia_folha'));
select pg_temp._troca('fin_titulos(uuid)', '    select ''avulso'', a.id::text, a.tipo,',
$t$    select 'guia_folha', g.obra_id || ':' || g.competencia || ':' || g.tributo, 'pagar', g.obra_id, g.descricao, g.favorecido, g.documento, g.vencimento, g.valor, 'aberto', null
    from folha_guias() g
    union all
    select 'avulso', a.id::text, a.tipo,$t$);

select pg_temp._troca('ctb_lancamentos(date, date, uuid)', '             else ''DGP'' end hist',
$t$             when 'guia_folha' then 'Guia de ' || split_part(pg.origem_id, ':', 3) || ' · folha ' || to_char(split_part(pg.origem_id, ':', 2)::date, 'MM/YYYY')
             else 'DGP' end hist$t$);

-- ---------------------------------------------------------------- alimentação: quem fornece cada refeição, para qual equipe e a que preço
create table alim_contratos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid not null references fornecedores(id),
  equipe_id uuid references equipes(id),            -- vazio = todas as equipes
  refeicao text not null check (refeicao in ('cafe','almoco','lanche','jantar')),
  preco numeric not null check (preco >= 0),
  inicio date not null,
  fim date,
  check (fim is null or fim >= inicio)
);
create index on alim_contratos (obra_id, refeicao);

-- NF do fornecedor vinculada ao período de refeições que ela cobra
create table alim_nf (
  compra_id uuid primary key references compras(id) on delete cascade,
  obra_id uuid not null references obras(id) on delete cascade,
  ini date not null, fim date not null,
  obs text,
  conferido_por text default meu_nome(), conferido_em timestamptz not null default now(),
  check (fim >= ini)
);

do $$ declare t text; begin
  foreach t in array array['alim_contratos','alim_nf'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
    execute format('create policy sel on %I for select to authenticated using (eh(''diretor'',''dp'',''adm'',''engenheiro'',''controller'') and (acesso_obra(obra_id) or acesso_pessoal(obra_id)))', t);
    execute format('create policy esc on %I for all to authenticated using (eh(''diretor'',''dp'',''adm'') and acesso_pessoal(obra_id)) with check (eh(''diretor'',''dp'',''adm'') and acesso_pessoal(obra_id))', t);
  end loop;
end $$;

-- refeições marcadas no ponto, por dia, equipe e refeição, já com o fornecedor e o preço vigentes
-- (regra da equipe prevalece sobre a regra geral; refeição sem regra aparece sem fornecedor)
create function alim_mapa(p_obra uuid, p_ini date, p_fim date) returns table (
  fornecedor_id uuid, fornecedor text, data date, equipe text, refeicao text, qtd int, preco numeric, valor numeric)
language sql stable security definer set search_path = public as $$
  with marcas as (
    select pd.data, c.equipe_id, r.refeicao
    from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
    cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, ok)
    where pd.obra_id = p_obra and pd.data between p_ini and p_fim and r.ok)
  select k.fornecedor_id, f.razao, m.data, e.nome, m.refeicao, count(*)::int, k.preco, round(count(*) * coalesce(k.preco, 0), 2)
  from marcas m
  left join equipes e on e.id = m.equipe_id
  left join lateral (select a.fornecedor_id, a.preco from alim_contratos a
                     where a.obra_id = p_obra and a.refeicao = m.refeicao and m.data >= a.inicio and (a.fim is null or m.data <= a.fim)
                       and (a.equipe_id is null or a.equipe_id = m.equipe_id)
                     order by (a.equipe_id is null), a.inicio desc limit 1) k on true
  left join fornecedores f on f.id = k.fornecedor_id
  where meu_perfil() in ('diretor','dp','adm','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra))
  group by k.fornecedor_id, f.razao, m.data, e.nome, m.refeicao, k.preco
$$;

-- notas de alimentação da obra (itens nos centros de custo de alimentação), com o período a que foram vinculadas
create function alim_nfs(p_obra uuid) returns table (
  compra_id uuid, fornecedor_id uuid, fornecedor text, documento text, data_emissao date, status text, valor numeric, ini date, fim date, obs text)
language sql stable security definer set search_path = public as $$
  select c.id, c.fornecedor_id, f.razao, c.tipo_doc || ' ' || c.numero, c.data_emissao, c.status, sum(i.valor_total), n.ini, n.fim, n.obs
  from compras c join fornecedores f on f.id = c.fornecedor_id
  join compra_itens i on i.compra_id = c.id and i.cc in (select codigo from centros_custo where nome ilike 'Alimenta%')
  left join alim_nf n on n.compra_id = c.id
  where c.obra_id = p_obra and c.status not in ('rascunho','cancelada')
    and meu_perfil() in ('diretor','dp','adm','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra))
  group by c.id, f.razao, n.ini, n.fim, n.obs
$$;

revoke execute on function folha_guias(uuid), alim_mapa(uuid, date, date), alim_nfs(uuid) from public, anon;
grant execute on function folha_guias(uuid), alim_mapa(uuid, date, date), alim_nfs(uuid) to authenticated;

-- dias já lançados que tocam a janela noturna: recalcula as horas noturnas
update ponto_dias set tipo = tipo where tipo in ('T','DT') and (saida < entrada or entrada < '05:00' or saida > '22:00');
