-- Regras configuráveis: definições que dependiam do cliente passam a ser opções que o diretor muda quando quiser.
-- Cada regra tem um padrão igual ao comportamento atual; nada muda até alguém alterar a regra.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. armazenamento das regras: geral (obra vazia) ou própria de uma obra, que vale sobre a geral
create table regras (
  id uuid primary key default gen_random_uuid(),
  chave text not null check (chave ~ '^[a-z0-9_]+$'),
  obra_id uuid references obras(id) on delete cascade,
  valor jsonb not null,
  por text default meu_nome(), em timestamptz not null default now()
);
create unique index regras_uma on regras (chave, coalesce(obra_id, '00000000-0000-0000-0000-000000000000'::uuid));
alter table regras enable row level security;
revoke all on regras from anon, public; grant select, insert, update, delete on regras to authenticated;
create policy sel on regras for select to authenticated using (true);
create policy esc on regras for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create trigger trg_audit after insert or update or delete on regras for each row execute function fn_audit();
create function regra(p_chave text, p_obra uuid default null) returns jsonb language sql stable security definer set search_path = public as $$
  select r.valor from regras r where r.chave = p_chave and (r.obra_id = p_obra or r.obra_id is null) order by (r.obra_id is null) limit 1
$$;
create function regra_b(p_chave text, p_padrao boolean, p_obra uuid default null) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((regra(p_chave, p_obra) #>> '{}')::boolean, p_padrao)
$$;
create function regra_t(p_chave text, p_padrao text, p_obra uuid default null) returns text language sql stable security definer set search_path = public as $$
  select coalesce(regra(p_chave, p_obra) #>> '{}', p_padrao)
$$;
create function regra_lista(p_chave text, p_obra uuid default null) returns text[] language sql stable security definer set search_path = public as $$
  select case when jsonb_typeof(regra(p_chave, p_obra)) = 'array' then array(select jsonb_array_elements_text(regra(p_chave, p_obra))) end
$$;
revoke execute on function regra(text, uuid), regra_b(text, boolean, uuid), regra_t(text, text, uuid), regra_lista(text, uuid) from public, anon;
grant execute on function regra(text, uuid), regra_b(text, boolean, uuid), regra_t(text, text, uuid), regra_lista(text, uuid) to authenticated;

-- 2. verificação em duas etapas obrigatória por perfil: quem está num perfil exigido e entrou sem a segunda etapa fica sem acesso aos dados
create or replace function meu_perfil() returns perfil_t language sql stable security definer set search_path = public as $$
  select coalesce((select case when p.perfil::text = any(coalesce((select array(select jsonb_array_elements_text(r.valor)) from regras r where r.chave = 'mfa_perfis' and r.obra_id is null and jsonb_typeof(r.valor) = 'array'), '{}'))
                                and coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', 'aal1') <> 'aal2' then 'pendente'::perfil_t else p.perfil end
                   from perfis p where p.user_id = auth.uid()), 'pendente'::perfil_t)
$$;
-- quem exige a segunda etapa do próprio perfil precisa estar usando a segunda etapa, para não se trancar para fora
create function fn_regras_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.chave = 'mfa_perfis' and jsonb_typeof(new.valor) = 'array' and new.valor ? 'diretor'
     and coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', 'aal1') <> 'aal2' then
    raise exception 'Para exigir a verificação em duas etapas do diretor, ative-a na sua conta e entre com o código antes de gravar esta regra.'; end if;
  new.por := meu_nome(); new.em := now();
  return new;
end $$;
create trigger trg_guard before insert or update on regras for each row execute function fn_regras_guard();

-- 3. diretor pode ou não aprovar o nível do engenheiro (padrão: pode)
create function fn_nivel_engenheiro() returns trigger language plpgsql security definer set search_path = public as $$
declare a text := to_jsonb(old) ->> tg_argv[0]; d text := to_jsonb(new) ->> tg_argv[0];
begin
  if auth.uid() is null then return new; end if;
  if a = 'aguardando_engenheiro' and d is distinct from a and d not in ('devolvida','devolvido','cancelada','cancelado','rascunho')
     and meu_perfil() = 'diretor' and not regra_b('diretor_aprova_nivel_engenheiro', true, (to_jsonb(new) ->> 'obra_id')::uuid) then
    raise exception 'Pela regra da empresa, o nível do engenheiro é aprovado pelo engenheiro da obra; o diretor aprova o nível seguinte.'; end if;
  return new;
end $$;
create trigger trg_nivel_eng before update of status on compras for each row execute function fn_nivel_engenheiro('status');
create trigger trg_nivel_eng before update of status on dgp for each row execute function fn_nivel_engenheiro('status');
create trigger trg_nivel_eng before update of status on terc_medicoes for each row execute function fn_nivel_engenheiro('status');
create trigger trg_nivel_eng before update of status on equip_medicoes for each row execute function fn_nivel_engenheiro('status');
create trigger trg_nivel_eng before update of aprovacao on lancamentos_custo for each row execute function fn_nivel_engenheiro('aprovacao');

-- 4. usuário ligado ao cadastro de funcionário; opção de tirar o acesso quando o funcionário é desligado
alter table perfis add column colaborador_id uuid references colaboradores(id) on delete set null;
create function fn_usuario_desligado() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.situacao = 'desligado' and old.situacao is distinct from 'desligado' and regra_b('bloquear_usuario_no_desligamento', false) then
    update perfis set perfil = 'pendente' where colaborador_id = new.id and perfil <> 'diretor';
  end if;
  return new;
end $$;
create trigger trg_usuario_desligado after update of situacao on colaboradores for each row execute function fn_usuario_desligado();

-- 5. imposto do planejamento: digitado no plano (padrão) ou sempre o percentual do módulo de impostos
create function fn_plano_imposto() returns trigger language plpgsql security definer set search_path = public as $$
declare v numeric;
begin
  if regra_t('plano_imposto_modo', 'plano', new.obra_id) = 'modulo' and new.status = 'rascunho'
     and exists (select 1 from imp_municipios m where m.obra_id = new.obra_id and m.vigencia_ini <= make_date(new.ano, 1, 1)) then
    v := imposto_pct(new.obra_id, make_date(new.ano, 1, 1));
    if v is not null then new.imposto_pct := v; end if;
  end if;
  return new;
end $$;
create trigger trg_imposto before insert or update on planejamentos for each row execute function fn_plano_imposto();

-- 6. liberação de frente pela topografia: sem controle (padrão), só aviso, ou bloqueia a produção sem liberação
create table frente_liberacoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  servico text not null references servicos(codigo),
  frente text,
  estaca_ini numeric, estaca_fim numeric,
  data date not null default current_date,
  obs text,
  liberado_por text default meu_nome(), em timestamptz not null default now()
);
alter table frente_liberacoes enable row level security;
revoke all on frente_liberacoes from anon, public; grant select, insert, update, delete on frente_liberacoes to authenticated;
create policy sel on frente_liberacoes for select to authenticated using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy esc on frente_liberacoes for all to authenticated using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on frente_liberacoes for each row execute function fn_audit();
create trigger trg_excl_motivo before delete on frente_liberacoes for each row execute function fn_exclusao_motivo();
create function frente_liberada(p_obra uuid, p_servico text, p_frente text, p_data date) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from frente_liberacoes l where l.obra_id = p_obra and l.servico = p_servico and l.data <= p_data
                 and (l.frente is null or trim(l.frente) = '' or lower(trim(l.frente)) = lower(trim(coalesce(p_frente, '')))))
$$;
create function fn_producao_topografia() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if regra_t('topografia_modo', 'nenhum', new.obra_id) = 'bloqueia' and not frente_liberada(new.obra_id, new.servico, new.frente, new.data) then
    raise exception 'A topografia ainda não liberou esta frente para o serviço % em %. Registre a liberação em Produção antes de lançar.', new.servico, to_char(new.data, 'DD/MM/YYYY'); end if;
  return new;
end $$;
create trigger trg_topografia before insert or update of servico, frente, data on producao for each row execute function fn_producao_topografia();

-- 7. desconto por parada mecânica na locação: franquia de horas e percentual por equipamento (em branco = digitado na medição, como hoje)
alter table equipamentos add column parada_franquia_h numeric check (parada_franquia_h >= 0), add column parada_desconto_pct numeric check (parada_desconto_pct between 0 and 100);
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'select e.id, e.codigo, e.valor_unidade, e.locacao_ini, e.locacao_fim, sum(l.valor) bruto,', 'select e.id, e.codigo, e.valor_unidade, e.locacao_ini, e.locacao_fim, e.valor, e.parada_franquia_h, e.parada_desconto_pct, sum(l.valor) bruto,');
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'insert into equip_medicoes (obra_id, equipamento_id, competencia, ini, fim, dias_obra, horas, horas_paradas, bruto, desc_proporcional, chk_entrada, chk_saida)
    values (p_obra, r.id, c_ini, d1, d2, dias, r.h, r.hp, r.bruto, v_prop, ce, cs)',
  'insert into equip_medicoes (obra_id, equipamento_id, competencia, ini, fim, dias_obra, horas, horas_paradas, bruto, desc_proporcional, chk_entrada, chk_saida, desc_paradas, obs)
    values (p_obra, r.id, c_ini, d1, d2, dias, r.h, r.hp, r.bruto, v_prop, ce, cs,
            case when r.parada_franquia_h is not null then least(round(greatest(r.hp - r.parada_franquia_h, 0) * r.valor / case r.valor_unidade when ''hora'' then 1 when ''dia'' then 8 else 220 end * coalesce(r.parada_desconto_pct, 100) / 100, 2), greatest(r.bruto - v_prop, 0)) else 0 end,
            case when r.parada_franquia_h is not null and r.hp > r.parada_franquia_h then ''Desconto por parada mecânica: '' || (r.hp - r.parada_franquia_h) || '' h além da franquia de '' || r.parada_franquia_h || '' h, a '' || coalesce(r.parada_desconto_pct, 100) || ''% do valor da hora.'' end)');

-- 8. ponto: tipos de dia restritos a perfis; elegibilidade e teto de refeições
create function fn_ponto_regras() returns trigger language plpgsql security definer set search_path = public as $$
declare perfis text[]; eleg text[]; mx int; n int; t text;
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'INSERT' or new.tipo is distinct from old.tipo then
    perfis := array(select jsonb_array_elements_text(regra('ponto_tipos_restritos', new.obra_id) -> new.tipo));
    if coalesce(array_length(perfis, 1), 0) > 0 and not (meu_perfil()::text = any(perfis)) then
      raise exception 'O tipo de dia "%" só pode ser lançado por: %.', new.tipo, array_to_string(perfis, ', '); end if;
  end if;
  if new.cafe or new.almoco or new.lanche or new.jantar then
    select c.tipo into t from colaboradores c where c.id = new.colaborador_id;
    eleg := array(select jsonb_array_elements_text(regra('alim_elegibilidade', new.obra_id) -> t));
    if regra('alim_elegibilidade', new.obra_id) ? t and ((new.cafe and not 'cafe' = any(eleg)) or (new.almoco and not 'almoco' = any(eleg)) or (new.lanche and not 'lanche' = any(eleg)) or (new.jantar and not 'jantar' = any(eleg))) then
      raise exception 'Pela regra de alimentação, o pessoal % tem direito a: %.', t, case when coalesce(array_length(eleg, 1), 0) = 0 then 'nenhuma refeição' else array_to_string(eleg, ', ') end; end if;
    mx := (regra('alim_max_refeicoes_dia', new.obra_id) #>> '{}')::int; n := new.cafe::int + new.almoco::int + new.lanche::int + new.jantar::int;
    if mx is not null and n > mx then raise exception 'Pela regra de alimentação, o máximo é de % refeição(ões) por colaborador por dia.', mx; end if;
  end if;
  return new;
end $$;
create trigger trg_regras before insert or update on ponto_dias for each row execute function fn_ponto_regras();

-- 9. checklist admissional: quem pode marcar "não se aplica" (padrão: ADM, DP e diretor)
create function fn_admissao_na() returns trigger language plpgsql security definer set search_path = public as $$
declare perfis text[] := coalesce(regra_lista('admissao_na_perfis'), array['adm','dp','diretor']);
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if new.nao_aplica and (tg_op = 'INSERT' or not old.nao_aplica) and not (meu_perfil()::text = any(perfis)) then
    raise exception 'Marcar "não se aplica" no checklist admissional é permitido a: %.', array_to_string(perfis, ', '); end if;
  return new;
end $$;
create trigger trg_na before insert or update on admissao_docs for each row execute function fn_admissao_na();

-- 10. custo da compra desde o lançamento (opção): a compra em rascunho entra como custo pendente
do $$
declare d text := pg_get_viewdef('v_custos'::regclass);
begin
  if position('WHERE (c.status <> ALL (ARRAY[''rascunho''::text, ''cancelada''::text]))' in d) = 0 then raise exception 'filtro de compras não encontrado em v_custos'; end if;
  d := replace(d, 'WHERE (c.status <> ALL (ARRAY[''rascunho''::text, ''cancelada''::text]))', 'WHERE (c.status <> ''cancelada''::text) AND (c.status <> ''rascunho''::text OR regra_b(''custo_compra_desde_lancamento''::text, false, c.obra_id))');
  d := replace(d, '(c.status = ANY (ARRAY[''aguardando_engenheiro''::text, ''aguardando_diretor''::text, ''devolvida''::text])) AS pendente', '(c.status = ANY (ARRAY[''rascunho''::text, ''aguardando_engenheiro''::text, ''aguardando_diretor''::text, ''devolvida''::text])) AS pendente');
  execute 'create or replace view v_custos with (security_invoker = true) as ' || d;
end $$;

revoke execute on function fn_regras_guard(), fn_nivel_engenheiro(), fn_usuario_desligado(), fn_plano_imposto(), fn_producao_topografia(), fn_ponto_regras(), fn_admissao_na(), frente_liberada(uuid, text, text, date) from public, anon;
grant execute on function frente_liberada(uuid, text, text, date) to authenticated;
