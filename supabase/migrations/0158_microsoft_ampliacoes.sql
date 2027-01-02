-- Vínculo com a Microsoft 365, segunda parte: o que entra na EAR e o que roda sem ninguém conectado.
--
-- Até aqui a EAR só enviava para a Microsoft, sempre pela conta da pessoa conectada. Esta migração acrescenta:
--   1. novos tipos no registro de envios: tarefa (To Do e Planner), planilha fixa do Excel e envio automático do servidor;
--   2. o registro do que foi trazido da Microsoft para dentro da EAR (anexo de e-mail e arquivo do OneDrive), por obra;
--   3. a parte do servidor: assinaturas de aviso no Microsoft Graph e os avisos recebidos (e-mail novo na caixa da empresa).
-- O segredo do aplicativo não fica no banco: fica nos segredos das funções do servidor (ver docs/microsoft-365.md).

-- ---------------------------------------------------------------- 1. registro de envios: novos tipos
alter table microsoft_envios drop constraint microsoft_envios_servico_check;
alter table microsoft_envios add constraint microsoft_envios_servico_check
  check (servico in ('onedrive', 'email', 'teams', 'calendario', 'tarefa', 'excel', 'automatico'));

-- ---------------------------------------------------------------- 2. o que foi trazido da Microsoft
-- O arquivo fica no bucket "anexos", na pasta da obra (<obra>/microsoft/...), com as mesmas permissões dos demais anexos.
-- O registro não se altera nem se apaga: quem trouxe, quando, de onde veio (remetente e assunto, ou pasta do OneDrive).
create table microsoft_recebidos (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid(),
  quem text not null default meu_nome(),
  obra_id uuid not null references obras(id) on delete restrict,
  origem text not null check (origem in ('email', 'onedrive')),
  remetente text check (remetente is null or length(remetente) <= 320),
  assunto text check (assunto is null or length(assunto) <= 500),
  arquivo text not null check (length(arquivo) between 1 and 300),
  tipo text check (tipo is null or length(tipo) <= 200),
  bytes bigint check (bytes is null or bytes >= 0),
  path text not null unique check (length(path) between 10 and 600),
  descricao text check (descricao is null or length(descricao) <= 500),
  recebido_em timestamptz,                -- data do e-mail ou da última alteração do arquivo na Microsoft
  em timestamptz not null default now(),
  -- o arquivo registrado é o da pasta da própria obra
  constraint microsoft_recebidos_pasta check (path like obra_id::text || '/microsoft/%')
);
create index microsoft_recebidos_obra_idx on microsoft_recebidos (obra_id, em desc);
create index microsoft_recebidos_user_idx on microsoft_recebidos (user_id);
alter table microsoft_recebidos enable row level security;
revoke all on microsoft_recebidos from anon, authenticated, public;
grant select, insert on microsoft_recebidos to authenticated;
-- lê quem já lê os anexos da obra; registra quem já pode anexar na obra (mesmos perfis das políticas do bucket "anexos")
create policy sel on microsoft_recebidos for select to authenticated
  using (eh('diretor','engenheiro','controller','adm','financeiro','adm_equip') and acesso_obra(obra_id));
create policy ins on microsoft_recebidos for insert to authenticated
  with check (user_id = (select auth.uid()) and eh('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(obra_id));

-- ---------------------------------------------------------------- 3. servidor: assinaturas e avisos
-- Assinatura = pedido feito à Microsoft para avisar a EAR quando algo muda (hoje: e-mail novo na caixa da empresa).
-- A Microsoft exige renovação a cada poucos dias; a função do servidor renova e o agendamento abaixo a chama todo dia.
create table microsoft_assinaturas (
  id text primary key check (length(id) between 8 and 120),          -- identificador da assinatura na Microsoft
  recurso text not null check (length(recurso) <= 400),
  caixa text not null check (length(caixa) between 3 and 320),
  expira_em timestamptz not null,
  ativa boolean not null default true,
  criada_por text,
  criada_em timestamptz not null default now(),
  renovada_em timestamptz,
  ultimo_erro text check (ultimo_erro is null or length(ultimo_erro) <= 500)
);
create table microsoft_avisos (
  id bigint generated always as identity primary key,
  assinatura text not null,
  tipo text not null check (length(tipo) <= 40),                      -- created, updated, deleted
  item_id text not null check (length(item_id) <= 400),
  caixa text,
  remetente text check (remetente is null or length(remetente) <= 320),
  assunto text check (assunto is null or length(assunto) <= 500),
  tem_anexo boolean,
  recebido_em timestamptz,
  em timestamptz not null default now(),
  unique (assinatura, item_id, tipo)                                  -- a Microsoft pode repetir o mesmo aviso
);
create index microsoft_avisos_em_idx on microsoft_avisos (em desc);
alter table microsoft_assinaturas enable row level security;
alter table microsoft_avisos enable row level security;
revoke all on microsoft_assinaturas, microsoft_avisos from anon, authenticated, public;
grant select on microsoft_assinaturas, microsoft_avisos to authenticated;
grant all on microsoft_assinaturas, microsoft_avisos to service_role;
grant usage on sequence microsoft_avisos_id_seq to service_role;
-- só quem tem acesso total vê; quem grava é a função do servidor
create policy sel on microsoft_assinaturas for select to authenticated using (eh('diretor'));
create policy sel on microsoft_avisos for select to authenticated using (eh('diretor'));

-- quem pode mandar na parte do servidor (ligar, renovar e desligar os avisos): acesso total, sem ser somente consulta
create function microsoft_admin() returns boolean language sql stable security definer set search_path = public as $$
  select meu_perfil() = 'diretor' and not eu_consulta() $$;
revoke all on function microsoft_admin() from public, anon;
grant execute on function microsoft_admin() to authenticated;

-- a função do servidor entrega aqui cada aviso da Microsoft; repetido não duplica; aviso novo vai para o sino de quem tem acesso total
create function microsoft_aviso_registrar(p_assinatura text, p_tipo text, p_item text, p_caixa text, p_remetente text, p_assunto text, p_tem_anexo boolean, p_recebido timestamptz)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not exists (select 1 from microsoft_assinaturas where id = p_assinatura and ativa) then return false; end if;
  insert into microsoft_avisos (assinatura, tipo, item_id, caixa, remetente, assunto, tem_anexo, recebido_em)
  values (p_assinatura, left(coalesce(p_tipo, 'created'), 40), left(p_item, 400), p_caixa, left(p_remetente, 320), left(p_assunto, 500), p_tem_anexo, p_recebido)
  on conflict (assinatura, item_id, tipo) do nothing returning id into v_id;
  if v_id is null then return false; end if;
  if coalesce(p_tipo, 'created') = 'created' then
    begin
      perform notificar('diretor', null, null, 'E-mail novo em ' || coalesce(p_caixa, 'caixa da empresa'),
        coalesce(nullif(p_remetente, ''), 'Remetente não informado') || ': ' || coalesce(nullif(left(p_assunto, 200), ''), '(sem assunto)')
        || case when p_tem_anexo then ' · com anexo' else '' end, 'microsoft');
    exception when others then null;   -- o aviso no sino nunca impede o registro
    end;
  end if;
  return true;
end $$;
revoke all on function microsoft_aviso_registrar(text, text, text, text, text, text, boolean, timestamptz) from public, anon, authenticated;
grant execute on function microsoft_aviso_registrar(text, text, text, text, text, text, boolean, timestamptz) to service_role;

-- envio automático pelo servidor (resumo diário, link do checklist) entra no mesmo registro de envios, no nome de quem pediu
-- (a função do servidor chama com a credencial de quem clicou; por isso vale a política de inclusão de sempre)

-- renovação diária das assinaturas: o banco chama a função do servidor com a chave guardada no cofre.
-- Sem as duas chaves no cofre (microsoft_funcao_url e microsoft_chave), não faz nada: a parte do servidor é opcional.
create function microsoft_renovar_disparar() returns void language plpgsql security definer set search_path = public as $$
declare v_url text; v_chave text;
begin
  if not exists (select 1 from microsoft_assinaturas where ativa) then return; end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'microsoft_funcao_url';
  select decrypted_secret into v_chave from vault.decrypted_secrets where name = 'microsoft_chave';
  if v_url is null or v_chave is null then return; end if;
  perform net.http_post(url := v_url, headers := jsonb_build_object('content-type', 'application/json', 'x-ms-chave', v_chave),
                        body := jsonb_build_object('acao', 'renovar'), timeout_milliseconds := 10000);
end $$;
revoke all on function microsoft_renovar_disparar() from public, anon, authenticated;

-- todo dia às 03h40 de Brasília (06h40 UTC), depois do backup
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'ear-microsoft-renovar';
    perform cron.schedule('ear-microsoft-renovar', '40 6 * * *', 'select public.microsoft_renovar_disparar()');
  end if;
end $$;
