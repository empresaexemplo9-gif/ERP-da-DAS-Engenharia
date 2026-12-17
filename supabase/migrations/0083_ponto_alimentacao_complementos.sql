-- Horas acima do limite por equipe e mês ao lado da produção; marmitas lançadas por equipe e conferidas com o ponto;
-- lista nominal diária de alimentação; justificativa do engenheiro para ajuste depois do fechamento.

-- 1. horas extras e horas acima do limite por obra, equipe e mês, com a produção da frente
create function he_acima_mensal(p_obras uuid[], p_ano int) returns table (obra_id uuid, obra text, mes int, equipe text, pessoas int, pessoas_acima int, horas_extras numeric, horas_acima numeric, producao numeric, unidades text)
language sql stable security definer set search_path = public as $$
  with g as (
    select o.id obra_id, o.codigo, extract(month from d.data)::int mes, e.id equipe_id, coalesce(e.nome, 'Sem equipe') equipe, count(distinct d.colaborador_id)::int pessoas,
           (count(distinct d.colaborador_id) filter (where d.he50_acima + d.he100_acima > 0))::int pessoas_acima,
           sum(d.he50 + d.he100) he, sum(d.he50_acima + d.he100_acima) acima
    from ponto_dias d join obras o on o.id = d.obra_id join colaboradores c on c.id = d.colaborador_id left join equipes e on e.id = coalesce(d.equipe_id, c.equipe_id)
    where o.id = any(p_obras) and extract(year from d.data) = p_ano and d.tipo in ('T','DT')
      and (acesso_pessoal(o.id) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(o.id)))
    group by o.id, o.codigo, extract(month from d.data), e.id, e.nome)
  select g.obra_id, g.codigo, g.mes, g.equipe, g.pessoas, g.pessoas_acima, g.he, g.acima,
         (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = g.obra_id and extract(year from p.data) = p_ano and extract(month from p.data) = g.mes and lower(p.frente) = lower(g.equipe)),
         (select string_agg(distinct p.unidade, ', ') from producao p where p.obra_id = g.obra_id and extract(year from p.data) = p_ano and extract(month from p.data) = g.mes and lower(p.frente) = lower(g.equipe))
  from g order by 2, 3, 4
$$;

-- 2. marmitas entregues por equipe e dia
create table alim_marmitas (
  obra_id uuid not null references obras(id) on delete cascade,
  equipe_id uuid not null references equipes(id) on delete cascade,
  data date not null,
  cafe int not null default 0 check (cafe >= 0), almoco int not null default 0 check (almoco >= 0),
  lanche int not null default 0 check (lanche >= 0), jantar int not null default 0 check (jantar >= 0),
  por text default meu_nome(), em timestamptz default now(),
  primary key (equipe_id, data)
);
grant select, insert, update, delete on alim_marmitas to authenticated;
alter table alim_marmitas enable row level security;
create policy sel on alim_marmitas for select to authenticated using (acesso_pessoal(obra_id) or (eh('engenheiro','controller') and acesso_obra(obra_id)));
create policy esc on alim_marmitas for all to authenticated
  using (eh('adm','dp','diretor') and acesso_pessoal(obra_id) and not mes_fechado(obra_id, data))
  with check (eh('adm','dp','diretor') and acesso_pessoal(obra_id) and not mes_fechado(obra_id, data) and exists (select 1 from equipes e where e.id = equipe_id and e.obra_id = alim_marmitas.obra_id));
create trigger trg_audit after insert or update or delete on alim_marmitas for each row execute function fn_audit();

-- marmitas lançadas × refeições marcadas no ponto, por equipe e dia
create function alim_marmitas_conf(p_obra uuid, p_ini date, p_fim date) returns table (data date, equipe_id uuid, equipe text, refeicao text, marmitas int, marcadas int, diferenca int)
language sql stable security definer set search_path = public as $$
  with m as (select am.data, am.equipe_id, r.refeicao, r.qtd from alim_marmitas am
             cross join lateral (values ('cafe', am.cafe), ('almoco', am.almoco), ('lanche', am.lanche), ('jantar', am.jantar)) r(refeicao, qtd)
             where am.obra_id = p_obra and am.data between p_ini and p_fim),
  p as (select pd.data, coalesce(pd.equipe_id, c.equipe_id) equipe_id, r.refeicao, count(*)::int qtd
        from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
        cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, tem)
        where pd.obra_id = p_obra and pd.data between p_ini and p_fim and r.tem group by 1, 2, 3)
  select coalesce(m.data, p.data), coalesce(m.equipe_id, p.equipe_id), e.nome, coalesce(m.refeicao, p.refeicao), coalesce(m.qtd, 0), coalesce(p.qtd, 0), coalesce(m.qtd, 0) - coalesce(p.qtd, 0)
  from m full join p on p.data = m.data and p.equipe_id is not distinct from m.equipe_id and p.refeicao = m.refeicao
  left join equipes e on e.id = coalesce(m.equipe_id, p.equipe_id)
  where (acesso_pessoal(p_obra) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(p_obra))) and (coalesce(m.qtd, 0) > 0 or coalesce(p.qtd, 0) > 0)
  order by 1, 3, 4
$$;

-- 3. lista nominal do dia (chapa, nome e função; sem outros dados pessoais)
create function alim_lista(p_obra uuid, p_data date) returns table (equipe_id uuid, equipe text, encarregado text, tipo text, chapa text, nome text, funcao text)
language sql stable security definer set search_path = public as $$
  select e.id, coalesce(e.nome, 'Sem equipe'), e.encarregado, c.tipo, c.chapa, c.nome, f.nome
  from colaboradores c left join equipes e on e.id = c.equipe_id left join funcoes f on f.id = c.funcao_id
  where c.obra_id = p_obra and c.situacao = 'ativo' and (c.admissao is null or c.admissao <= p_data) and (c.demissao is null or c.demissao >= p_data)
    and (acesso_pessoal(p_obra) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(p_obra)))
  order by 2, c.nome
$$;

-- 4. justificativa do engenheiro para ajuste lançado depois do fechamento
create table fechamento_ajuste_just (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  texto text not null check (length(trim(texto)) > 0),
  por text default meu_nome(), em timestamptz default now()
);
grant select, insert on fechamento_ajuste_just to authenticated;
alter table fechamento_ajuste_just enable row level security;
create policy sel on fechamento_ajuste_just for select to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller'));
create policy ins on fechamento_ajuste_just for insert to authenticated with check (acesso_obra(obra_id) and eh('diretor','engenheiro'));
create trigger trg_audit after insert or update or delete on fechamento_ajuste_just for each row execute function fn_audit();

revoke execute on function he_acima_mensal(uuid[], int), alim_marmitas_conf(uuid, date, date), alim_lista(uuid, date) from public, anon;
grant execute on function he_acima_mensal(uuid[], int), alim_marmitas_conf(uuid, date, date), alim_lista(uuid, date) to authenticated;
