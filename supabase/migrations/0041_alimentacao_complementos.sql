-- EAR · Alimentação, complementos: modalidade e sigla do fornecedor, exceção de um dia, pedido diário por fornecedor e equipe,
-- rateio do período por serviço e trava da aprovação da nota acima do apurado no ponto

alter table alim_contratos add column modalidade text not null default 'marmitex' check (modalidade in ('marmitex','mesa')), add column sigla text;
alter table alim_nf add column justificativa text;
alter table ponto_config add column alim_tolerancia_pct numeric not null default 5 check (alim_tolerancia_pct >= 0);

-- exceção: num dia específico, outra empresa fornece a refeição (para todas as equipes ou só uma)
create table alim_excecoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  refeicao text not null check (refeicao in ('cafe','almoco','lanche','jantar')),
  equipe_id uuid references equipes(id),
  fornecedor_id uuid not null references fornecedores(id),
  preco numeric not null check (preco >= 0),
  motivo text not null check (length(trim(motivo)) > 0),
  criado_por text default meu_nome()
);
create index on alim_excecoes (obra_id, data);
alter table alim_excecoes enable row level security;
revoke all on alim_excecoes from anon; grant select, insert, update, delete on alim_excecoes to authenticated;
create trigger trg_audit after insert or update or delete on alim_excecoes for each row execute function fn_audit();
create policy sel on alim_excecoes for select to authenticated using (eh('diretor','dp','adm','engenheiro','controller') and (acesso_obra(obra_id) or acesso_pessoal(obra_id)));
create policy esc on alim_excecoes for all to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id)) with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id));

-- quem fornece a refeição a uma equipe num dia: exceção do dia > regra da equipe > regra geral
create function alim_regra(p_obra uuid, p_data date, p_refeicao text, p_equipe uuid, out fornecedor_id uuid, out preco numeric, out modalidade text, out sigla text)
language sql stable security definer set search_path = public as $$
  select x.fornecedor_id, x.preco, x.modalidade, x.sigla from (
    select e.fornecedor_id, e.preco, null::text modalidade, null::text sigla, 0 ord, (e.equipe_id is null) geral, e.data ini
    from alim_excecoes e where e.obra_id = p_obra and e.data = p_data and e.refeicao = p_refeicao and (e.equipe_id is null or e.equipe_id = p_equipe)
    union all
    select a.fornecedor_id, a.preco, a.modalidade, a.sigla, 1, (a.equipe_id is null), a.inicio
    from alim_contratos a where a.obra_id = p_obra and a.refeicao = p_refeicao and p_data >= a.inicio and (a.fim is null or p_data <= a.fim) and (a.equipe_id is null or a.equipe_id = p_equipe)
  ) x order by x.ord, x.geral, x.ini desc limit 1
$$;

create or replace function alim_mapa(p_obra uuid, p_ini date, p_fim date) returns table (
  fornecedor_id uuid, fornecedor text, data date, equipe text, refeicao text, qtd int, preco numeric, valor numeric)
language sql stable security definer set search_path = public as $$
  with marcas as (
    select pd.data, c.equipe_id, r.refeicao
    from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
    cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, ok)
    where pd.obra_id = p_obra and pd.data between p_ini and p_fim and r.ok),
  grupos as (select m.data, m.equipe_id, m.refeicao, count(*)::int qtd from marcas m group by 1, 2, 3)
  select k.fornecedor_id, f.razao, g.data, e.nome, g.refeicao, sum(g.qtd)::int, k.preco, round(sum(g.qtd) * coalesce(k.preco, 0), 2)
  from grupos g
  left join equipes e on e.id = g.equipe_id
  left join lateral alim_regra(p_obra, g.data, g.refeicao, g.equipe_id) k on true
  left join fornecedores f on f.id = k.fornecedor_id
  where meu_perfil() in ('diretor','dp','adm','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra))
  group by k.fornecedor_id, f.razao, g.data, e.nome, g.refeicao, k.preco
$$;

-- pedido do dia: quantas refeições pedir a cada fornecedor, por equipe (colaboradores ativos na data; quem está de férias, afastado ou de folga lançada fica fora)
create function alim_pedido(p_obra uuid, p_data date) returns table (
  fornecedor_id uuid, fornecedor text, sigla text, modalidade text, equipe text, refeicao text, qtd int, preco numeric)
language sql stable security definer set search_path = public as $$
  with gente as (
    select c.equipe_id, count(*)::int n from colaboradores c
    where c.obra_id = p_obra and c.situacao = 'ativo' and c.admissao <= p_data and (c.demissao is null or c.demissao >= p_data)
      and not exists (select 1 from ponto_dias pd where pd.colaborador_id = c.id and pd.data = p_data and pd.tipo not in ('T','DT'))
    group by c.equipe_id)
  select k.fornecedor_id, f.razao, k.sigla, coalesce(k.modalidade, 'marmitex'), e.nome, r.refeicao, g.n, k.preco
  from gente g cross join (values ('cafe'), ('almoco'), ('lanche'), ('jantar')) r(refeicao)
  left join equipes e on e.id = g.equipe_id
  cross join lateral alim_regra(p_obra, p_data, r.refeicao, g.equipe_id) k
  join fornecedores f on f.id = k.fornecedor_id
  where meu_perfil() in ('diretor','dp','adm','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra))
$$;

-- rateio das refeições do período por serviço (o serviço em que cada colaborador trabalhou no dia)
create function alim_rateio(p_obra uuid, p_ini date, p_fim date, p_fornecedor uuid default null) returns table (servico text, qtd int, valor numeric, pct numeric)
language sql stable security definer set search_path = public as $$
  with m as (
    select pd.servico, k.preco
    from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
    cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, ok)
    cross join lateral alim_regra(p_obra, pd.data, r.refeicao, c.equipe_id) k
    where pd.obra_id = p_obra and pd.data between p_ini and p_fim and r.ok and (p_fornecedor is null or k.fornecedor_id = p_fornecedor)
      and meu_perfil() in ('diretor','dp','adm','engenheiro','controller') and (acesso_obra(p_obra) or acesso_pessoal(p_obra)))
  select m.servico, count(*)::int, round(sum(coalesce(m.preco, 0)), 2), round(100 * sum(coalesce(m.preco, 0)) / nullif(sum(sum(coalesce(m.preco, 0))) over (), 0), 2)
  from m group by m.servico order by 3 desc
$$;

-- nota de alimentação vinculada a um período não é aprovada acima do apurado no ponto (mais a tolerância da obra) sem justificativa
create function fn_alim_trava() returns trigger language plpgsql security definer set search_path = public as $$
declare n alim_nf; v_nf numeric; v_ap numeric; tol numeric;
begin
  if new.status = old.status or old.status not in ('aguardando_engenheiro','aguardando_diretor') or new.status not in ('aguardando_diretor','aprovada') then return new; end if;
  select * into n from alim_nf where compra_id = new.id;
  if not found or coalesce(trim(n.justificativa), '') <> '' then return new; end if;
  select coalesce(sum(i.valor_total), 0) into v_nf from compra_itens i where i.compra_id = new.id and i.cc in (select codigo from centros_custo where nome ilike 'Alimenta%');
  select coalesce(sum(round(x.qtd * coalesce(x.preco, 0), 2)), 0) into v_ap from (
    select count(*) qtd, k.preco from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id
    cross join lateral (values ('cafe', pd.cafe), ('almoco', pd.almoco), ('lanche', pd.lanche), ('jantar', pd.jantar)) r(refeicao, ok)
    cross join lateral alim_regra(new.obra_id, pd.data, r.refeicao, c.equipe_id) k
    where pd.obra_id = new.obra_id and pd.data between n.ini and n.fim and r.ok and k.fornecedor_id = new.fornecedor_id group by k.preco) x;
  select alim_tolerancia_pct into tol from ponto_config where obra_id = new.obra_id;
  if v_nf > round(v_ap * (1 + coalesce(tol, 0) / 100), 2) then
    raise exception 'Nota de alimentação acima do apurado no ponto: nota % × refeições marcadas % (tolerância de % por cento). Corrija a nota ou registre a justificativa na tela Alimentação.',
      translate(to_char(v_nf, 'FM999,999,990.00'), ',.', '.,'), translate(to_char(v_ap, 'FM999,999,990.00'), ',.', '.,'), coalesce(tol, 0);
  end if;
  return new;
end $$;
create trigger trg_alim_trava before update of status on compras for each row execute function fn_alim_trava();

revoke execute on function alim_regra(uuid, date, text, uuid), alim_pedido(uuid, date), alim_rateio(uuid, date, date, uuid), fn_alim_trava() from public, anon;
revoke execute on function alim_regra(uuid, date, text, uuid) from authenticated;
grant execute on function alim_pedido(uuid, date), alim_rateio(uuid, date, date, uuid) to authenticated;
