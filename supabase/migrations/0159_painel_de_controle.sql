-- Painel de controle do superadministrador: liga e desliga as ferramentas da plataforma.
-- Quem implanta a plataforma (superadministrador) escolhe quais telas, abas e recursos gerais ficam ativos para a empresa.
-- O que está desligado some das telas de todas as outras contas, inclusive de quem tem acesso total na empresa. Nada é
-- apagado: o que já foi lançado continua guardado e volta a aparecer quando a ferramenta é ligada de novo.
-- Tudo nasce ligado: só existe linha para o que já foi alterado alguma vez.
-- Só o superadministrador lê o estado completo e o histórico, e só ele altera, sempre pela função controle_definir.
-- As demais contas recebem apenas a lista do que está desligado, para a tela esconder.

-- 1. Estado de cada ferramenta. A chave diz o tipo: "tela:folha", "aba:financeiro.bancos", "recurso:excel"
create table controle_ferramentas (
  chave text primary key check (length(chave) <= 80 and chave ~ '^(tela|aba|recurso):[a-z0-9_]+(\.[a-z0-9_]+)?$'),
  ligada boolean not null,
  alterado_em timestamptz not null default now(),
  alterado_por uuid references auth.users(id) on delete set null
);
create index controle_ferramentas_alterado_por_idx on controle_ferramentas (alterado_por);

-- 2. Histórico: cada aplicação do painel vira uma linha, com o que mudou de fato e a observação de quem aplicou
create table controle_historico (
  id bigint generated always as identity primary key,
  quando timestamptz not null default now(),
  quem uuid references auth.users(id) on delete set null,
  quem_nome text,
  mudancas jsonb not null check (jsonb_typeof(mudancas) = 'array'),   -- [{ "chave": "tela:folha", "ligada": false }, ...]
  observacao text check (observacao is null or length(observacao) <= 500)
);
create index controle_historico_quem_idx on controle_historico (quem);
create index controle_historico_quando_idx on controle_historico (quando desc);

alter table controle_ferramentas enable row level security;
alter table controle_historico enable row level security;
revoke all on controle_ferramentas, controle_historico from anon, authenticated, public;
grant select on controle_ferramentas, controle_historico to authenticated;
-- só o superadministrador lê; ninguém grava direto na tabela (não há política de gravação)
create policy sel on controle_ferramentas for select to authenticated using ((select sou_super()));
create policy sel on controle_historico for select to authenticated using ((select sou_super()));

-- 3. O que está desligado: qualquer conta com login recebe só as chaves, para a tela esconder
create function controle_desligadas() returns text[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(chave order by chave), '{}') from controle_ferramentas where not ligada $$;
revoke all on function controle_desligadas() from public, anon;
grant execute on function controle_desligadas() to authenticated;

-- 4. Ligar e desligar, uma ou várias de uma vez: só o superadministrador (com a segunda etapa de login, quando exigida).
--    Grava no histórico apenas o que mudou de fato e devolve quantas ferramentas mudaram
create function controle_definir(p_mudancas jsonb, p_observacao text default null) returns int
language plpgsql security definer set search_path = public as $$
declare m jsonb; v_chave text; v_lig boolean; v_atual boolean; v_feitas jsonb := '[]'::jsonb; v_nome text;
begin
  if not sou_super() or meu_perfil() <> 'diretor' then
    raise exception 'Só o superadministrador liga ou desliga as ferramentas da plataforma.' using errcode = '42501';
  end if;
  if p_mudancas is null or jsonb_typeof(p_mudancas) <> 'array' or jsonb_array_length(p_mudancas) = 0 then
    raise exception 'Informe ao menos uma ferramenta para ligar ou desligar.';
  end if;
  if jsonb_array_length(p_mudancas) > 500 then raise exception 'São alterações demais de uma só vez.'; end if;
  if length(coalesce(p_observacao, '')) > 500 then raise exception 'A observação aceita até 500 caracteres.'; end if;
  perform pg_advisory_xact_lock(hashtext('controle_definir'));   -- duas aplicações ao mesmo tempo entram em fila
  for m in select * from jsonb_array_elements(p_mudancas) loop
    v_chave := m ->> 'chave';
    if v_chave is null or length(v_chave) > 80 or v_chave !~ '^(tela|aba|recurso):[a-z0-9_]+(\.[a-z0-9_]+)?$' then
      raise exception 'Ferramenta inválida: %', coalesce(v_chave, '(sem nome)');
    end if;
    if jsonb_typeof(m -> 'ligada') is distinct from 'boolean' then
      raise exception 'Informe se a ferramenta % fica ligada ou desligada.', v_chave;
    end if;
    if v_chave = 'tela:controle' then raise exception 'O painel de controle não pode ser desligado.'; end if;
    v_lig := (m ->> 'ligada')::boolean;
    v_atual := null;
    select ligada into v_atual from controle_ferramentas where chave = v_chave;
    if coalesce(v_atual, true) = v_lig then continue; end if;   -- já está assim: não entra no histórico
    insert into controle_ferramentas (chave, ligada, alterado_em, alterado_por) values (v_chave, v_lig, now(), auth.uid())
      on conflict (chave) do update set ligada = excluded.ligada, alterado_em = excluded.alterado_em, alterado_por = excluded.alterado_por;
    v_feitas := v_feitas || jsonb_build_object('chave', v_chave, 'ligada', v_lig);
  end loop;
  if jsonb_array_length(v_feitas) = 0 then return 0; end if;
  select coalesce(nullif(trim(nome), ''), email) into v_nome from perfis where user_id = auth.uid();
  insert into controle_historico (quem, quem_nome, mudancas, observacao)
    values (auth.uid(), v_nome, v_feitas, nullif(trim(coalesce(p_observacao, '')), ''));
  return jsonb_array_length(v_feitas);
end $$;
revoke all on function controle_definir(jsonb, text) from public, anon;
grant execute on function controle_definir(jsonb, text) to authenticated;

-- 5. O apontador também precisa saber o que está desligado (a barreira dele só deixa passar os caminhos listados).
--    O restante da função é o mesmo da versão anterior
create or replace function fn_pre_requisicao() returns void language plpgsql volatile security definer set search_path = public as $$
declare v_p text; v_c text; v_ro boolean;
begin
  if auth.uid() is null then return; end if;
  select perfil::text, somente_consulta into v_p, v_ro from perfis where user_id = auth.uid();
  v_c := coalesce(current_setting('request.path', true), '');
  if v_ro and v_c <> '/rpc/notif_ler' then
    perform set_config('transaction_read_only', 'on', true);
  end if;
  if v_p is distinct from 'apontador' then return; end if;
  if v_c in ('/perfis', '/regras', '/notificacoes', '/fichas', '/ficha_linhas', '/leituras_ia', '/sinc_envios',
             '/rpc/meu_perfil', '/rpc/meu_nome', '/rpc/notif_ler', '/rpc/campo_contexto', '/rpc/campo_parametros', '/rpc/ficha_anexar', '/rpc/usina_tickets_dia',
             '/rpc/deposito_local', '/rpc/cubagem_em', '/rpc/excluir_com_motivo', '/rpc/leitura_ia_iniciar', '/rpc/leitura_ia_concluir', '/rpc/leitura_ia_aplicar', '/rpc/leitura_ia_descartar',
             '/rpc/sinc_registrar', '/rpc/controle_desligadas') then return; end if;
  raise exception 'O perfil apontador não tem acesso a esta informação.' using errcode = '42501';
end $$;

-- 6. O histórico do painel (com as observações de quem implanta) não vai para o backup no computador, que é baixado por
--    quem tem acesso total na empresa. O estado das ferramentas vai, para uma restauração voltar com o mesmo conjunto
--    ligado. A cópia externa diária continua levando as duas tabelas
create or replace function backup_local_tabelas() returns table(esquema text, tabela text) language plpgsql stable security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor faz o backup no computador.'; end if;
  return query select t.esquema, t.tabela from backup_tabelas() t where t.esquema = 'public' and t.tabela <> 'controle_historico'
               union all select 'auth', 'users' order by 1, 2;
end $$;

create or replace function backup_local_dump(p_esquema text, p_tabela text, p_offset int, p_limit int) returns text language plpgsql stable security definer set search_path = public as $$
declare r text;
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor faz o backup no computador.'; end if;
  if p_esquema = 'public' and p_tabela = 'controle_historico' then raise exception 'Tabela fora do backup no computador: %.%', p_esquema, p_tabela; end if;
  if p_esquema = 'public' then return backup_dump(p_esquema, p_tabela, p_offset, p_limit); end if;
  if p_esquema = 'auth' and p_tabela = 'users' then
    select string_agg(l, E'\n' order by n) into r from (
      select jsonb_build_object('id', u.id, 'email', u.email, 'created_at', u.created_at, 'last_sign_in_at', u.last_sign_in_at)::text l, row_number() over (order by u.id) n from auth.users u) x
    where n > greatest(p_offset, 0) and n <= greatest(p_offset, 0) + greatest(p_limit, 1);
    return coalesce(r, '');
  end if;
  raise exception 'Tabela fora do backup no computador: %.%', p_esquema, p_tabela;
end $$;
