-- Backup externo (sem depender do plano pago do Supabase): os dados de todas as tabelas e os arquivos dos buckets
-- são copiados todo dia para um armazenamento privado fora do Supabase (Vercel Blob), pela função "backup".
-- As chaves ficam no cofre do banco (vault), nunca no repositório.

do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then create extension if not exists pg_net; end if;
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then create extension if not exists pg_cron; end if;
end $$;

create table backup_execucoes (
  id uuid primary key default gen_random_uuid(),
  tipo text not null default 'diario' check (tipo in ('diario','manual')),
  inicio timestamptz not null default now(), fim timestamptz,
  status text not null default 'rodando' check (status in ('rodando','ok','erro')),
  pasta text, tabelas int not null default 0, linhas bigint not null default 0,
  arquivos int not null default 0, arquivos_falha int not null default 0, bytes bigint not null default 0,
  cursor jsonb not null default '{}', erro text, pedido_por text);
create table backup_arquivos (
  bucket text not null, nome text not null, versao text not null, bytes bigint,
  copiado_em timestamptz not null default now(), erro text, tentativas int not null default 0,
  primary key (bucket, nome));
alter table backup_execucoes enable row level security;
alter table backup_arquivos enable row level security;
create policy sel on backup_execucoes for select to authenticated using (eh('diretor'));
create policy sel on backup_arquivos for select to authenticated using (eh('diretor'));
revoke all on backup_execucoes, backup_arquivos from anon, authenticated;
grant select on backup_execucoes, backup_arquivos to authenticated;

-- chaves e endereços, lidos do cofre: só a função de backup (service_role) enxerga
create function backup_cfg() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(replace(name, 'backup_', ''), decrypted_secret), '{}'::jsonb)
  from vault.decrypted_secrets where name in ('backup_url', 'backup_key', 'backup_bypass', 'backup_funcao_url')
$$;

-- o que entra na cópia: todas as tabelas do sistema, os usuários (login) e o índice dos arquivos
create function backup_tabelas() returns table(esquema text, tabela text, ordem text) language sql stable security definer set search_path = public as $$
  select n.nspname::text, c.relname::text,
         coalesce((select string_agg(quote_ident(a.attname), ', ' order by k.ord)
                   from pg_index i, unnest(i.indkey) with ordinality k(attnum, ord) join pg_attribute a on a.attrelid = c.oid and a.attnum = k.attnum
                   where i.indrelid = c.oid and i.indisprimary), 'ctid')
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where c.relkind = 'r' and (n.nspname = 'public' or (n.nspname = 'auth' and c.relname in ('users', 'identities')) or (n.nspname = 'storage' and c.relname in ('buckets', 'objects')))
  order by 1, 2
$$;

-- um trecho de uma tabela, uma linha em JSON por linha de texto
create function backup_dump(p_esquema text, p_tabela text, p_offset int, p_limit int) returns text language plpgsql stable security definer set search_path = public as $$
declare o text; r text;
begin
  select ordem into o from backup_tabelas() where esquema = p_esquema and tabela = p_tabela;
  if o is null then raise exception 'Tabela fora do backup: %.%', p_esquema, p_tabela; end if;
  execute format('select string_agg(l, E''\n'' order by n) from (select to_jsonb(t)::text l, row_number() over (order by %s) n from %I.%I t) x where n > %s and n <= %s',
                 o, p_esquema, p_tabela, greatest(p_offset, 0), greatest(p_offset, 0) + greatest(p_limit, 1)) into r;
  return coalesce(r, '');
end $$;

-- arquivos dos buckets que ainda não foram copiados (ou mudaram depois da cópia); falha é tentada de novo até 5 vezes
create function backup_pendentes(p_limit int default 20) returns table(bucket text, nome text, versao text, bytes bigint) language sql stable security definer set search_path = public as $$
  select o.bucket_id::text, o.name::text, coalesce(o.updated_at, o.created_at)::text, coalesce((o.metadata->>'size')::bigint, 0)
  from storage.objects o
  where not exists (select 1 from backup_arquivos b where b.bucket = o.bucket_id and b.nome = o.name and b.versao = coalesce(o.updated_at, o.created_at)::text and (b.erro is null or b.tentativas >= 5))
  order by o.created_at, o.name limit greatest(p_limit, 1)
$$;

-- chama a função de backup (pelo agendamento, pelo botão do diretor ou por ela mesma, para continuar um backup longo)
create function backup_disparar(p_exec uuid default null, p_tipo text default 'diario', p_por text default null) returns void language plpgsql security definer set search_path = public as $$
declare c jsonb := backup_cfg();
begin
  if c->>'funcao_url' is null or c->>'key' is null then raise exception 'Backup externo ainda não configurado (faltam as chaves no cofre).'; end if;
  perform net.http_post(url := c->>'funcao_url', headers := jsonb_build_object('content-type', 'application/json', 'x-backup-key', c->>'key'),
                        body := jsonb_build_object('exec', p_exec, 'tipo', p_tipo, 'por', p_por), timeout_milliseconds := 10000);
end $$;

-- botão "Fazer backup agora" (diretor)
create function backup_agora() returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor pode pedir um backup.'; end if;
  if exists (select 1 from backup_execucoes where status = 'rodando' and inicio > now() - interval '20 minutes') then raise exception 'Já existe um backup em andamento. Aguarde alguns minutos.'; end if;
  perform backup_disparar(null, 'manual', meu_nome());
end $$;

-- situação para a tela do diretor
create function backup_situacao() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor consulta o backup.'; end if;
  return jsonb_build_object(
    'configurado', (backup_cfg() ? 'key') and (backup_cfg() ? 'url'),
    'ultimas', coalesce((select jsonb_agg(to_jsonb(x) - 'cursor' order by x.inicio desc) from (select * from backup_execucoes order by inicio desc limit 10) x), '[]'::jsonb),
    'ultimo_ok', (select max(fim) from backup_execucoes where status = 'ok'),
    'arquivos_copiados', (select count(*) from backup_arquivos where erro is null),
    'arquivos_bytes', (select coalesce(sum(bytes), 0) from backup_arquivos where erro is null),
    'arquivos_com_falha', (select count(*) from backup_arquivos where erro is not null),
    'arquivos_pendentes', (select count(*) from backup_pendentes(100000)));
end $$;

revoke all on function backup_cfg(), backup_tabelas(), backup_dump(text, text, int, int), backup_pendentes(int), backup_disparar(uuid, text, text), backup_agora(), backup_situacao() from public, anon, authenticated;
grant execute on function backup_cfg(), backup_tabelas(), backup_dump(text, text, int, int), backup_pendentes(int), backup_disparar(uuid, text, text) to service_role;
grant execute on function backup_agora(), backup_situacao() to authenticated;
grant all on backup_execucoes, backup_arquivos to service_role;

-- todo dia às 03h20 de Brasília (06h20 UTC)
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'ear-backup-diario';
    perform cron.schedule('ear-backup-diario', '20 6 * * *', 'select public.backup_disparar(null, ''diario'')');
  end if;
end $$;
