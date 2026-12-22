-- Funcionalidades necessárias, seção 2: apontamento de equipamentos.
-- Manutenção com descrição, dia sem trabalho à disposição da obra ou do proprietário, quilômetros, folga de pagamento da obra.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 2.1 a 2.3 campos do apontamento
alter table equip_apontamentos
  add column horas_manutencao numeric not null default 0 check (horas_manutencao >= 0),
  add column manut_descricao text,
  add column disposicao text check (disposicao in ('obra','proprietario')),
  add column km numeric check (km is null or km >= 0);
alter table equip_apontamentos add constraint equip_apontamentos_manut_descricao
  check (horas_manutencao = 0 or length(trim(coalesce(manut_descricao, ''))) > 0) not valid;
-- dia sem trabalho precisa dizer por quê (abastecimento, quilometragem e lançamento vindo de ficha continuam livres)
alter table equip_apontamentos add constraint equip_apontamentos_dia_sem_trabalho
  check (horas_trab > 0 or coalesce(litros, 0) > 0 or coalesce(lubrificante_l, 0) > 0 or coalesce(km, 0) > 0 or ficha_id is not null or horas_manutencao > 0
         or disposicao is not null or length(trim(coalesce(motivo_parada, ''))) > 0) not valid;

-- quilômetros do dia: leitura final − inicial nos equipamentos de odômetro
create function fn_apont_km() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.medidor_ini is not null and new.medidor_fim is not null and (select medidor from equipamentos where id = new.equipamento_id) = 'odometro' then
    new.km := new.medidor_fim - new.medidor_ini; end if;
  return new;
end $$;
create trigger trg_0km before insert or update on equip_apontamentos for each row execute function fn_apont_km();

-- pagamento por quilômetro rodado
alter table equipamentos drop constraint equipamentos_valor_unidade_check;
alter table equipamentos add constraint equipamentos_valor_unidade_check check (valor_unidade in ('hora','dia','mes','km'));

-- 2.4 folga de pagamento da obra: lançada por período, sem apontamento dia a dia
create table obra_folgas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  ini date not null, fim date not null,
  descricao text,
  efeito text not null default 'obra' check (efeito in ('obra','proprietario')),   -- equipamentos no período: à disposição da obra (pagos) ou do proprietário (não pagos)
  por text default meu_nome(), em timestamptz not null default now(),
  check (fim >= ini)
);
create index on obra_folgas (obra_id, ini);
revoke all on obra_folgas from anon; grant select, insert, update, delete on obra_folgas to authenticated;
alter table obra_folgas enable row level security;
create policy sel on obra_folgas for select to authenticated using (acesso_obra(obra_id) and not eh('pendente'));
create policy esc on obra_folgas for all to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro')) with check (acesso_obra(obra_id) and eh('diretor','engenheiro'));
create trigger trg_audit after insert or update or delete on obra_folgas for each row execute function fn_audit();

create function fn_folga_sem_sobrepor() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from obra_folgas f where f.obra_id = new.obra_id and f.id <> new.id and f.ini <= new.fim and f.fim >= new.ini) then
    raise exception 'Já existe folga lançada nesta obra dentro deste período.'; end if;
  return new;
end $$;
create trigger trg_sobrepor before insert or update on obra_folgas for each row execute function fn_folga_sem_sobrepor();

-- o equipamento estava na obra no dia? (sem histórico de movimentação, considera que sim)
create function equip_na_obra(p_equip uuid, p_obra uuid, p_dia date) returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from equip_alocacoes al where al.equipamento_id = p_equip and al.obra_id = p_obra)
      or exists (select 1 from equip_alocacoes al where al.equipamento_id = p_equip and al.obra_id = p_obra and al.de <= p_dia and coalesce(al.ate, p_dia) >= p_dia)
$$;

-- dias do período que não são pagos: à disposição do proprietário (apontado no dia ou folga com esse efeito), sem hora trabalhada
create function equip_dias_sem_pagar(p_equip uuid, p_obra uuid, p_ini date, p_fim date) returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from generate_series(p_ini, p_fim, interval '1 day') g(d)
  where equip_na_obra(p_equip, p_obra, g.d::date)
    and not exists (select 1 from equip_apontamentos a where a.equipamento_id = p_equip and a.obra_id = p_obra and a.data = g.d::date and a.horas_trab > 0)
    and (exists (select 1 from equip_apontamentos a where a.equipamento_id = p_equip and a.obra_id = p_obra and a.data = g.d::date and a.disposicao = 'proprietario')
      or (exists (select 1 from obra_folgas f where f.obra_id = p_obra and g.d::date between f.ini and f.fim and f.efeito = 'proprietario')
          and not exists (select 1 from equip_apontamentos a where a.equipamento_id = p_equip and a.obra_id = p_obra and a.data = g.d::date and a.disposicao = 'obra')))
$$;

-- dias de folga em que o equipamento ficou à disposição da obra, sem apontamento: contam como diária
create function equip_folga_dias(p_equip uuid, p_obra uuid, p_ini date, p_fim date) returns setof date language sql stable security definer set search_path = public as $$
  select g.d::date from generate_series(p_ini, p_fim, interval '1 day') g(d)
  where equip_na_obra(p_equip, p_obra, g.d::date)
    and exists (select 1 from obra_folgas f where f.obra_id = p_obra and g.d::date between f.ini and f.fim and f.efeito = 'obra')
    and not exists (select 1 from equip_apontamentos a where a.equipamento_id = p_equip and a.obra_id = p_obra and a.data = g.d::date)
$$;
revoke all on function equip_na_obra(uuid, uuid, date), equip_dias_sem_pagar(uuid, uuid, date, date), equip_folga_dias(uuid, uuid, date, date) from public, anon;
grant execute on function equip_na_obra(uuid, uuid, date), equip_dias_sem_pagar(uuid, uuid, date, date), equip_folga_dias(uuid, uuid, date, date) to authenticated;

-- 2.3 e 2.5 efeito no valor: garantia e mensal proporcionais aos dias pagos; diária não conta dia do proprietário e conta folga da obra; por km
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure,
  $a$base := greatest(h_eq, coalesce(e.garantia_horas, 0));$a$,
  $a$base := greatest(h_eq, round(coalesce(e.garantia_horas, 0) * greatest(dias_per - equip_dias_sem_pagar(e.id, p_obra, p_ini, p_fim), 0)::numeric / dias_per, 2));$a$);
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure,
  $a$else base := round(dias::numeric / dias_per, 4);$a$,
  $a$else base := round(greatest(dias - equip_dias_sem_pagar(e.id, p_obra, p_ini, p_fim), 0)::numeric / dias_per, 4);$a$);
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure,
  $a$from equip_apontamentos a where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim group by a.data, a.servico) x group by 1),$a$,
  $a$from equip_apontamentos a where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim
            and (a.disposicao is distinct from 'proprietario' or a.horas_trab > 0) group by a.data, a.servico
          union all select fd, v_serv, 1.0 from equip_folga_dias(e.id, p_obra, p_ini, p_fim) fd where v_serv is not null) x group by 1),$a$);
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure,
  $a$if e.valor_unidade = 'dia' then
      for r in with y$a$,
  $a$if e.valor_unidade = 'km' then
      for r in select a.servico, sum(coalesce(a.km, a.medidor_fim - a.medidor_ini, 0)) k from equip_apontamentos a
               where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim group by 1 having sum(coalesce(a.km, a.medidor_fim - a.medidor_ini, 0)) > 0 loop
        v := round(r.k * e.valor, 2);
        if v > 0 then
          insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref)
          values (p_obra, fim, r.servico, e.cc, 'equipamento', e.codigo || ' · ' || e.descricao || case when e.propriedade = 'proprio' then ' (aluguel interno)' else ' (locação)' end,
                  round(r.k, 2), e.valor, v, 'MED-EQ ' || to_char(ini, 'MM/YYYY'));
          n := n + 1;
        end if;
      end loop;
    elsif e.valor_unidade = 'dia' then
      for r in with y$a$);

-- medição de locação: por km não tem proporcional de dias; as horas de manutenção entram no desconto por parada mecânica
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure,
  $a$r.valor_unidade not in ('hora','dia')$a$, $a$r.valor_unidade not in ('hora','dia','km')$a$);
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure,
  $a$(select coalesce(sum(a.horas_paradas), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim and a.motivo_parada ilike 'manuten%') hpm$a$,
  $a$(select coalesce(sum(case when a.motivo_parada ilike 'manuten%' then a.horas_paradas else 0 end + a.horas_manutencao), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim) hpm$a$);

-- 2.4 situação do ciclo de trabalho da obra: dias desde a última folga, para o alerta perto do limite
create function obra_folga_situacao(p_obra uuid) returns table (desde date, dias_corridos int, dias_trabalhados int, ciclo int, aviso int, em_folga boolean, folga_fim date)
language sql stable security definer set search_path = public as $$
  with h as (select hoje_br() d),
  atual as (select f.fim from obra_folgas f, h where f.obra_id = p_obra and h.d between f.ini and f.fim limit 1),
  ult as (select max(f.fim) + 1 d from obra_folgas f, h where f.obra_id = p_obra and f.fim < h.d),
  ini as (select coalesce((select d from ult), (select o.data_inicio from obras o where o.id = p_obra),
                          (select min(a.data) from equip_apontamentos a where a.obra_id = p_obra), (select d from h)) d)
  select ini.d, case when exists (select 1 from atual) then 0 else greatest(h.d - ini.d + 1, 0) end,
         (select count(distinct x.data)::int from (select a.data from equip_apontamentos a where a.obra_id = p_obra and a.horas_trab > 0 and a.data between ini.d and h.d
                                                   union select p.data from producao p where p.obra_id = p_obra and p.data between ini.d and h.d) x),
         coalesce((regra('folga_ciclo_dias', p_obra) #>> '{}')::int, 60), coalesce((regra('folga_aviso_dias', p_obra) #>> '{}')::int, 10),
         exists (select 1 from atual), (select fim from atual)
  from ini, h where acesso_obra(p_obra)
$$;
revoke all on function obra_folga_situacao(uuid) from public, anon; grant execute on function obra_folga_situacao(uuid) to authenticated;
