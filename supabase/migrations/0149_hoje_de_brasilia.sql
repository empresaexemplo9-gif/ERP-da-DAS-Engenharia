-- "Hoje" é o dia de Brasília, não o do servidor.
-- O banco roda em UTC: current_date vira o dia às 21h de Brasília. Quem baixava um título, programava um DGP,
-- fechava o ponto ou lançava um movimento entre 21h e meia-noite caía no dia (e, no dia 25 ou no último do mês,
-- na competência) seguinte. Tudo o que significa "hoje" passa a usar hoje_br(), como as demais regras já faziam.

-- 1. Funções: troca current_date por hoje_br() preservando o restante da definição, dono e permissões.
do $$
declare r record; def text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prokind = 'f' and p.prosrc ~* '\mcurrent_date\M'
           order by p.proname loop
    def := regexp_replace(pg_get_functiondef(r.oid), '\mcurrent_date\M', 'hoje_br()', 'gi');
    execute def;
  end loop;
end $$;

-- 2. Valores padrão das colunas de data.
alter table caixa_reposicoes     alter column data         set default hoje_br();
alter table diesel_pedidos       alter column data         set default hoje_br();
alter table equip_alocacoes      alter column de           set default hoje_br();
alter table est_mov              alter column data         set default hoje_br();
alter table fin_contas           alter column data_saldo   set default hoje_br();
alter table fornecedor_materiais alter column vigencia_ini set default hoje_br();
alter table frente_liberacoes    alter column data         set default hoje_br();
alter table negociacoes_preco    alter column data         set default hoje_br();
alter table terc_contratos       alter column inicio       set default hoje_br();

-- 3. Tabelas criadas depois da 0003 herdaram a permissão padrão do Supabase para visitante sem login.
--    As regras de acesso por linha já barravam a leitura; aqui a permissão em si é retirada, como nas demais.
do $$
declare t record;
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
             where n.nspname = 'public' and c.relkind in ('r', 'v', 'p') loop
      execute format('revoke all on %I from anon', t.relname);
    end loop;
    -- e as próximas tabelas criadas pelas migrações já nascem sem essa permissão
    execute 'alter default privileges in schema public revoke all on tables from anon';
  end if;
end $$;

notify pgrst, 'reload schema';
