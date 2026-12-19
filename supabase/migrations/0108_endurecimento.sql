-- Endurecimento para uso real, pelos avisos do banco: caminho de busca fixo nas funções que não tinham,
-- regras de acesso que não reavaliam o usuário a cada linha, e índice em toda chave estrangeira.

alter function avos_civis(date, date) set search_path = public;
alter function chk_situacao(chk, integer) set search_path = public;
alter function fin_remessa_chave(text, text) set search_path = public;
alter function fn_arredonda() set search_path = public;

alter policy sel on perfis using (user_id = (select auth.uid()) or eh('diretor'));
alter policy sel on usuario_obras using (user_id = (select auth.uid()) or eh('diretor'));
alter policy sel_adm_equip on compras using (eh('adm_equip') and acesso_obra(obra_id) and created_by = (select auth.uid()));
alter policy upd_adm_equip on compras using (eh('adm_equip') and acesso_obra(obra_id) and created_by = (select auth.uid()));
alter policy sel on notificacoes using ((user_id = (select auth.uid()) or (user_id is null and perfil = meu_perfil())) and (obra_id is null or eh('diretor','financeiro','dp') or acesso_obra(obra_id)));

-- índice para cada chave estrangeira que ainda não tem um começando pelas mesmas colunas (exclusões e junções mais rápidas)
do $$
declare r record; n int := 0;
begin
  for r in
    select c.conrelid::regclass tab, c.conname, c.conkey,
           (select string_agg(quote_ident(a.attname), ', ' order by k.ord) from unnest(c.conkey) with ordinality k(att, ord) join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.att) cols
    from pg_constraint c join pg_class t on t.oid = c.conrelid join pg_namespace ns on ns.oid = t.relnamespace
    where c.contype = 'f' and ns.nspname = 'public'
      and not exists (select 1 from pg_index i where i.indrelid = c.conrelid and i.indpred is null
                      and (i.indkey::int2[])[0:array_length(c.conkey, 1) - 1] = c.conkey)
  loop
    execute format('create index if not exists %I on %s (%s)', left('ix_' || r.conname, 63), r.tab, r.cols);
    n := n + 1;
  end loop;
  raise notice 'índices criados: %', n;
end $$;
