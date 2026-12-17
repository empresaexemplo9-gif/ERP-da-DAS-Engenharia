-- Produção × físico planejado: por serviço e mês, com dias trabalhados e média diária, e justificativa do desvio de produção.
create function producao_fisico(p_obra uuid, p_ano int) returns table (servico text, unidade text, mes int, previsto numeric, realizado numeric, dias int, producao_dia_plano numeric, qtd_plano numeric)
language sql stable security definer set search_path = public as $$
  with pl as (select p.id from planejamentos p where p.obra_id = p_obra and p.ano = p_ano and p.status = 'aprovado' order by p.versao desc limit 1),
  ps as (select s.id, s.servico, s.unidade, s.producao_dia, s.quantidade from plan_servicos s where s.plan_id = (select id from pl) and coalesce(s.producao_dia, 0) > 0),
  pv as (select ps.servico, lower(ps.unidade) un, d.mes, sum(coalesce(nullif(d.qtd_fisica, 0), ps.quantidade * d.pct_fat / 100)) q from ps join plan_dist d on d.plan_servico_id = ps.id group by 1, 2, 3),
  rl as (select pr.servico, lower(pr.unidade) un, extract(month from pr.data)::int mes, sum(pr.quantidade) q, count(distinct pr.data)::int dias
         from producao pr where pr.obra_id = p_obra and extract(year from pr.data) = p_ano group by 1, 2, 3),
  k as (select servico, un, mes from pv union select servico, un, mes from rl)
  select k.servico, coalesce((select ps.unidade from ps where ps.servico = k.servico and lower(ps.unidade) = k.un limit 1), k.un), k.mes,
         coalesce(pv.q, 0), coalesce(rl.q, 0), coalesce(rl.dias, 0),
         (select ps.producao_dia from ps where ps.servico = k.servico and lower(ps.unidade) = k.un limit 1),
         (select ps.quantidade from ps where ps.servico = k.servico and lower(ps.unidade) = k.un limit 1)
  from k left join pv on pv.servico = k.servico and pv.un = k.un and pv.mes = k.mes left join rl on rl.servico = k.servico and rl.un = k.un and rl.mes = k.mes
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller') and (coalesce(pv.q, 0) <> 0 or coalesce(rl.q, 0) <> 0)
  order by 1, 2, 3
$$;
revoke execute on function producao_fisico(uuid, int) from public, anon;
grant execute on function producao_fisico(uuid, int) to authenticated;

create table producao_justificativas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  servico text not null references servicos(codigo),
  texto text not null check (length(trim(texto)) > 0),
  por text default meu_nome(), em timestamptz default now()
);
grant select, insert on producao_justificativas to authenticated;
alter table producao_justificativas enable row level security;
create policy sel on producao_justificativas for select to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller'));
create policy ins on producao_justificativas for insert to authenticated with check (acesso_obra(obra_id) and eh('diretor','engenheiro'));
create trigger trg_audit after insert or update or delete on producao_justificativas for each row execute function fn_audit();
