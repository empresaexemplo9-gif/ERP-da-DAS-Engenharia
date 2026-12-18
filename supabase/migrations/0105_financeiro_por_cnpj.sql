-- Financeiro por empresa do grupo (CNPJ): títulos das obras que a empresa fatura e contas bancárias da empresa.
-- Sem empresa informada, vale a empresa principal: obras sem CNPJ próprio, títulos sem obra e contas sem empresa.

alter table fin_contas add column empresa_cnpj_id uuid references empresas_cnpj(id);
-- mesma lista de títulos de sempre, filtrada pela empresa; roda com as permissões de quem chama
do $$
begin
  execute format($f$create function fin_titulos_cnpj(p_empresa uuid default null) returns %s language sql stable set search_path = public as $q$
    select t.* from fin_titulos(null) t
    where case when p_empresa is null then t.obra_id is null or exists (select 1 from obras o where o.id = t.obra_id and o.empresa_cnpj_id is null)
               else exists (select 1 from obras o where o.id = t.obra_id and o.empresa_cnpj_id = p_empresa) end
  $q$ $f$, pg_get_function_result('fin_titulos'::regproc));
end $$;
revoke execute on function fin_titulos_cnpj(uuid) from public, anon;
grant execute on function fin_titulos_cnpj(uuid) to authenticated;
