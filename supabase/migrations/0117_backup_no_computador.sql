-- Backup no computador do diretor: o navegador lê os dados e os anexos e grava numa pasta escolhida por ele.
-- Só o diretor (com a segunda etapa de login, quando exigida) usa estas rotinas; cada cópia fica registrada no histórico.

alter table backup_execucoes drop constraint backup_execucoes_tipo_check;
alter table backup_execucoes add constraint backup_execucoes_tipo_check check (tipo in ('diario','manual','local'));

-- tabelas do sistema e a lista de logins (sem senha: na cópia local vão só o identificador e o e-mail de cada usuário)
create function backup_local_tabelas() returns table(esquema text, tabela text) language plpgsql stable security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor faz o backup no computador.'; end if;
  return query select t.esquema, t.tabela from backup_tabelas() t where t.esquema = 'public' union all select 'auth', 'users' order by 1, 2;
end $$;

create function backup_local_dump(p_esquema text, p_tabela text, p_offset int, p_limit int) returns text language plpgsql stable security definer set search_path = public as $$
declare r text;
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor faz o backup no computador.'; end if;
  if p_esquema = 'public' then return backup_dump(p_esquema, p_tabela, p_offset, p_limit); end if;
  if p_esquema = 'auth' and p_tabela = 'users' then
    select string_agg(l, E'\n' order by n) into r from (
      select jsonb_build_object('id', u.id, 'email', u.email, 'created_at', u.created_at, 'last_sign_in_at', u.last_sign_in_at)::text l, row_number() over (order by u.id) n from auth.users u) x
    where n > greatest(p_offset, 0) and n <= greatest(p_offset, 0) + greatest(p_limit, 1);
    return coalesce(r, '');
  end if;
  raise exception 'Tabela fora do backup no computador: %.%', p_esquema, p_tabela;
end $$;

-- anexos de todos os buckets, para o navegador baixar o que ainda não tem na pasta
create function backup_local_arquivos() returns table(bucket text, nome text, versao text, bytes bigint) language plpgsql stable security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor faz o backup no computador.'; end if;
  return query select o.bucket_id::text, o.name::text, coalesce(o.updated_at, o.created_at)::text, coalesce((o.metadata->>'size')::bigint, 0) from storage.objects o order by 1, 2;
end $$;

-- registro da cópia feita no computador (quem, quando, quanto)
create function backup_local_registrar(p_tabelas int, p_linhas bigint, p_arquivos int, p_falhas int, p_bytes bigint, p_destino text, p_inicio timestamptz default now()) returns void language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor faz o backup no computador.'; end if;
  insert into backup_execucoes (tipo, inicio, fim, status, pasta, tabelas, linhas, arquivos, arquivos_falha, bytes, pedido_por, erro)
  values ('local', least(coalesce(p_inicio, now()), now()), now(), 'ok', left(coalesce(p_destino, 'computador'), 200), greatest(p_tabelas, 0), greatest(p_linhas, 0), greatest(p_arquivos, 0), greatest(p_falhas, 0), greatest(p_bytes, 0), meu_nome(),
          case when p_falhas > 0 then p_falhas || ' anexo(s) não puderam ser baixados; serão tentados de novo na próxima cópia.' end);
end $$;

revoke all on function backup_local_tabelas(), backup_local_dump(text, text, int, int), backup_local_arquivos(), backup_local_registrar(int, bigint, int, int, bigint, text, timestamptz) from public, anon;
grant execute on function backup_local_tabelas(), backup_local_dump(text, text, int, int), backup_local_arquivos(), backup_local_registrar(int, bigint, int, int, bigint, text, timestamptz) to authenticated;

-- situação: o "último backup" do aviso de 36 horas é o externo; o do computador aparece à parte
create or replace function backup_situacao() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor consulta o backup.'; end if;
  return jsonb_build_object(
    'configurado', (backup_cfg() ? 'key') and (backup_cfg() ? 'url'),
    'ultimas', coalesce((select jsonb_agg(to_jsonb(x) - 'cursor' order by x.inicio desc) from (select * from backup_execucoes order by inicio desc limit 12) x), '[]'::jsonb),
    'ultimo_ok', (select max(fim) from backup_execucoes where status = 'ok' and tipo <> 'local'),
    'ultimo_local', (select max(fim) from backup_execucoes where status = 'ok' and tipo = 'local'),
    'arquivos_copiados', (select count(*) from backup_arquivos where erro is null),
    'arquivos_bytes', (select coalesce(sum(bytes), 0) from backup_arquivos where erro is null),
    'arquivos_com_falha', (select count(*) from backup_arquivos where erro is not null),
    'arquivos_pendentes', (select count(*) from backup_pendentes(100000)));
end $$;
