-- Lançamentos e balancete por empresa do grupo (CNPJ): as obras que a empresa fatura. Sem empresa informada, vale a empresa
-- principal: obras sem CNPJ próprio e os lançamentos sem obra (movimentos bancários, por exemplo).

create function ctb_lancamentos_cnpj(p_ini date, p_fim date, p_empresa uuid default null)
returns table (data date, obra_id uuid, evento text, historico text, debito text, credito text, valor numeric, origem text, origem_id text)
language sql stable security definer set search_path = public as $$
  select l.* from ctb_lancamentos(p_ini, p_fim, null) l
  where case when p_empresa is null then l.obra_id is null or exists (select 1 from obras o where o.id = l.obra_id and o.empresa_cnpj_id is null)
             else exists (select 1 from obras o where o.id = l.obra_id and o.empresa_cnpj_id = p_empresa) end
$$;
create function ctb_balancete_cnpj(p_ini date, p_fim date, p_empresa uuid default null)
returns table (conta text, nome text, tipo text, saldo_anterior numeric, debitos numeric, creditos numeric, saldo_final numeric)
language sql stable security definer set search_path = public as $$
  with l as (select * from ctb_lancamentos_cnpj('1900-01-01', p_fim, p_empresa)),
  pernas as (select data, debito conta, valor d, 0::numeric c from l union all select data, credito, 0, valor from l)
  select c.codigo, c.nome, c.tipo,
         coalesce(sum(p.d - p.c) filter (where p.data < p_ini), 0), coalesce(sum(p.d) filter (where p.data >= p_ini), 0),
         coalesce(sum(p.c) filter (where p.data >= p_ini), 0), coalesce(sum(p.d - p.c), 0)
  from ctb_contas c left join pernas p on p.conta = c.codigo
  where meu_perfil() in ('financeiro','diretor')
  group by c.codigo, c.nome, c.tipo having count(p.conta) > 0 order by c.codigo
$$;
revoke execute on function ctb_lancamentos_cnpj(date, date, uuid), ctb_balancete_cnpj(date, date, uuid) from public, anon;
grant execute on function ctb_lancamentos_cnpj(date, date, uuid), ctb_balancete_cnpj(date, date, uuid) to authenticated;
