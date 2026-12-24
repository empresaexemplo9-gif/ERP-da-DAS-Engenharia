-- Seção 13 do documento de funcionalidades (etapas seguintes): lançamento em campo sem internet, com envio quando a
-- conexão volta, e integrações com sistemas de abastecimento e de balança.
-- O que chega de fora nunca vira lançamento sozinho por padrão: cai numa caixa de entrada para conferência.

-- 1. Lançamento sem internet
-- O aparelho cria o lançamento com identificador próprio; reenviar o mesmo lançamento não duplica.
-- Aqui fica registrado quando ele foi digitado no aparelho e quando chegou ao sistema.
create table sinc_envios (
  id uuid primary key,                                  -- o mesmo id do lançamento criado no aparelho
  obra_id uuid not null references obras(id),
  tipo text not null check (tipo in ('ficha', 'requisicao', 'abastecimento')),
  ref_tabela text not null,
  digitado_em timestamptz not null,
  recebido_em timestamptz not null default now(),
  aparelho text,
  user_id uuid default auth.uid(),
  por text
);
create index on sinc_envios (obra_id, recebido_em);
revoke all on sinc_envios from anon, authenticated;
grant select on sinc_envios to authenticated;
alter table sinc_envios enable row level security;
create policy sel on sinc_envios for select to authenticated
  using (acesso_obra(obra_id) and (user_id = (select auth.uid()) or meu_perfil()::text in ('diretor', 'engenheiro', 'controller')));

create or replace function sinc_registrar(p_id uuid, p_tipo text, p_digitado timestamptz, p_aparelho text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_obra uuid; v_tab text;
begin
  if auth.uid() is null then raise exception 'Entre no sistema.'; end if;
  if p_tipo = 'ficha' then select obra_id into v_obra from fichas where id = p_id; v_tab := 'fichas';
  elsif p_tipo = 'requisicao' then select obra_id into v_obra from requisicoes where id = p_id; v_tab := 'requisicoes';
  elsif p_tipo = 'abastecimento' then select obra_id into v_obra from equip_apontamentos where id = p_id; v_tab := 'equip_apontamentos';
  else raise exception 'Tipo de lançamento inválido.'; end if;
  if v_obra is null or not acesso_obra(v_obra) then raise exception 'Lançamento não encontrado.'; end if;
  insert into sinc_envios (id, obra_id, tipo, ref_tabela, digitado_em, aparelho, por)
  values (p_id, v_obra, p_tipo, v_tab, least(coalesce(p_digitado, now()), now()), nullif(left(trim(coalesce(p_aparelho, '')), 120), ''), meu_nome())
  on conflict (id) do nothing;
end $$;

-- o apontador continua restrito às fichas; ganha só o registro do envio feito sem internet
create or replace function fn_pre_requisicao() returns void language plpgsql stable security definer set search_path = public as $$
declare v_p text; v_c text;
begin
  if auth.uid() is null then return; end if;
  select perfil::text into v_p from perfis where user_id = auth.uid();
  if v_p is distinct from 'apontador' then return; end if;
  v_c := coalesce(current_setting('request.path', true), '');
  if v_c in ('/perfis', '/regras', '/notificacoes', '/fichas', '/ficha_linhas', '/leituras_ia', '/sinc_envios',
             '/rpc/meu_perfil', '/rpc/meu_nome', '/rpc/notif_ler', '/rpc/campo_contexto', '/rpc/campo_parametros', '/rpc/ficha_anexar', '/rpc/usina_tickets_dia',
             '/rpc/deposito_local', '/rpc/cubagem_em', '/rpc/excluir_com_motivo', '/rpc/leitura_ia_iniciar', '/rpc/leitura_ia_concluir', '/rpc/leitura_ia_aplicar', '/rpc/leitura_ia_descartar',
             '/rpc/sinc_registrar') then return; end if;
  raise exception 'O perfil apontador não tem acesso a esta informação.' using errcode = '42501';
end $$;

-- 2. Integrações: sistemas de abastecimento e de balança
-- Cada sistema externo recebe uma chave própria, por obra. Guardamos só o resumo (hash) da chave: ela aparece uma vez, na criação.
create table integracao_chaves (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id),
  nome text not null check (length(trim(nome)) > 0),
  tipos text[] not null default array['abastecimento', 'pesagem'] check (tipos <@ array['abastecimento', 'pesagem'] and cardinality(tipos) > 0),
  hash text not null unique,
  final text not null,                                  -- últimos caracteres, para reconhecer a chave na lista
  padroes jsonb not null default '{}' check (jsonb_typeof(padroes) = 'object'),
  ativa boolean not null default true,
  criada_por text,
  criada_em timestamptz not null default now(),
  revogada_por text,
  revogada_em timestamptz,
  ultimo_uso timestamptz,
  recebidos integer not null default 0
);
revoke all on integracao_chaves from anon, authenticated;
grant select (id, obra_id, nome, tipos, final, padroes, ativa, criada_por, criada_em, revogada_por, revogada_em, ultimo_uso, recebidos) on integracao_chaves to authenticated;
alter table integracao_chaves enable row level security;
create policy sel on integracao_chaves for select to authenticated using (acesso_obra(obra_id) and meu_perfil()::text in ('diretor', 'engenheiro'));
create trigger trg_audit after insert or update or delete on integracao_chaves for each row execute function fn_audit();

create table integracao_recebidos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id),
  tipo text not null check (tipo in ('abastecimento', 'pesagem')),
  origem text not null,                                 -- nome da chave ou do arquivo importado
  chave_id uuid references integracao_chaves(id),
  chave_externa text not null,                          -- identificação do registro no sistema de origem: reenviar não duplica
  dados jsonb not null,                                 -- já no formato do sistema (datas, números e pesos em t)
  bruto jsonb,                                          -- como chegou
  situacao text not null default 'pendente' check (situacao in ('pendente', 'lancado', 'ignorado')),
  ref_tabela text check (ref_tabela in ('equip_apontamentos', 'entradas_material', 'fichas')),
  ref_id uuid,
  mensagem text,
  automatico boolean not null default false,
  recebido_em timestamptz not null default now(),
  recebido_por text,
  tratado_por text,
  tratado_em timestamptz,
  unique (obra_id, tipo, chave_externa)
);
create index on integracao_recebidos (obra_id, situacao, recebido_em);

create or replace function integracao_pode(p_obra uuid, p_tipo text, p_escrever boolean default false) returns boolean language sql stable security definer set search_path = public as $$
  select acesso_obra(p_obra) and meu_perfil()::text = any (case
    when p_tipo = 'abastecimento' and p_escrever then array['diretor', 'engenheiro', 'adm_equip']
    when p_tipo = 'abastecimento' then array['diretor', 'engenheiro', 'controller', 'adm_equip']
    when p_tipo = 'pesagem' then array['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'] else array[]::text[] end) $$;

revoke all on integracao_recebidos from anon, authenticated;
grant select on integracao_recebidos to authenticated;
alter table integracao_recebidos enable row level security;
create policy sel on integracao_recebidos for select to authenticated using (integracao_pode(obra_id, tipo));
create trigger trg_audit after update or delete on integracao_recebidos for each row execute function fn_audit();

-- leitura tolerante do que os sistemas mandam: nomes de campo sem acento e sem maiúsculas, números com vírgula ou ponto, datas em dois formatos
create or replace function int_txt(t text) returns text language sql immutable as $$
  select regexp_replace(translate(lower(coalesce(t, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '[^a-z0-9]', '', 'g') $$;
create or replace function int_norm(j jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k.chave, k.value), '{}'::jsonb)
  from (select distinct on (1) trim(both '_' from regexp_replace(translate(lower(e.key), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '[^a-z0-9]+', '_', 'g')) chave, e.value
        from jsonb_each(case when jsonb_typeof(j) = 'object' then j else '{}'::jsonb end) e where jsonb_typeof(e.value) in ('string', 'number', 'boolean') order by 1, e.key) k
  where k.chave <> '' $$;
create or replace function int_pega(j jsonb, variadic chaves text[]) returns text language sql immutable as $$
  select left(nullif(trim(j ->> u.c), ''), 300) from unnest(chaves) with ordinality u(c, i) where nullif(trim(j ->> u.c), '') is not null order by u.i limit 1 $$;
create or replace function int_num(t text) returns numeric language plpgsql immutable as $$
declare s text := regexp_replace(coalesce(t, ''), '[^0-9,.\-]', '', 'g');
begin
  if s like '%,%' and s like '%.%' then
    if position(',' in reverse(s)) < position('.' in reverse(s)) then s := replace(replace(s, '.', ''), ',', '.'); else s := replace(s, ',', ''); end if;
  elsif s like '%,%' then s := replace(s, ',', '.'); end if;
  if s ~ '^-?[0-9]+(\.[0-9]+)?$' and length(s) <= 20 then return s::numeric; end if;
  return null;
end $$;
create or replace function int_data(t text) returns date language plpgsql immutable as $$
declare m text[];
begin
  m := regexp_match(coalesce(t, ''), '^\s*(\d{4})-(\d{2})-(\d{2})');
  if m is not null then return make_date(m[1]::int, m[2]::int, m[3]::int); end if;
  m := regexp_match(coalesce(t, ''), '^\s*(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})');
  if m is not null then return make_date(m[3]::int, m[2]::int, m[1]::int); end if;
  return null;
exception when others then return null;
end $$;
create or replace function int_hora(t text) returns text language sql immutable as $$
  select case when m is not null and m[1]::int < 24 and m[2]::int < 60 then lpad(m[1], 2, '0') || ':' || m[2] end
  from (select regexp_match(coalesce(t, ''), '(?:^|[^0-9])(\d{1,2}):(\d{2})')) x(m) $$;

-- um registro recebido → formato do sistema; devolve {"_erro": motivo} quando não dá para aproveitar
create or replace function integracao__normaliza(p_tipo text, p_item jsonb, p_padroes jsonb) returns jsonb language plpgsql immutable as $$
declare j jsonb := int_norm(p_item); v_data date; v_un text; v_b numeric; v_t numeric; v_l numeric; v_f numeric; v_x text; v_lit numeric;
begin
  if j = '{}'::jsonb then return jsonb_build_object('_erro', 'registro vazio ou fora do formato'); end if;
  v_data := int_data(int_pega(j, 'data', 'data_hora', 'datahora', 'data_abastecimento', 'data_pesagem', 'data_emissao', 'date'));
  if v_data is null then return jsonb_build_object('_erro', 'data ausente ou inválida (use AAAA-MM-DD ou DD/MM/AAAA)'); end if;
  if v_data > hoje_br() + 1 then return jsonb_build_object('_erro', 'data futura'); end if;
  if p_tipo = 'abastecimento' then
    v_x := int_pega(j, 'equipamento', 'prefixo', 'frota', 'codigo', 'placa', 'veiculo');
    if v_x is null then return jsonb_build_object('_erro', 'sem equipamento (código, prefixo ou placa)'); end if;
    v_lit := int_num(int_pega(j, 'litros', 'quantidade', 'volume', 'qtd', 'qtde'));
    if v_lit is null or v_lit <= 0 or v_lit > 100000 then return jsonb_build_object('_erro', 'litros ausentes ou inválidos'); end if;
    return jsonb_strip_nulls(jsonb_build_object('data', v_data, 'hora', int_hora(coalesce(int_pega(j, 'hora', 'horario'), int_pega(j, 'data_hora', 'datahora', 'data'))),
      'equipamento', v_x, 'litros', v_lit, 'medidor', int_num(int_pega(j, 'medidor', 'horimetro', 'odometro', 'hodometro', 'km')),
      'encerrante_ini', int_num(int_pega(j, 'encerrante_ini', 'encerrante_inicial')), 'encerrante_fim', int_num(int_pega(j, 'encerrante_fim', 'encerrante_final', 'encerrante')),
      'tanque', int_pega(j, 'tanque', 'bomba', 'deposito', 'comboio', 'posto'), 'responsavel', int_pega(j, 'responsavel', 'frentista', 'operador', 'motorista'),
      'produto', int_pega(j, 'produto', 'combustivel'), 'id_externo', int_pega(j, 'id', 'id_externo', 'cupom', 'transacao', 'numero')));
  elsif p_tipo = 'pesagem' then
    v_x := int_pega(j, 'ticket', 'numero_ticket', 'numero', 'pesagem', 'romaneio', 'id');
    if v_x is null then return jsonb_build_object('_erro', 'sem número do ticket'); end if;
    v_b := int_num(int_pega(j, 'bruto', 'peso_bruto')); v_t := int_num(int_pega(j, 'tara', 'peso_tara')); v_l := int_num(int_pega(j, 'liquido', 'peso_liquido', 'peso', 'quantidade'));
    if v_l is null and v_b is not null and v_t is not null then v_l := v_b - v_t; end if;
    if v_l is null or v_l <= 0 then return jsonb_build_object('_erro', 'peso líquido ausente ou inválido (envie líquido, ou bruto e tara)'); end if;
    -- unidade informada no registro ou na chave; sem ela, carga acima de 500 só pode estar em kg
    v_un := lower(coalesce(int_pega(j, 'unidade', 'un', 'unidade_peso'), p_padroes ->> 'unidade', case when v_l > 500 then 'kg' else 't' end));
    v_f := case when v_un in ('kg', 'quilo', 'quilos', 'kilo') then 0.001 else 1 end;
    return jsonb_strip_nulls(jsonb_build_object('data', v_data, 'hora', int_hora(coalesce(int_pega(j, 'hora', 'horario', 'hora_saida'), int_pega(j, 'data_hora', 'datahora', 'data'))),
      'ticket', v_x, 'placa', nullif(upper(regexp_replace(coalesce(int_pega(j, 'placa', 'veiculo'), ''), '[^A-Za-z0-9]', '', 'g')), ''),
      'bruto', round(v_b * v_f, 3), 'tara', round(v_t * v_f, 3), 'liquido', round(v_l * v_f, 3),
      'material', int_pega(j, 'material', 'produto', 'insumo'), 'fornecedor', int_pega(j, 'fornecedor', 'emitente', 'cliente', 'razao', 'razao_social'),
      'cnpj', nullif(regexp_replace(coalesce(int_pega(j, 'cnpj', 'cpf_cnpj', 'documento'), ''), '\D', '', 'g'), ''),
      'motorista', int_pega(j, 'motorista', 'condutor'), 'transportador', int_pega(j, 'transportador', 'transportadora'),
      'sentido', case when int_txt(coalesce(int_pega(j, 'sentido', 'operacao', 'destino'), p_padroes ->> 'destino', '')) ~ '^(saida|usina|expedicao|s$)' then 'saida' else 'entrada' end));
  end if;
  return jsonb_build_object('_erro', 'tipo inválido');
end $$;

-- o que o sistema consegue ligar sozinho aos cadastros; o resto a pessoa escolhe na conferência
create or replace function integracao__sugestao(r integracao_recebidos) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p jsonb := '{}'; d jsonb := r.dados; e equipamentos; v_dep uuid; v_forn uuid; v_ins uuid; v_alerta text; v_serv text; v_dest text; v_x text; v_fech text;
begin
  if r.situacao = 'pendente' and mes_fechado(r.obra_id, int_data(d ->> 'data')) then v_fech := 'O mês deste registro está fechado: reabra o mês para lançar.'; end if;
  if r.chave_id is not null then select padroes into p from integracao_chaves where id = r.chave_id; end if;
  p := coalesce(p, '{}'::jsonb);
  if r.tipo = 'abastecimento' then
    v_x := upper(regexp_replace(d ->> 'equipamento', '[^A-Za-z0-9]', '', 'g'));
    select * into e from equipamentos q where (q.obra_id = r.obra_id or q.obra_id is null) and q.ativo
      and (upper(regexp_replace(q.codigo, '[^A-Za-z0-9]', '', 'g')) = v_x or upper(regexp_replace(coalesce(q.placa, ''), '[^A-Za-z0-9]', '', 'g')) = v_x)
      order by (q.obra_id is null), q.codigo limit 1;
    select t.id into v_dep from depositos t where t.obra_id = r.obra_id and t.ativo and t.insumo_id is not null and int_txt(t.nome) = int_txt(d ->> 'tanque') limit 1;
    if v_dep is null then select t.id into v_dep from depositos t where t.id = nullif(p ->> 'deposito_id', '')::uuid and t.obra_id = r.obra_id and t.ativo and t.insumo_id is not null; end if;
    if v_dep is null and (select count(*) from depositos t where t.obra_id = r.obra_id and t.ativo and t.insumo_id is not null) = 1 then
      select t.id into v_dep from depositos t where t.obra_id = r.obra_id and t.ativo and t.insumo_id is not null; end if;
    v_serv := coalesce(e.servico, nullif(p ->> 'servico', ''));
    if e.id is not null and exists (select 1 from equip_apontamentos a where a.obra_id = r.obra_id and a.equipamento_id = e.id and a.data = (d ->> 'data')::date and a.litros = (d ->> 'litros')::numeric
                                     and (r.ref_id is null or a.id <> r.ref_id)) then
      v_alerta := 'Já existe abastecimento deste equipamento com a mesma data e os mesmos litros.'; end if;
    return jsonb_strip_nulls(jsonb_build_object('equipamento_id', e.id, 'equipamento', case when e.id is not null then e.codigo || ' · ' || e.descricao end, 'servico', v_serv, 'deposito_id', v_dep,
      'origem', coalesce(nullif(p ->> 'origem', ''), case when v_dep is not null then 'tanque' else 'posto' end), 'alerta', coalesce(v_fech, v_alerta),
      'completo', e.id is not null and v_serv is not null and (v_dep is not null or coalesce(nullif(p ->> 'origem', ''), 'posto') = 'posto')));
  end if;
  v_dest := case when d ->> 'sentido' = 'saida' then 'usina' else 'entrada' end;
  v_serv := nullif(p ->> 'servico', '');
  if v_dest = 'usina' then
    if exists (select 1 from fichas f join ficha_linhas l on l.ficha_id = f.id where f.obra_id = r.obra_id and f.tipo = 'usina' and f.data = (d ->> 'data')::date and trim(l.dados ->> 'ticket') = d ->> 'ticket'
                 and (r.ref_id is null or f.id <> r.ref_id)) then
      v_alerta := 'Este ticket já está numa ficha de usina do mesmo dia.'; end if;
    return jsonb_strip_nulls(jsonb_build_object('destino', 'usina', 'servico', v_serv, 'alerta', coalesce(v_fech, v_alerta), 'completo', v_serv is not null));
  end if;
  select f.id into v_forn from fornecedores f where (d ->> 'cnpj' is not null and regexp_replace(coalesce(f.cnpj, ''), '\D', '', 'g') = d ->> 'cnpj')
    or (d ->> 'fornecedor' is not null and int_txt(f.razao) = int_txt(d ->> 'fornecedor')) order by (regexp_replace(coalesce(f.cnpj, ''), '\D', '', 'g') = d ->> 'cnpj') desc nulls last limit 1;
  if v_forn is null then select f.id into v_forn from fornecedores f where f.id = nullif(p ->> 'fornecedor_id', '')::uuid; end if;
  select i.id into v_ins from insumos i where d ->> 'material' is not null and (int_txt(i.codigo) = int_txt(d ->> 'material') or int_txt(i.descricao) = int_txt(d ->> 'material')) limit 1;
  if v_ins is null then select i.id into v_ins from insumos i where i.id = nullif(p ->> 'insumo_id', '')::uuid; end if;
  select t.id into v_dep from depositos t where t.id = nullif(p ->> 'deposito_id', '')::uuid and t.obra_id = r.obra_id and t.ativo;
  if exists (select 1 from entradas_material m where m.obra_id = r.obra_id and m.ticket = d ->> 'ticket' and (v_forn is null or m.fornecedor_id = v_forn) and (r.ref_id is null or m.id <> r.ref_id)) then
    v_alerta := 'Já existe entrada de material com este número de ticket.'; end if;
  return jsonb_strip_nulls(jsonb_build_object('destino', 'entrada', 'fornecedor_id', v_forn, 'insumo_id', v_ins, 'deposito_id', v_dep, 'servico', v_serv, 'alerta', coalesce(v_fech, v_alerta),
    'completo', v_forn is not null and v_ins is not null and v_dep is not null and v_serv is not null));
end $$;

-- cria o lançamento a partir do registro conferido. p_d traz o que a pessoa confirmou; o que ela não mexeu vem do registro recebido
create or replace function integracao__aplicar(r integracao_recebidos, p_d jsonb, p_por text, out o_tabela text, out o_id uuid) language plpgsql security definer set search_path = public as $$
declare d jsonb := r.dados || coalesce(p_d, '{}'::jsonb); e equipamentos; t depositos; v_orig text; v_serv text; v_dest text; v_ord int; v_obs text;
  v_data date := int_data(d ->> 'data');
begin
  if v_data is null or v_data > hoje_br() then raise exception 'Data inválida ou futura.'; end if;
  -- vale também para o que chega sem pessoa logada (lançamento sozinho), onde a trava de mês fechado das tabelas não age
  if mes_fechado(r.obra_id, v_data) then raise exception 'O mês de % está fechado: reabra o mês para lançar este registro.', to_char(v_data, 'MM/YYYY'); end if;
  v_obs := 'Recebido por integração: ' || r.origem;
  if r.tipo = 'abastecimento' then
    select * into e from equipamentos q where q.id = nullif(d ->> 'equipamento_id', '')::uuid and (q.obra_id = r.obra_id or q.obra_id is null);
    if e.id is null then raise exception 'Escolha o equipamento do cadastro.'; end if;
    v_serv := coalesce(nullif(d ->> 'servico', ''), e.servico);
    if v_serv is null or not exists (select 1 from servicos s where s.codigo = v_serv) then raise exception 'Informe o serviço do abastecimento.'; end if;
    v_orig := coalesce(nullif(d ->> 'origem', ''), 'tanque');
    if v_orig not in ('tanque', 'comboio', 'posto', 'cartao') then raise exception 'Origem do combustível inválida.'; end if;
    if v_orig in ('tanque', 'comboio') then
      select * into t from depositos q where q.id = nullif(d ->> 'deposito_id', '')::uuid and q.obra_id = r.obra_id and q.insumo_id is not null;
      if t.id is null then raise exception 'Informe de qual tanque saiu o combustível.'; end if;
    end if;
    if coalesce(int_num(d ->> 'litros'), 0) <= 0 then raise exception 'Litros inválidos.'; end if;
    insert into equip_apontamentos (obra_id, equipamento_id, data, servico, litros, medidor_abast, abast_origem, deposito_id, encerrante_ini, encerrante_fim, abast_hora, abast_resp, obs, horas_trab, horas_paradas)
    values (r.obra_id, e.id, v_data, v_serv, int_num(d ->> 'litros'), int_num(d ->> 'medidor'), v_orig, t.id,
            case when t.id is not null then int_num(d ->> 'encerrante_ini') end, case when t.id is not null then int_num(d ->> 'encerrante_fim') end,
            int_hora(d ->> 'hora'), nullif(left(coalesce(d ->> 'responsavel', ''), 120), ''), v_obs, 0, 0)
    returning id into o_id;
    o_tabela := 'equip_apontamentos'; return;
  end if;
  v_dest := coalesce(nullif(p_d ->> 'destino', ''), case when r.dados ->> 'sentido' = 'saida' then 'usina' else 'entrada' end);
  v_serv := nullif(d ->> 'servico', '');
  if v_serv is null or not exists (select 1 from servicos s where s.codigo = v_serv) then raise exception 'Informe o serviço.'; end if;
  if coalesce(int_num(d ->> 'liquido'), 0) <= 0 then raise exception 'Peso líquido inválido.'; end if;
  if v_dest = 'usina' then
    -- saída da usina: o ticket entra como linha da ficha de usina do dia (aberta, do mesmo serviço)
    select f.id into o_id from fichas f where f.obra_id = r.obra_id and f.tipo = 'usina' and f.data = v_data and f.servico = v_serv and not f.conferida order by f.criado_em limit 1;
    if exists (select 1 from fichas f join ficha_linhas l on l.ficha_id = f.id where f.obra_id = r.obra_id and f.tipo = 'usina' and f.data = v_data and trim(l.dados ->> 'ticket') = d ->> 'ticket') then
      raise exception 'O ticket % já está numa ficha de usina deste dia.', d ->> 'ticket'; end if;
    if o_id is null then
      insert into fichas (obra_id, tipo, data, servico, cabecalho, obs, criado_por) values (r.obra_id, 'usina', v_data, v_serv, '{}'::jsonb, 'Ficha aberta pela integração da balança (' || r.origem || ').', p_por) returning id into o_id;
    end if;
    select coalesce(max(ordem), 0) + 1 into v_ord from ficha_linhas where ficha_id = o_id;
    insert into ficha_linhas (ficha_id, ordem, dados) values (o_id, v_ord, jsonb_strip_nulls(jsonb_build_object('ticket', d ->> 'ticket', 'placa', d ->> 'placa', 'transportador', d ->> 'transportador',
      'motorista', d ->> 'motorista', 'faixa', nullif(d ->> 'faixa', ''), 'hora', int_hora(d ->> 'hora'),
      'bruto', coalesce(int_num(d ->> 'bruto'), int_num(d ->> 'liquido'))::text, 'tara', coalesce(case when int_num(d ->> 'bruto') is not null then int_num(d ->> 'tara') end, 0)::text)));
    o_tabela := 'fichas'; return;
  end if;
  if nullif(d ->> 'fornecedor_id', '') is null or nullif(d ->> 'insumo_id', '') is null or nullif(d ->> 'deposito_id', '') is null then raise exception 'Escolha o fornecedor, o material e o depósito da entrada.'; end if;
  if not exists (select 1 from depositos q where q.id = (d ->> 'deposito_id')::uuid and q.obra_id = r.obra_id) then raise exception 'O depósito não é desta obra.'; end if;
  insert into entradas_material (obra_id, data, ticket, fornecedor_id, insumo_id, quantidade, deposito_id, servico, placa, motorista, obs, por)
  values (r.obra_id, v_data, d ->> 'ticket', (d ->> 'fornecedor_id')::uuid, (d ->> 'insumo_id')::uuid, coalesce(int_num(d ->> 'quantidade'), int_num(d ->> 'liquido')), (d ->> 'deposito_id')::uuid, v_serv,
          nullif(d ->> 'placa', ''), nullif(d ->> 'motorista', ''), v_obs, p_por)
  returning id into o_id;
  o_tabela := 'entradas_material';
end $$;

-- grava na caixa de entrada o que chegou (pela chave ou por arquivo). Registro repetido é contado e descartado; registro inválido volta com o motivo.
create or replace function integracao__gravar(p_obra uuid, p_tipo text, p_itens jsonb, p_origem text, p_chave uuid, p_padroes jsonb, p_por text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_item jsonb; v_i int := 0; d jsonb; v_ext text; v_id uuid; v_ok int := 0; v_rep int := 0; v_auto int := 0; v_rec jsonb := '[]'; r integracao_recebidos; s jsonb; v_tab text; v_ref uuid;
  v_sozinho boolean := regra_sim('integracao_lancar_sozinho', p_obra, false);
begin
  if p_tipo not in ('abastecimento', 'pesagem') then raise exception 'Tipo inválido: use "abastecimento" ou "pesagem".'; end if;
  if jsonb_typeof(p_itens) <> 'array' then raise exception 'Envie os registros em uma lista ("itens").'; end if;
  if jsonb_array_length(p_itens) = 0 then raise exception 'A lista de registros veio vazia.'; end if;
  if jsonb_array_length(p_itens) > 500 then raise exception 'Envie no máximo 500 registros por vez.'; end if;
  for v_item in select * from jsonb_array_elements(p_itens) loop
    v_i := v_i + 1;
    if length(v_item::text) > 4000 then v_rec := v_rec || jsonb_build_object('linha', v_i, 'motivo', 'registro grande demais'); continue; end if;
    d := integracao__normaliza(p_tipo, v_item, coalesce(p_padroes, '{}'::jsonb));
    if d ? '_erro' then v_rec := v_rec || jsonb_build_object('linha', v_i, 'motivo', d ->> '_erro'); continue; end if;
    v_ext := case when p_tipo = 'pesagem' then (d ->> 'ticket') || '|' || (d ->> 'data')
                  else coalesce(d ->> 'id_externo', md5(concat_ws('|', d ->> 'data', d ->> 'hora', int_txt(d ->> 'equipamento'), d ->> 'litros'))) end;
    insert into integracao_recebidos (obra_id, tipo, origem, chave_id, chave_externa, dados, bruto, recebido_por)
    values (p_obra, p_tipo, left(p_origem, 120), p_chave, left(v_ext, 200), d, v_item, p_por)
    on conflict (obra_id, tipo, chave_externa) do nothing returning id into v_id;
    if v_id is null then v_rep := v_rep + 1; continue; end if;
    v_ok := v_ok + 1;
    -- regra "lançar sozinho o que chega completo": só o que casa com os cadastros e não levanta alerta
    if v_sozinho then
      select * into r from integracao_recebidos where id = v_id;
      s := integracao__sugestao(r);
      if (s ->> 'completo')::boolean and s ->> 'alerta' is null then
        begin
          select o_tabela, o_id into v_tab, v_ref from integracao__aplicar(r, s - 'completo' - 'alerta' - 'equipamento', coalesce(p_por, 'Integração'));
          update integracao_recebidos set situacao = 'lancado', ref_tabela = v_tab, ref_id = v_ref, automatico = true, tratado_por = 'Lançado sozinho (regra da empresa)', tratado_em = now() where id = v_id;
          v_auto := v_auto + 1;
        exception when others then
          update integracao_recebidos set mensagem = left('Não foi lançado sozinho: ' || sqlerrm, 300) where id = v_id;
        end;
      end if;
    end if;
  end loop;
  return jsonb_build_object('recebidos', v_ok, 'repetidos', v_rep, 'lancados_sozinhos', v_auto, 'recusados', v_rec);
end $$;

-- porta de entrada dos sistemas externos: quem chama só precisa da chave da integração
create or replace function integracao_receber(p_chave text, p_tipo text, p_itens jsonb, p_origem text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k integracao_chaves; v_hoje int; v_lim numeric; v jsonb;
begin
  if coalesce(length(p_chave), 0) < 20 or length(p_chave) > 200 then raise exception 'Chave de integração inválida.' using errcode = '28000'; end if;
  select * into k from integracao_chaves where hash = encode(sha256(convert_to(p_chave, 'UTF8')), 'hex');
  if k.id is null or not k.ativa then raise exception 'Chave de integração inválida ou revogada.' using errcode = '28000'; end if;
  if not (p_tipo = any (k.tipos)) then raise exception 'Esta chave não aceita registros de %.', p_tipo; end if;
  v_lim := regra_num('integracao_itens_dia', k.obra_id, 5000);
  select count(*) into v_hoje from integracao_recebidos where chave_id = k.id and (recebido_em at time zone 'America/Sao_Paulo')::date = hoje_br();
  if v_lim > 0 and v_hoje + jsonb_array_length(case when jsonb_typeof(p_itens) = 'array' then p_itens else '[]'::jsonb end) > v_lim then
    raise exception 'Limite de % registros por dia desta integração atingido. O limite fica nas regras da empresa.', v_lim; end if;
  v := integracao__gravar(k.obra_id, p_tipo, p_itens, k.nome, k.id, k.padroes, k.nome);
  update integracao_chaves set ultimo_uso = now(), recebidos = recebidos + (v ->> 'recebidos')::int where id = k.id;
  return v;
end $$;

-- o mesmo caminho para o arquivo exportado do sistema de abastecimento ou da balança, enviado por quem está logado
create or replace function integracao_importar(p_obra uuid, p_tipo text, p_itens jsonb, p_origem text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not integracao_pode(p_obra, p_tipo, true) then raise exception 'Seu perfil não pode importar registros de % nesta obra.', p_tipo; end if;
  return integracao__gravar(p_obra, p_tipo, p_itens, 'Arquivo: ' || coalesce(nullif(trim(p_origem), ''), 'sem nome'), null, '{}'::jsonb, meu_nome());
end $$;

create or replace function integracao_caixa(p_obra uuid, p_situacao text default 'pendente')
returns table(id uuid, tipo text, origem text, dados jsonb, situacao text, ref_tabela text, ref_id uuid, mensagem text, automatico boolean, recebido_em timestamptz, tratado_por text, tratado_em timestamptz, sugestao jsonb, pode_lancar boolean)
language sql stable security definer set search_path = public as $$
  select r.id, r.tipo, r.origem, r.dados, r.situacao, r.ref_tabela, r.ref_id, r.mensagem, r.automatico, r.recebido_em, r.tratado_por, r.tratado_em,
         case when r.situacao = 'pendente' then integracao__sugestao(r) else '{}'::jsonb end, integracao_pode(r.obra_id, r.tipo, true)
  from integracao_recebidos r
  where r.obra_id = p_obra and integracao_pode(r.obra_id, r.tipo) and (p_situacao is null or r.situacao = p_situacao)
  order by r.recebido_em desc, r.id limit 500 $$;

create or replace function integracao_lancar(p_id uuid, p_dados jsonb default '{}') returns uuid language plpgsql security definer set search_path = public as $$
declare r integracao_recebidos; v_tab text; v_ref uuid;
begin
  select * into r from integracao_recebidos where id = p_id for update;
  if r.id is null or not integracao_pode(r.obra_id, r.tipo, true) then raise exception 'Registro não encontrado.'; end if;
  if r.situacao <> 'pendente' then raise exception 'Este registro já foi tratado.'; end if;
  select o_tabela, o_id into v_tab, v_ref from integracao__aplicar(r, coalesce(p_dados, '{}'::jsonb), meu_nome());
  update integracao_recebidos set situacao = 'lancado', ref_tabela = v_tab, ref_id = v_ref, mensagem = null, tratado_por = meu_nome(), tratado_em = now() where id = p_id;
  return v_ref;
end $$;

create or replace function integracao_ignorar(p_id uuid, p_motivo text) returns void language plpgsql security definer set search_path = public as $$
declare r integracao_recebidos;
begin
  select * into r from integracao_recebidos where id = p_id for update;
  if r.id is null or not integracao_pode(r.obra_id, r.tipo, true) then raise exception 'Registro não encontrado.'; end if;
  if r.situacao <> 'pendente' then raise exception 'Este registro já foi tratado.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escreva por que o registro não será lançado.'; end if;
  update integracao_recebidos set situacao = 'ignorado', mensagem = left(trim(p_motivo), 300), tratado_por = meu_nome(), tratado_em = now() where id = p_id;
end $$;

-- volta para a conferência o que foi ignorado, ou o que foi lançado e depois teve o lançamento excluído
create or replace function integracao_reabrir(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare r integracao_recebidos; v_existe boolean;
begin
  select * into r from integracao_recebidos where id = p_id for update;
  if r.id is null or not integracao_pode(r.obra_id, r.tipo, true) then raise exception 'Registro não encontrado.'; end if;
  if r.situacao = 'pendente' then return; end if;
  if r.situacao = 'lancado' then
    v_existe := case r.ref_tabela when 'equip_apontamentos' then exists (select 1 from equip_apontamentos where id = r.ref_id)
                                  when 'entradas_material' then exists (select 1 from entradas_material where id = r.ref_id)
                                  else exists (select 1 from fichas f join ficha_linhas l on l.ficha_id = f.id where f.id = r.ref_id and trim(l.dados ->> 'ticket') = r.dados ->> 'ticket') end;
    if v_existe then raise exception 'O lançamento criado a partir deste registro ainda existe. Exclua-o na tela de origem antes de reabrir.'; end if;
  end if;
  update integracao_recebidos set situacao = 'pendente', ref_tabela = null, ref_id = null, mensagem = null, automatico = false, tratado_por = null, tratado_em = null where id = p_id;
end $$;

-- chaves: criar e revogar ficam com diretor e engenheiro. A chave só é mostrada na criação.
create or replace function integracao_chave_criar(p_obra uuid, p_nome text, p_tipos text[], p_padroes jsonb default '{}') returns text language plpgsql security definer set search_path = public as $$
declare v text := 'ear_' || replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
begin
  if not acesso_obra(p_obra) or meu_perfil()::text not in ('diretor', 'engenheiro') then raise exception 'Só o diretor ou o engenheiro cria chaves de integração.'; end if;
  if coalesce(trim(p_nome), '') = '' then raise exception 'Dê um nome à integração (por exemplo, o sistema de origem).'; end if;
  insert into integracao_chaves (obra_id, nome, tipos, hash, final, padroes, criada_por)
  values (p_obra, left(trim(p_nome), 80), p_tipos, encode(sha256(convert_to(v, 'UTF8')), 'hex'), right(v, 4), coalesce(p_padroes, '{}'::jsonb), meu_nome());
  return v;
end $$;
create or replace function integracao_chave_alterar(p_id uuid, p_padroes jsonb, p_ativa boolean default null) returns void language plpgsql security definer set search_path = public as $$
declare k integracao_chaves;
begin
  select * into k from integracao_chaves where id = p_id;
  if k.id is null or not acesso_obra(k.obra_id) or meu_perfil()::text not in ('diretor', 'engenheiro') then raise exception 'Chave não encontrada.'; end if;
  if k.revogada_em is not null then raise exception 'Chave revogada não volta a valer: crie outra.'; end if;
  update integracao_chaves set padroes = coalesce(p_padroes, padroes), ativa = coalesce(p_ativa, ativa),
         revogada_por = case when p_ativa = false then meu_nome() end, revogada_em = case when p_ativa = false then now() end where id = p_id;
end $$;

-- 3. Permissões
revoke all on function int_txt(text), int_norm(jsonb), int_pega(jsonb, text[]), int_num(text), int_data(text), int_hora(text), integracao__normaliza(text, jsonb, jsonb), integracao__sugestao(integracao_recebidos),
  integracao__aplicar(integracao_recebidos, jsonb, text), integracao__gravar(uuid, text, jsonb, text, uuid, jsonb, text) from public, anon, authenticated;
revoke all on function integracao_pode(uuid, text, boolean) from public, anon;
grant execute on function integracao_pode(uuid, text, boolean) to authenticated;
revoke all on function sinc_registrar(uuid, text, timestamptz, text), integracao_importar(uuid, text, jsonb, text), integracao_caixa(uuid, text), integracao_lancar(uuid, jsonb), integracao_ignorar(uuid, text),
  integracao_reabrir(uuid), integracao_chave_criar(uuid, text, text[], jsonb), integracao_chave_alterar(uuid, jsonb, boolean) from public, anon;
grant execute on function sinc_registrar(uuid, text, timestamptz, text), integracao_importar(uuid, text, jsonb, text), integracao_caixa(uuid, text), integracao_lancar(uuid, jsonb), integracao_ignorar(uuid, text),
  integracao_reabrir(uuid), integracao_chave_criar(uuid, text, text[], jsonb), integracao_chave_alterar(uuid, jsonb, boolean) to authenticated;
-- chamada pelo sistema externo, sem login: a chave da integração é a credencial
revoke all on function integracao_receber(text, text, jsonb, text) from public;
grant execute on function integracao_receber(text, text, jsonb, text) to anon, authenticated;

-- 4. "Hoje" é o dia no Brasil
-- Três funções usavam a data do servidor (UTC) como padrão quando a tela não informa a data: entre 21h e meia-noite
-- o padrão já era o dia seguinte e o próprio sistema recusava como data futura. O corpo das funções não muda.
do $$ declare f regprocedure; v text;
begin
  foreach f in array array['est_movimentar(text,uuid,uuid,numeric,text,uuid,date)', 'equip_mover(uuid,uuid,text,numeric,date,text)', 'adiantamento_lancar(uuid,date,numeric,date)']::regprocedure[] loop
    v := pg_get_functiondef(f);
    if v like '%p_data date DEFAULT CURRENT_DATE%' then execute replace(v, 'p_data date DEFAULT CURRENT_DATE', 'p_data date DEFAULT hoje_br()'); end if;
  end loop;
end $$;
