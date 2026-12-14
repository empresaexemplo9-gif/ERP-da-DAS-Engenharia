-- ERP DAS Engenharia · reajustamento por índice (seções 3.9 e 4.2)
-- fator = índice do mês da medição ÷ índice da data-base do contrato, arredondado a 4 casas;
-- preço reajustado arredondado a 2 casas; total de cada item truncado a 2 casas. Aplica-se o deságio do contrato.
-- Obra sem data-base não reajusta (fator 1), então nada muda até a data-base ser informada.

create table indices (
  grupo text not null,
  mes date not null check (extract(day from mes) = 1),
  valor numeric not null check (valor > 0),
  primary key (grupo, mes)
);
alter table obras add column data_base date;          -- data-base do contrato (mês do índice inicial)
alter table obras add column reajuste_inicio date;    -- reajusta só as medições a partir deste mês (vazio = desde a data-base)

alter table indices enable row level security;
revoke all on indices from anon;
grant select, insert, update, delete on indices to authenticated;
create policy sel on indices for select to authenticated using (not eh('pendente'));
create policy esc on indices for all to authenticated using (eh('diretor','financeiro')) with check (eh('diretor','financeiro'));
create trigger trg_audit after insert or update or delete on indices for each row execute function fn_audit();

-- índice já usado em mês fechado só o diretor altera (mudança de parâmetro não altera meses fechados sem registro)
create function fn_indice_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  r := coalesce(new, old);
  if auth.uid() is null or meu_perfil() = 'diretor' then return r; end if;
  if exists (select 1 from fechamentos f join obras o on o.id = f.obra_id where f.status = 'fechado' and o.data_base is not null
             and (f.competencia = r.mes or (date_trunc('month', o.data_base)::date = r.mes and f.competencia >= r.mes))) then
    raise exception 'Este índice já foi usado em mês fechado. Só o diretor pode alterá-lo.'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on indices for each row execute function fn_indice_guard();

create function reajuste_fator(p_obra uuid, p_grupo text, p_comp date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((
    select round(im.valor / ib.valor, 4)
    from obras o
    join indices ib on ib.grupo = p_grupo and ib.mes = date_trunc('month', o.data_base)::date
    join indices im on im.grupo = p_grupo and im.mes = date_trunc('month', p_comp)::date
    where o.id = p_obra and o.data_base is not null and p_grupo is not null
      and date_trunc('month', p_comp) >= date_trunc('month', coalesce(o.reajuste_inicio, o.data_base))), 1)
$$;

-- o que a tela precisa para mostrar o reajuste de um mês: se aplica, os fatores por grupo e os índices que faltam
create function reajuste_info(p_obra uuid, p_comp date) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from obras where id = p_obra and acesso_obra(id)),
  g as (select distinct grupo_reajuste g from contrato_itens where obra_id = p_obra and grupo_reajuste is not null),
  ap as (select o.data_base is not null and date_trunc('month', p_comp) >= date_trunc('month', coalesce(o.reajuste_inicio, o.data_base)) ok from o)
  select jsonb_build_object(
    'aplica', (select ok from ap),
    'data_base', (select data_base from o), 'reajuste_inicio', (select reajuste_inicio from o),
    'fatores', coalesce((select jsonb_object_agg(g.g, reajuste_fator(p_obra, g.g, p_comp)) from g), '{}'),
    'faltando', coalesce((select jsonb_agg(g.g order by g.g) from g, o where (select ok from ap)
       and (not exists (select 1 from indices i where i.grupo = g.g and i.mes = date_trunc('month', o.data_base)::date)
         or not exists (select 1 from indices i where i.grupo = g.g and i.mes = date_trunc('month', p_comp)::date))), '[]'))
$$;

-- o faturamento da medição passa a incluir o reajustamento (a coluna "valor" continua sendo o total usado no RD, no financeiro, no contábil e nos impostos)
create or replace view v_faturamento with (security_invoker = true) as
select m.id as medicao_id, m.obra_id, m.competencia, m.status, m.nf_numero,
       coalesce(round(sum(trunc(mi.quantidade * round(i.preco_unit * reajuste_fator(m.obra_id, i.grupo_reajuste, m.competencia), 2), 2)) * (1 - o.desagio_pct / 100), 2), 0) as valor,
       coalesce(round(sum(trunc(mi.quantidade * round(i.preco_unit, 2), 2)) * (1 - o.desagio_pct / 100), 2), 0) as valor_pi
from medicoes m
join obras o on o.id = m.obra_id
left join medicao_itens mi on mi.medicao_id = m.id
left join contrato_itens i on i.id = mi.item_id
group by m.id, o.desagio_pct;

revoke execute on function reajuste_fator(uuid, text, date), reajuste_info(uuid, date), fn_indice_guard() from public, anon;
grant execute on function reajuste_fator(uuid, text, date), reajuste_info(uuid, date) to authenticated;
