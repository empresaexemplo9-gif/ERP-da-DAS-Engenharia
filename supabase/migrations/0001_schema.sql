-- ERP DAS Engenharia · esquema base
-- Chave de todo valor: obra + mês de competência + serviço + CC.

create type perfil_t as enum ('pendente','diretor','engenheiro','controller','adm','adm_equip','financeiro','dp');

-- ---------------------------------------------------------------- usuários
create table perfis (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nome text not null default '',
  email text,
  perfil perfil_t not null default 'pendente',
  criado_em timestamptz not null default now()
);

create table obras (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique,
  nome text not null,
  rodovia text, trecho text, extensao_km numeric,
  municipio text, cliente text, contrato text,
  data_inicio date, prazo_dias int,
  tipo text not null default 'obra' check (tipo in ('obra','projeto')),
  regime text,
  iss_pct numeric not null default 0,
  desagio_pct numeric not null default 0,
  desvio_pct numeric not null default 5,
  desvio_valor numeric not null default 1000,
  situacao text not null default 'ativa' check (situacao in ('ativa','paralisada','encerrada'))
);

create table usuario_obras (
  user_id uuid not null references perfis(user_id) on delete cascade,
  obra_id uuid not null references obras(id) on delete cascade,
  primary key (user_id, obra_id)
);

-- ---------------------------------------------------------------- helpers
create function meu_perfil() returns perfil_t
language sql stable security definer set search_path = public as $$
  select coalesce((select perfil from perfis where user_id = auth.uid()), 'pendente'::perfil_t)
$$;

create function meu_nome() returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select nullif(nome,'') from perfis where user_id = auth.uid()),
                  (select email from perfis where user_id = auth.uid()))
$$;

create function acesso_obra(o uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select meu_perfil() in ('diretor','financeiro')
      or exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o)
$$;

create function eh(variadic p perfil_t[]) returns boolean
language sql stable security definer set search_path = public as $$
  select meu_perfil() = any(p)
$$;

-- dentro de uma RPC autorizada?
create function em_rpc() returns boolean language sql stable as $$
  select coalesce(current_setting('app.rpc', true), '') = '1'
$$;

-- o primeiro usuário cadastrado vira diretor; os demais ficam pendentes até o diretor liberar
create function fn_novo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform pg_advisory_xact_lock(4711);
  insert into perfis (user_id, email, nome, perfil)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'nome',''),
          case when exists (select 1 from perfis where perfil = 'diretor') then 'pendente'::perfil_t else 'diretor'::perfil_t end);
  return new;
end $$;
create trigger trg_novo_usuario after insert on auth.users
for each row execute function fn_novo_usuario();

-- ---------------------------------------------------------------- cadastros
create table servicos (
  codigo text primary key,
  nome text not null,
  ordem int not null default 0,
  ativo boolean not null default true
);

create table gcc (nome text primary key, ordem int not null default 0);

create table centros_custo (
  codigo text primary key,
  ordem int not null unique,
  nome text not null,
  tipo text not null check (tipo in ('indireto','direto')),
  gcc text references gcc(nome) on update cascade
);

create table insumos (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique,
  descricao text not null,
  unidade text not null,
  cc text references centros_custo(codigo),
  estoque boolean not null default false
);

create table fornecedores (
  id uuid primary key default gen_random_uuid(),
  razao text not null,
  cnpj text,
  tipo text,
  prazo_dias int
);

create table funcoes (
  id uuid primary key default gen_random_uuid(),
  nome text not null unique,
  salario_ref numeric,
  tipo text not null default 'direto' check (tipo in ('direto','indireto'))
);

create table equipamentos (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique,
  placa text,
  descricao text not null,
  tipo text,
  propriedade text not null default 'proprio' check (propriedade in ('proprio','alugado')),
  locador text,
  email_dono text,
  valor numeric not null default 0,
  valor_unidade text not null default 'hora' check (valor_unidade in ('hora','dia','mes')),
  garantia_horas numeric not null default 0,
  medidor text not null default 'horimetro' check (medidor in ('horimetro','odometro')),
  consumo_padrao numeric,
  obra_id uuid references obras(id),
  servico text references servicos(codigo),
  cc text not null default 'CC0033' references centros_custo(codigo),
  ativo boolean not null default true
);

-- ---------------------------------------------------------------- contrato
create table contrato_itens (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  codigo text not null,
  descricao text not null,
  unidade text not null,
  preco_unit numeric not null default 0,
  grupo_reajuste text,
  servico text not null references servicos(codigo),
  unique (obra_id, codigo)
);

create table contrato_revisoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  numero int not null,
  nome text not null,
  data_aprovacao date,
  unique (obra_id, numero)
);

create table contrato_qtd (
  revisao_id uuid not null references contrato_revisoes(id) on delete cascade,
  item_id uuid not null references contrato_itens(id) on delete cascade,
  quantidade numeric not null default 0,
  primary key (revisao_id, item_id)
);

-- ---------------------------------------------------------------- planejamento
create table planejamentos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  ano int not null,
  versao int not null default 1,
  nome text not null default 'Proposta inicial',
  status text not null default 'rascunho' check (status in ('rascunho','enviado','aprovado')),
  fator_dias numeric not null default 1.25 check (fator_dias >= 1),
  adm_central_pct numeric not null default 3.5,
  imposto_pct numeric not null default 0,
  obs text,
  criado_por uuid default auth.uid(),
  criado_em timestamptz not null default now(),
  aprovado_por text,
  aprovado_em timestamptz,
  unique (obra_id, ano, versao)
);
create unique index planejamento_aprovado_unico on planejamentos (obra_id, ano) where status = 'aprovado';

create table plan_servicos (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references planejamentos(id) on delete cascade,
  servico text not null references servicos(codigo),
  unidade text not null default 'un',
  quantidade numeric not null default 0,
  producao_dia numeric not null default 0,
  faturamento numeric not null default 0,
  unique (plan_id, servico)
);

-- cada recurso guarda o custo de um dia / de uma unidade / de um mês (seção 4.3)
create table plan_recursos (
  id uuid primary key default gen_random_uuid(),
  plan_servico_id uuid not null references plan_servicos(id) on delete cascade,
  cc text not null references centros_custo(codigo),
  tipo text not null default 'outro' check (tipo in ('equipamento','mao_de_obra','material','terceiro','indireto','outro')),
  descricao text not null,
  base text not null default 'dia' check (base in ('dia','unidade','mes')),
  quantidade numeric not null default 1,
  coef numeric not null default 1,
  preco numeric not null default 0,
  meses numeric not null default 1
);

create table plan_dist (
  plan_servico_id uuid not null references plan_servicos(id) on delete cascade,
  mes int not null check (mes between 1 and 12),
  pct_custo numeric not null default 0,
  pct_fat numeric not null default 0,
  primary key (plan_servico_id, mes)
);

-- ---------------------------------------------------------------- produção
create table producao (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  servico text not null references servicos(codigo),
  item_id uuid references contrato_itens(id),
  frente text, lado text,
  estaca_ini numeric, estaca_fim numeric, largura numeric, espessura numeric,
  quantidade numeric not null,
  unidade text not null default 'un',
  mes_previsto_medicao date,
  obs text,
  conferido boolean not null default false,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index on producao (obra_id, data);

-- ---------------------------------------------------------------- equipamentos
create table equip_apontamentos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  equipamento_id uuid not null references equipamentos(id),
  data date not null,
  servico text not null references servicos(codigo),
  medidor_ini numeric, medidor_fim numeric,
  horas_trab numeric not null default 0,
  horas_paradas numeric not null default 0,
  motivo_parada text,
  litros numeric not null default 0,
  obs text,
  created_by uuid default auth.uid(),
  check (medidor_fim is null or medidor_ini is null or medidor_fim >= medidor_ini)
);
create index on equip_apontamentos (obra_id, data);

-- ---------------------------------------------------------------- medição do cliente
create table medicoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  status text not null default 'previa' check (status in ('previa','aprovada')),
  nf_numero text, nf_data date, obs text,
  created_by uuid default auth.uid(),
  aprovado_por text, aprovado_em timestamptz,
  unique (obra_id, competencia)
);

create table medicao_itens (
  medicao_id uuid not null references medicoes(id) on delete cascade,
  item_id uuid not null references contrato_itens(id),
  quantidade numeric not null default 0,
  primary key (medicao_id, item_id)
);

-- ---------------------------------------------------------------- compras
create table compras (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid not null references fornecedores(id),
  tipo_doc text not null default 'NF-e',
  numero text not null,
  serie text,
  data_emissao date not null,
  status text not null default 'rascunho' check (status in
    ('rascunho','aguardando_engenheiro','aguardando_diretor','devolvida','aprovada','programada','paga','cancelada')),
  obs text not null,
  anexo_path text,
  motivo text,
  created_by uuid default auth.uid(),
  criado_por_nome text default meu_nome(),
  created_at timestamptz not null default now()
);
create index on compras (obra_id, data_emissao);

create table compra_itens (
  id uuid primary key default gen_random_uuid(),
  compra_id uuid not null references compras(id) on delete cascade,
  insumo_id uuid references insumos(id),
  descricao text not null,
  quantidade numeric not null default 1,
  unidade text not null default 'un',
  valor_unit numeric not null default 0,
  valor_total numeric generated always as (round(quantidade * valor_unit, 2)) stored,
  servico text not null references servicos(codigo),
  cc text not null references centros_custo(codigo)
);

create table compra_parcelas (
  id uuid primary key default gen_random_uuid(),
  compra_id uuid not null references compras(id) on delete cascade,
  numero int not null default 1,
  vencimento date not null,
  valor numeric not null,
  pago_em date,
  banco text
);

create table compra_eventos (
  id bigint generated always as identity primary key,
  compra_id uuid not null references compras(id) on delete cascade,
  de text, para text not null,
  usuario uuid, usuario_nome text,
  em timestamptz not null default now(),
  motivo text
);

-- ---------------------------------------------------------------- outros custos (folha, equipamento, terceiros, ajustes)
create table lancamentos_custo (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  servico text not null references servicos(codigo),
  cc text not null references centros_custo(codigo),
  origem text not null check (origem in ('folha','equipamento','terceiro','caixa','ajuste')),
  descricao text not null,
  quantidade numeric,
  valor_unit numeric,
  valor numeric not null,
  ref text,
  cancelado boolean not null default false,
  created_by uuid default auth.uid(),
  criado_por_nome text default meu_nome(),
  created_at timestamptz not null default now()
);
create index on lancamentos_custo (obra_id, data);

-- ---------------------------------------------------------------- fechamento
create table fechamentos (
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  status text not null default 'fechado' check (status in ('fechado','reaberto')),
  fechado_por text, fechado_em timestamptz,
  reaberto_por text, reaberto_em timestamptz, motivo_reabertura text,
  snapshot jsonb,
  primary key (obra_id, competencia)
);

create table justificativas (
  id bigint generated always as identity primary key,
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null,
  servico text not null,
  cc text not null,
  texto text not null check (length(trim(texto)) > 0),
  usuario uuid default auth.uid(),
  usuario_nome text default meu_nome(),
  em timestamptz not null default now()
);

-- ---------------------------------------------------------------- projeção
create table projecoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  ano int not null,
  numero int not null,
  status text not null default 'rascunho' check (status in ('rascunho','salva')),
  consideracoes text, ganhos text, perdas text,
  criado_por text default meu_nome(),
  criado_em timestamptz not null default now(),
  salvo_em timestamptz,
  unique (obra_id, ano, numero)
);

create table projecao_meses (
  projecao_id uuid not null references projecoes(id) on delete cascade,
  mes int not null check (mes between 1 and 12),
  custo numeric not null default 0,
  faturamento numeric not null default 0,
  realizado boolean not null default false,
  primary key (projecao_id, mes)
);

-- ---------------------------------------------------------------- auditoria
create table auditoria (
  id bigint generated always as identity primary key,
  tabela text not null,
  registro_id text,
  obra_id uuid,
  acao text not null,
  usuario uuid,
  usuario_nome text,
  em timestamptz not null default now(),
  antes jsonb,
  depois jsonb,
  motivo text
);
create index on auditoria (obra_id, em desc);
