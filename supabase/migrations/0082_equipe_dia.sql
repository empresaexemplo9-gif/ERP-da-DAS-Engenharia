-- Produtividade da equipe no dia (início e fim do trabalho produtivo, da folha de ponto) e motivo de não produzir.
create table equipe_dia (
  obra_id uuid not null references obras(id) on delete cascade,
  equipe_id uuid not null references equipes(id) on delete cascade,
  data date not null,
  prod_ini time, prod_fim time,
  motivo_sem_producao text,
  por text default meu_nome(), em timestamptz default now(),
  primary key (equipe_id, data)
);
grant select, insert, update, delete on equipe_dia to authenticated;
alter table equipe_dia enable row level security;
create policy sel on equipe_dia for select to authenticated using (acesso_pessoal(obra_id) or (eh('engenheiro','controller') and acesso_obra(obra_id)));
create policy esc on equipe_dia for all to authenticated
  using ((acesso_pessoal(obra_id) or (eh('engenheiro','controller') and acesso_obra(obra_id))) and eh('adm','dp','diretor','engenheiro','controller') and not mes_fechado(obra_id, data))
  with check ((acesso_pessoal(obra_id) or (eh('engenheiro','controller') and acesso_obra(obra_id))) and eh('adm','dp','diretor','engenheiro','controller') and not mes_fechado(obra_id, data)
              and exists (select 1 from equipes e where e.id = equipe_id and e.obra_id = equipe_dia.obra_id));
create trigger trg_audit after insert or update or delete on equipe_dia for each row execute function fn_audit();

-- relatório produção × horas extras passa a trazer as horas produtivas e o motivo de não produzir
drop function prod_he(uuid, date, date);
create function prod_he(p_obra uuid, p_ini date, p_fim date) returns table (data date, equipe text, pessoas integer, he_total numeric, he_media numeric, producao numeric, unidades text, horas_produtivas numeric, motivo_sem_producao text)
language sql stable security definer set search_path = public as $$
  select pd.data, e.nome, count(*)::int, sum(pd.he50 + pd.he100), round(sum(pd.he50 + pd.he100) / count(*), 2),
         (select coalesce(sum(p.quantidade), 0) from producao p where p.obra_id = p_obra and p.data = pd.data and lower(p.frente) = lower(e.nome)),
         (select string_agg(distinct p.unidade, ', ') from producao p where p.obra_id = p_obra and p.data = pd.data and lower(p.frente) = lower(e.nome)),
         (select round((extract(epoch from (ed.prod_fim - ed.prod_ini)) / 3600 + case when ed.prod_fim < ed.prod_ini then 24 else 0 end)::numeric, 2) from equipe_dia ed where ed.equipe_id = e.id and ed.data = pd.data),
         (select ed.motivo_sem_producao from equipe_dia ed where ed.equipe_id = e.id and ed.data = pd.data)
  from ponto_dias pd join colaboradores c on c.id = pd.colaborador_id join equipes e on e.id = coalesce(pd.equipe_id, c.equipe_id)
  where pd.obra_id = p_obra and pd.data between p_ini and p_fim and pd.tipo in ('T','DT')
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by pd.data, e.id, e.nome
$$;
revoke execute on function prod_he(uuid, date, date) from public, anon;
grant execute on function prod_he(uuid, date, date) to authenticated;
