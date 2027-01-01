-- Vínculo com a Microsoft 365: conta de cada pessoa, OneDrive/SharePoint, Outlook, calendário e Teams, pelo Microsoft Graph.
--
-- A configuração da empresa fica na regra geral "microsoft" (tabela regras): só quem tem acesso total grava e todos leem,
-- porque a conexão é feita no navegador de cada pessoa. Nada do que fica no banco é segredo: o identificador do aplicativo
-- e o do diretório são públicos por natureza, e as credenciais de cada pessoa ficam só no navegador dela, nunca aqui.
-- Este arquivo cria o que a regra não cobre: quem vinculou qual conta e o registro do que saiu da plataforma por esse caminho.

-- 1. Conta Microsoft vinculada por pessoa (uma por usuário). A própria pessoa vincula e desvincula; quem tem acesso total vê todas.
--    Só a própria pessoa desvincula: a conexão fica no navegador dela, e apagar a linha daqui não a desfaz. Para cortar o
--    acesso de alguém, o administrador do Microsoft 365 revoga no portal da Microsoft.
create table microsoft_contas (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  conta text not null check (length(conta) between 3 and 320),
  nome text check (nome is null or length(nome) <= 200),
  diretorio text check (diretorio is null or length(diretorio) <= 80),
  ms_id text check (ms_id is null or length(ms_id) <= 80),
  vinculada_em timestamptz not null default now()
);
alter table microsoft_contas enable row level security;
revoke all on microsoft_contas from anon, public;
grant select, insert, update, delete on microsoft_contas to authenticated;
create policy sel on microsoft_contas for select to authenticated using (user_id = (select auth.uid()) or eh('diretor'));
create policy ins on microsoft_contas for insert to authenticated with check (user_id = (select auth.uid()));
create policy upd on microsoft_contas for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy del on microsoft_contas for delete to authenticated using (user_id = (select auth.uid()));
create trigger trg_audit after insert or update or delete on microsoft_contas for each row execute function fn_audit();

-- 2. Registro do que saiu da plataforma pela Microsoft: quem, quando, por qual serviço e para onde. Não se altera nem se apaga.
create table microsoft_envios (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid(),
  quem text not null default meu_nome(),
  obra_id uuid references obras(id) on delete set null,
  tela text check (tela is null or length(tela) <= 120),
  servico text not null check (servico in ('onedrive', 'email', 'teams', 'calendario')),
  destino text check (destino is null or length(destino) <= 2000),
  arquivo text check (arquivo is null or length(arquivo) <= 300),
  link text check (link is null or length(link) <= 2000),
  em timestamptz not null default now()
);
create index microsoft_envios_em_idx on microsoft_envios (em desc);
create index microsoft_envios_user_id_idx on microsoft_envios (user_id);
create index microsoft_envios_obra_id_idx on microsoft_envios (obra_id);
alter table microsoft_envios enable row level security;
revoke all on microsoft_envios from anon, public;
grant select, insert on microsoft_envios to authenticated;
create policy sel on microsoft_envios for select to authenticated using (user_id = (select auth.uid()) or eh('diretor'));
create policy ins on microsoft_envios for insert to authenticated with check (user_id = (select auth.uid()));

-- 3. A regra "microsoft" só vale como regra geral e com o formato esperado: os dois identificadores entram em endereços
--    da Microsoft montados no navegador, então só passam letras, números, ponto e hífen.
create function fn_regra_microsoft() returns trigger language plpgsql set search_path = public as $$
declare v jsonb := new.valor;
begin
  if new.chave <> 'microsoft' then return new; end if;
  if new.obra_id is not null then raise exception 'O vínculo com a Microsoft é da empresa inteira, não de uma obra.'; end if;
  if jsonb_typeof(v) <> 'object' then raise exception 'Configuração da Microsoft em formato inválido.'; end if;
  if coalesce(v->>'clientId', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'O ID do aplicativo (cliente) tem o formato 00000000-0000-0000-0000-000000000000. Copie do cadastro do aplicativo na Microsoft.'; end if;
  if coalesce(v->>'tenant', '') !~* '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|common|organizations|consumers|[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+)$' then
    raise exception 'O ID do diretório (locatário) tem o formato 00000000-0000-0000-0000-000000000000, ou é o domínio da empresa na Microsoft (exemplo: empresa.onmicrosoft.com).'; end if;
  return new;
end $$;
create trigger trg_regra_microsoft before insert or update on regras for each row execute function fn_regra_microsoft();
-- função de gatilho não é chamada direto pela API (o gatilho dispara do mesmo jeito)
revoke execute on function fn_regra_microsoft() from public, anon, authenticated;

-- 4. Quem entra pela primeira vez com a conta Microsoft ("Entrar com Microsoft") chega com o nome que a Microsoft informa.
--    A conta nasce como qualquer outra: aguardando quem tem acesso total definir o setor e as obras. O link de convite e a
--    reserva de superadministrador continuam valendo só para a conta criada com e-mail e senha, confirmada pelo link.
create or replace function fn_novo_usuario() returns trigger language plpgsql security definer set search_path = public as $$
declare v_perfil perfil_t; v_c convites; v_tok text := nullif(trim(new.raw_user_meta_data->>'convite'), '');
  -- o nome vem do cadastro na EAR (nome) ou, para quem entra com a conta Microsoft, do que a Microsoft informa (full_name, name)
  v_nome text := coalesce(nullif(trim(new.raw_user_meta_data->>'nome'), ''), nullif(trim(new.raw_user_meta_data->>'full_name'), ''), nullif(trim(new.raw_user_meta_data->>'name'), ''));
begin
  perform pg_advisory_xact_lock(4711);
  if v_tok is not null then
    select * into v_c from convites where token_hash = encode(sha256(convert_to(v_tok, 'UTF8')), 'hex')
      and usado_em is null and cancelado_em is null and expira_em > now() and lower(email) = lower(new.email) for update;
  end if;
  if v_c.id is not null then
    insert into perfis (user_id, email, nome, perfil, cargo, somente_consulta, telas_ocultas)
    values (new.id, new.email, coalesce(v_nome, v_c.nome, ''), v_c.perfil, v_c.cargo, v_c.somente_consulta, v_c.telas_ocultas);
    insert into usuario_obras select new.id, o from unnest(v_c.obras) o where exists (select 1 from obras ob where ob.id = o) on conflict do nothing;
    update convites set usado_em = now(), usado_por = new.id where id = v_c.id;
    begin
      perform notificar('diretor', null, null, 'Convite aceito',
        coalesce(v_nome, v_c.nome, new.email) || ' criou a conta pelo link de convite.', 'usuarios');
    exception when others then null;
    end;
    return new;
  end if;
  v_perfil := case when exists (select 1 from perfis where perfil = 'diretor') then 'pendente'::perfil_t else 'diretor'::perfil_t end;
  insert into perfis (user_id, email, nome, perfil) values (new.id, new.email, coalesce(v_nome, ''), v_perfil);
  if v_perfil = 'pendente' then
    begin
      perform notificar('diretor', null, null, 'Nova conta aguardando liberação',
        coalesce(v_nome, new.email) || ' criou a conta. Defina o setor e as obras em Usuários e acessos.', 'usuarios');
    exception when others then null;   -- o aviso nunca impede a criação da conta
    end;
  end if;
  return new;
end $$;
