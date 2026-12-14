-- ERP DAS Engenharia · M5 Departamento pessoal: admissão, ponto, folha e DGP

create function acesso_pessoal(o uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select meu_perfil() in ('diretor','dp') or exists (select 1 from usuario_obras where user_id = auth.uid() and obra_id = o)
$$;

-- ---------------------------------------------------------------- configuração do ponto por obra
create table ponto_config (
  obra_id uuid primary key references obras(id) on delete cascade,
  dia_inicio int not null default 26 check (dia_inicio between 1 and 28),   -- período 26 a 25; 1 = mês civil
  carga_util numeric not null default 8,
  carga_sabado numeric not null default 4,
  limite_he numeric not null default 2,          -- limite diário de HE em dia útil e sábado (CLT art. 59)
  limite_he_folga numeric,                       -- limite em domingo, feriado e folga trabalhada (vazio = sem limite)
  entrada_padrao time not null default '07:00',
  saida_padrao time not null default '16:00',
  intervalo_padrao int not null default 60
);
insert into ponto_config (obra_id) select id from obras;
create function fn_obra_ponto_config() returns trigger language plpgsql security definer set search_path = public as $$
begin insert into ponto_config (obra_id) values (new.id) on conflict do nothing; return new; end $$;
create trigger trg_ponto_config after insert on obras for each row execute function fn_obra_ponto_config();

create table feriados (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid references obras(id) on delete cascade,   -- nulo = nacional
  data date not null,
  nome text not null
);

create table equipes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  nome text not null,
  tipo text,
  encarregado text,
  tem_he boolean not null default true,
  ativo boolean not null default true,
  unique (obra_id, nome)
);

-- ---------------------------------------------------------------- colaboradores e admissão
create table colaboradores (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id),
  equipe_id uuid references equipes(id),
  chapa text,
  nome text not null,
  funcao_id uuid references funcoes(id),
  tipo text not null default 'direto' check (tipo in ('direto','indireto')),
  servico text not null references servicos(codigo),
  inicio_previsto date,
  admissao date,
  demissao date,
  alojado boolean not null default false,
  situacao text not null default 'em_levantamento'
    check (situacao in ('em_levantamento','enviada_dp','devolvida','ativo','desligado')),
  motivo text,
  esocial_recibo text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index colaborador_chapa on colaboradores (chapa) where chapa is not null;

-- dados pessoais e remuneração ficam em tabela própria, com acesso mais restrito (LGPD)
create table colaborador_privado (
  colaborador_id uuid primary key references colaboradores(id) on delete cascade,
  cpf text,
  salario numeric not null default 0,
  dependentes int not null default 0,
  banco text
);

create table admissao_docs (
  colaborador_id uuid not null references colaboradores(id) on delete cascade,
  doc smallint not null check (doc between 1 and 14),
  path text,
  nao_aplica boolean not null default false,
  primary key (colaborador_id, doc)
);

create function fn_colaborador_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if tg_op = 'INSERT' then
    if new.situacao <> 'em_levantamento' then raise exception 'A admissão nasce em levantamento.'; end if;
    return new;
  end if;
  if tg_op = 'DELETE' then
    if old.situacao not in ('em_levantamento','devolvida') then raise exception 'Colaborador já enviado ao DP não pode ser excluído.'; end if;
    return old;
  end if;
  if new.situacao is distinct from old.situacao or new.chapa is distinct from old.chapa
     or new.admissao is distinct from old.admissao or new.demissao is distinct from old.demissao then
    raise exception 'Situação, chapa e datas de admissão/demissão só mudam pelo fluxo do DP.'; end if;
  return new;
end $$;
create trigger trg_guard before insert or update or delete on colaboradores for each row execute function fn_colaborador_guard();

create function fn_doc_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  r := coalesce(new, old);
  if auth.uid() is null or em_rpc() then return r; end if;
  -- a obra só pode marcar "não se aplica" nos documentos condicionais (reservista, dependentes, CNH)
  if tg_op <> 'DELETE' and new.nao_aplica and r.doc not in (3, 9, 12) and meu_perfil() not in ('dp','diretor') then
    raise exception 'Só o DP pode marcar este documento como "não se aplica".'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on admissao_docs for each row execute function fn_doc_guard();

create function colaborador_transicao(p_id uuid, p_acao text, p_dados jsonb default '{}') returns text
language plpgsql security definer set search_path = public as $$
declare c colaboradores; p perfil_t := meu_perfil(); novo text; falta int;
begin
  select * into c from colaboradores where id = p_id for update;
  if not found or not acesso_pessoal(c.obra_id) then raise exception 'Colaborador não encontrado.'; end if;
  perform set_config('app.rpc', '1', true);
  if p_acao = 'enviar' and c.situacao in ('em_levantamento','devolvida') and p in ('adm','diretor','dp') then
    select count(*) into falta from generate_series(1, 14) d
      where not exists (select 1 from admissao_docs x where x.colaborador_id = p_id and x.doc = d and (x.path is not null or x.nao_aplica));
    if falta > 0 then raise exception 'Faltam % documento(s) do checklist admissional.', falta; end if;
    if coalesce((select salario from colaborador_privado where colaborador_id = p_id), 0) <= 0 then
      raise exception 'Informe o salário antes de enviar ao DP.'; end if;
    novo := 'enviada_dp';
    update colaboradores set situacao = novo, motivo = null where id = p_id;
  elsif p_acao = 'devolver' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    if coalesce(trim(p_dados->>'motivo'), '') = '' then raise exception 'Informe o motivo da devolução.'; end if;
    novo := 'devolvida';
    update colaboradores set situacao = novo, motivo = p_dados->>'motivo' where id = p_id;
  elsif p_acao = 'finalizar' and c.situacao = 'enviada_dp' and p in ('dp','diretor') then
    if coalesce(trim(p_dados->>'chapa'), '') = '' or (p_dados->>'admissao') is null then
      raise exception 'Informe a matrícula (chapa) e a data de admissão.'; end if;
    novo := 'ativo';
    update colaboradores set situacao = novo, chapa = trim(p_dados->>'chapa'), admissao = (p_dados->>'admissao')::date,
           esocial_recibo = nullif(trim(p_dados->>'recibo'), ''), motivo = null where id = p_id;
  elsif p_acao = 'desligar' and c.situacao = 'ativo' and p in ('dp','diretor') then
    if (p_dados->>'demissao') is null then raise exception 'Informe a data de demissão.'; end if;
    novo := 'desligado';
    update colaboradores set situacao = novo, demissao = (p_dados->>'demissao')::date, motivo = p_dados->>'motivo' where id = p_id;
  elsif p_acao = 'transferir' and c.situacao = 'ativo' and p in ('dp','diretor') then
    novo := 'ativo';
    update colaboradores set obra_id = (p_dados->>'obra_id')::uuid, equipe_id = null where id = p_id;
  else
    raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, c.situacao;
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

-- ---------------------------------------------------------------- período de apuração
create function ponto_periodo(p_obra uuid, p_comp date, out ini date, out fim date)
language sql stable security definer set search_path = public as $$
  select case when c.dia_inicio = 1 then date_trunc('month', p_comp)::date
              else (date_trunc('month', p_comp) - interval '1 month')::date + (c.dia_inicio - 1) end,
         case when c.dia_inicio = 1 then (date_trunc('month', p_comp) + interval '1 month - 1 day')::date
              else date_trunc('month', p_comp)::date + (c.dia_inicio - 2) end
  from ponto_config c where c.obra_id = p_obra
$$;

create function ponto_competencia(p_obra uuid, p_data date) returns date
language sql stable security definer set search_path = public as $$
  select case when c.dia_inicio > 1 and extract(day from p_data) >= c.dia_inicio
              then (date_trunc('month', p_data) + interval '1 month')::date
              else date_trunc('month', p_data)::date end
  from ponto_config c where c.obra_id = p_obra
$$;

create table ponto_periodos (
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  status text not null default 'aberto' check (status in ('aberto','enviado','aprovado','folha_fechada')),
  enviado_por text, enviado_em timestamptz,
  aprovado_por text, aprovado_em timestamptz,
  fechado_por text, fechado_em timestamptz,
  motivo text,
  primary key (obra_id, competencia)
);

create function ponto_travado(p_obra uuid, p_data date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from ponto_periodos where obra_id = p_obra
                 and competencia = ponto_competencia(p_obra, p_data) and status <> 'aberto')
$$;

-- ---------------------------------------------------------------- ponto diário
create table ponto_dias (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  colaborador_id uuid not null references colaboradores(id),
  data date not null,
  tipo text not null check (tipo in ('T','DT','F','A','AB','B','D','FE','P','VF','C')),
  entrada time, saida time,
  intervalo_min int not null default 60 check (intervalo_min >= 0),
  cafe boolean not null default false, almoco boolean not null default false,
  lanche boolean not null default false, jantar boolean not null default false,
  servico text references servicos(codigo),
  -- calculados pelo sistema; o ponto guarda sempre as horas reais
  horas_trab numeric not null default 0,
  he50 numeric not null default 0, he100 numeric not null default 0,
  he50_acima numeric not null default 0, he100_acima numeric not null default 0,
  banco_h numeric not null default 0,
  lancado_por text default meu_nome(),
  unique (colaborador_id, data)
);
create index on ponto_dias (obra_id, data);

create function fn_ponto_calc() returns trigger
language plpgsql security definer set search_path = public as $$
declare cfg ponto_config; col colaboradores; dow int; folga boolean; carga numeric; he numeric; lim numeric; tem_he boolean;
begin
  if auth.uid() is not null and not em_rpc() and ponto_travado(new.obra_id, new.data) then
    raise exception 'O ponto deste período já foi enviado para aprovação e está travado.'; end if;
  select * into cfg from ponto_config where obra_id = new.obra_id;
  select * into col from colaboradores where id = new.colaborador_id;
  if col.situacao not in ('ativo','desligado') then raise exception 'Colaborador ainda não está ativo: admissão não finalizada pelo DP.'; end if;
  if new.data < col.admissao or (col.demissao is not null and new.data > col.demissao) then
    raise exception 'Data fora do período de contrato do colaborador.'; end if;
  dow := extract(dow from new.data);
  folga := dow = 0 or exists (select 1 from feriados f where f.data = new.data and (f.obra_id is null or f.obra_id = new.obra_id));
  if new.tipo = 'D' and not folga and dow <> 6 then raise exception 'Em dia útil não se lança "D" (descanso).'; end if;
  carga := case when folga then 0 when dow = 6 then cfg.carga_sabado else cfg.carga_util end;
  new.servico := coalesce(new.servico, col.servico);
  new.horas_trab := 0; new.he50 := 0; new.he100 := 0; new.he50_acima := 0; new.he100_acima := 0; new.banco_h := 0;

  if new.tipo in ('T','DT') then
    if new.entrada is null or new.saida is null then raise exception 'Informe entrada e saída para dia trabalhado.'; end if;
    new.horas_trab := round((extract(epoch from (new.saida - new.entrada)) / 3600
                      + case when new.saida < new.entrada then 24 else 0 end - new.intervalo_min / 60.0)::numeric, 2);
    if new.horas_trab <= 0 then raise exception 'Horário inválido: as horas trabalhadas ficaram zeradas ou negativas.'; end if;
    select coalesce(e.tem_he, true) into tem_he from colaboradores c left join equipes e on e.id = c.equipe_id where c.id = new.colaborador_id;
    he := case when new.tipo = 'DT' or folga then new.horas_trab else greatest(new.horas_trab - carga, 0) end;
    if not tem_he then he := 0; end if;
    if new.tipo = 'DT' or folga then
      lim := cfg.limite_he_folga;
      new.he100 := he; new.he100_acima := case when lim is null then 0 else greatest(he - lim, 0) end;
    else
      new.he50 := he; new.he50_acima := greatest(he - cfg.limite_he, 0);
    end if;
  else
    new.entrada := null; new.saida := null;
    if new.tipo = 'B' then new.banco_h := -carga; end if;
  end if;
  return new;
end $$;
create trigger trg_calc before insert or update on ponto_dias for each row execute function fn_ponto_calc();

create function fn_ponto_del() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not em_rpc() and ponto_travado(old.obra_id, old.data) then
    raise exception 'O ponto deste período está travado.'; end if;
  return old;
end $$;
create trigger trg_del before delete on ponto_dias for each row execute function fn_ponto_del();

-- lançamentos complementares do mês: horas adicionais, reembolsos, gratificações, descontos
create table ponto_extras (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  colaborador_id uuid not null references colaboradores(id),
  competencia date not null check (extract(day from competencia) = 1),
  tipo text not null check (tipo in ('he50','he100','reembolso','gratificacao','desconto')),
  quantidade numeric,
  valor numeric,
  memoria text not null check (length(trim(memoria)) > 0),
  lancado_por text default meu_nome(),
  check ((tipo in ('he50','he100') and quantidade > 0) or (tipo not in ('he50','he100') and valor > 0))
);

create function fn_extra_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  r := coalesce(new, old);
  if auth.uid() is not null and not em_rpc() and exists (select 1 from ponto_periodos
     where obra_id = r.obra_id and competencia = r.competencia and status <> 'aberto') then
    raise exception 'O ponto deste período está travado.'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on ponto_extras for each row execute function fn_extra_guard();

-- dias sem lançamento no período (até hoje), por colaborador ativo
create function ponto_pendencias(p_obra uuid, p_comp date) returns table (colaborador_id uuid, nome text, faltam int)
language sql stable security definer set search_path = public as $$
  select c.id, c.nome, count(*)::int
  from colaboradores c, ponto_periodo(p_obra, p_comp) pr, generate_series(pr.ini, least(pr.fim, current_date), '1 day') d
  where c.obra_id = p_obra and c.situacao in ('ativo','desligado') and acesso_pessoal(p_obra)
    and d::date >= c.admissao and (c.demissao is null or d::date <= c.demissao)
    and not exists (select 1 from ponto_dias x where x.colaborador_id = c.id and x.data = d::date)
  group by c.id, c.nome
$$;

create function ponto_transicao(p_obra uuid, p_comp date, p_acao text, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare st text; p perfil_t := meu_perfil(); c date := date_trunc('month', p_comp)::date; n int;
begin
  if not acesso_pessoal(p_obra) then raise exception 'Sem acesso a esta obra.'; end if;
  select status into st from ponto_periodos where obra_id = p_obra and competencia = c for update;
  st := coalesce(st, 'aberto');
  if p_acao = 'enviar' and st = 'aberto' and p in ('adm','diretor','dp') then
    select coalesce(sum(faltam), 0) into n from ponto_pendencias(p_obra, c);
    if n > 0 then raise exception 'Há % dia(s) de colaborador sem lançamento no período. Confira o mapa do mês.', n; end if;
    insert into ponto_periodos (obra_id, competencia, status, enviado_por, enviado_em) values (p_obra, c, 'enviado', meu_nome(), now())
    on conflict (obra_id, competencia) do update set status = 'enviado', enviado_por = meu_nome(), enviado_em = now(), motivo = null;
    return 'enviado';
  elsif p_acao = 'aprovar' and st = 'enviado' and p in ('engenheiro','diretor') then
    update ponto_periodos set status = 'aprovado', aprovado_por = meu_nome(), aprovado_em = now() where obra_id = p_obra and competencia = c;
    return 'aprovado';
  elsif p_acao = 'devolver' and ((st = 'enviado' and p in ('engenheiro','diretor')) or (st = 'aprovado' and p in ('dp','diretor'))) then
    if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
    delete from folha_itens where obra_id = p_obra and competencia = c;
    update ponto_periodos set status = 'aberto', motivo = p_motivo, aprovado_por = null, aprovado_em = null where obra_id = p_obra and competencia = c;
    return 'aberto';
  end if;
  raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, st;
end $$;

-- ---------------------------------------------------------------- tabelas e parâmetros da folha (cadastráveis, por ano)
create table folha_parametros (
  ano int primary key,
  inss_patronal_pct numeric not null default 20,
  rat_pct numeric not null default 3,
  terceiros_pct numeric not null default 5.8,
  fgts_pct numeric not null default 8,
  prov_ferias_pct numeric not null default 11.11,
  prov_13_pct numeric not null default 8.33,
  deducao_dependente numeric not null default 0,
  exemplo boolean not null default true      -- true = valores de exemplo, ainda não conferidos pelo DP
);

create table folha_faixas (
  id uuid primary key default gen_random_uuid(),
  ano int not null references folha_parametros(ano) on delete cascade,
  tipo text not null check (tipo in ('inss','irrf')),
  ate numeric,                 -- limite superior da faixa (vazio = sem limite)
  aliquota numeric not null,
  deduzir numeric not null default 0
);

create table folha_itens (
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null,
  colaborador_id uuid not null references colaboradores(id),
  salario_base numeric not null, dias_pagos numeric not null, faltas int not null default 0,
  he50_h numeric not null default 0, he100_h numeric not null default 0, acima_h numeric not null default 0,
  v_salario numeric not null default 0, v_he50 numeric not null default 0, v_he100 numeric not null default 0,
  v_dsr numeric not null default 0, v_gratificacao numeric not null default 0, v_reembolso numeric not null default 0,
  bruto numeric not null default 0, inss numeric not null default 0, irrf numeric not null default 0,
  v_desconto numeric not null default 0, liquido numeric not null default 0,
  fgts numeric not null default 0, encargos numeric not null default 0, custo_total numeric not null default 0,
  exemplo boolean not null default false,
  primary key (obra_id, competencia, colaborador_id)
);

create function folha_inss(p_base numeric, p_ano int) returns numeric
language sql stable set search_path = public as $$
  select coalesce(round(sum(greatest(least(p_base, coalesce(f.ate, p_base)) - f.de, 0) * f.aliquota / 100), 2), 0)
  from (select ate, aliquota, coalesce(lag(ate) over (order by ate nulls last), 0) de
        from folha_faixas where ano = p_ano and tipo = 'inss') f
$$;

create function folha_irrf(p_base numeric, p_ano int) returns numeric
language sql stable set search_path = public as $$
  select coalesce((select greatest(round(p_base * aliquota / 100 - deduzir, 2), 0) from folha_faixas
                   where ano = p_ano and tipo = 'irrf' and (ate is null or p_base <= ate) order by ate nulls last limit 1), 0)
$$;

create function folha_calcular(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date; v_ano int := extract(year from p_comp); pr record; par folha_parametros;
        r record; uteis int; descansos int; hora numeric; base numeric; n int := 0; dias numeric; i folha_itens;
begin
  if meu_perfil() not in ('dp','diretor') then raise exception 'Só o DP ou o diretor calcula a folha.'; end if;
  if coalesce((select status from ponto_periodos where obra_id = p_obra and competencia = c), 'aberto') <> 'aprovado' then
    raise exception 'A folha só é calculada com o ponto do período aprovado pelo engenheiro (e ainda não fechada).'; end if;
  select * into par from folha_parametros where folha_parametros.ano = v_ano;
  if not found then raise exception 'Cadastre os parâmetros e as tabelas de INSS e IRRF de %.', v_ano; end if;
  select * into pr from ponto_periodo(p_obra, c);
  select count(*) filter (where not folga), count(*) filter (where folga) into uteis, descansos
  from (select extract(dow from d) = 0 or exists (select 1 from feriados f where f.data = d::date and (f.obra_id is null or f.obra_id = p_obra)) folga
        from generate_series(pr.ini, pr.fim, '1 day') d) x;
  delete from folha_itens where obra_id = p_obra and competencia = c;

  for r in
    select col.id, pv.salario, pv.dependentes, col.admissao, col.demissao,
           coalesce(sum(pd.he50), 0) he50, coalesce(sum(pd.he100), 0) he100,
           coalesce(sum(pd.he50_acima + pd.he100_acima), 0) acima,
           count(*) filter (where pd.tipo = 'F') faltas
    from colaboradores col
    join colaborador_privado pv on pv.colaborador_id = col.id
    left join ponto_dias pd on pd.colaborador_id = col.id and pd.data between pr.ini and pr.fim
    where col.obra_id = p_obra and col.situacao in ('ativo','desligado')
      and col.admissao <= pr.fim and (col.demissao is null or col.demissao >= pr.ini)
    group by col.id, pv.salario, pv.dependentes
  loop
    i := null;
    i.obra_id := p_obra; i.competencia := c; i.colaborador_id := r.id; i.salario_base := r.salario; i.faltas := r.faltas;
    -- mês comercial de 30 dias; proporcional quando a admissão ou a demissão cai dentro do período
    dias := case when r.admissao <= pr.ini and (r.demissao is null or r.demissao >= pr.fim) then 30
                 else least(30, least(coalesce(r.demissao, pr.fim), pr.fim) - greatest(r.admissao, pr.ini) + 1) end;
    i.dias_pagos := greatest(dias - r.faltas, 0);
    hora := r.salario / 220;
    i.he50_h := r.he50 + coalesce((select sum(quantidade) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'he50'), 0);
    i.he100_h := r.he100 + coalesce((select sum(quantidade) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'he100'), 0);
    i.acima_h := r.acima;
    i.v_salario := round(r.salario / 30 * i.dias_pagos, 2);
    i.v_he50 := round(i.he50_h * hora * 1.5, 2);       -- horas acima do limite são pagas como hora extra (padrão), com reflexos
    i.v_he100 := round(i.he100_h * hora * 2, 2);
    i.v_dsr := case when uteis > 0 then round((i.v_he50 + i.v_he100) / uteis * descansos, 2) else 0 end;
    i.v_gratificacao := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'gratificacao'), 0);
    i.v_reembolso := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'reembolso'), 0);
    i.v_desconto := coalesce((select sum(valor) from ponto_extras where colaborador_id = r.id and competencia = c and tipo = 'desconto'), 0);
    base := i.v_salario + i.v_he50 + i.v_he100 + i.v_dsr + i.v_gratificacao;
    i.bruto := base + i.v_reembolso;                    -- reembolso não é base de INSS, IRRF nem FGTS
    i.inss := folha_inss(base, v_ano);
    i.irrf := folha_irrf(base - i.inss - r.dependentes * par.deducao_dependente, v_ano);
    i.liquido := i.bruto - i.inss - i.irrf - i.v_desconto;
    i.fgts := round(base * par.fgts_pct / 100, 2);
    i.encargos := i.fgts + round(base * (par.inss_patronal_pct + par.rat_pct + par.terceiros_pct + par.prov_ferias_pct + par.prov_13_pct) / 100, 2);
    i.custo_total := i.bruto + i.encargos;
    i.exemplo := par.exemplo;
    insert into folha_itens values (i.*);
    n := n + 1;
  end loop;
  return n;
end $$;

-- fecha a folha: trava o período e gera o custo de pessoal por serviço e CC, rateado pelos dias de ponto
create function folha_fechar(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date; fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date;
        pr record; v_ref text := 'FOLHA ' || to_char(p_comp, 'MM/YYYY'); n int;
begin
  if meu_perfil() not in ('dp','diretor') then raise exception 'Só o DP ou o diretor fecha a folha.'; end if;
  if coalesce((select status from ponto_periodos where obra_id = p_obra and competencia = c), 'aberto') <> 'aprovado' then
    raise exception 'O ponto precisa estar aprovado e a folha ainda não fechada.'; end if;
  if not exists (select 1 from folha_itens where obra_id = p_obra and competencia = c) then raise exception 'Calcule a folha antes de fechar.'; end if;
  if exists (select 1 from folha_itens where obra_id = p_obra and competencia = c and exemplo) then
    raise exception 'A folha foi calculada com tabelas de EXEMPLO. O DP precisa conferir INSS, IRRF e encargos do ano, desmarcar "exemplo" e recalcular.'; end if;
  if mes_fechado(p_obra, fim) then raise exception 'O RD deste mês já está fechado; peça ao diretor para reabrir antes de fechar a folha.'; end if;
  select * into pr from ponto_periodo(p_obra, c);
  perform set_config('app.rpc', '1', true);
  delete from lancamentos_custo where obra_id = p_obra and origem = 'folha' and lancamentos_custo.ref = v_ref and data = fim;
  with rateio as (   -- participação de cada serviço nos dias trabalhados do colaborador
    select fi.colaborador_id, coalesce(d.servico, col.servico) servico, col.tipo,
           coalesce(d.n::numeric / nullif(sum(d.n) over (partition by fi.colaborador_id), 0), 1) parte,
           fi.bruto - fi.v_reembolso salarios, fi.encargos, fi.v_reembolso
    from folha_itens fi
    join colaboradores col on col.id = fi.colaborador_id
    left join lateral (select pd.servico, count(*) n from ponto_dias pd where pd.colaborador_id = fi.colaborador_id
                       and pd.data between pr.ini and pr.fim and pd.tipo in ('T','DT') group by pd.servico) d on true
    where fi.obra_id = p_obra and fi.competencia = c),
  linhas as (
    select servico, case tipo when 'direto' then 'CC0031' else 'CC0001' end cc, 'Salários, horas extras e adicionais' d, sum(salarios * parte) v from rateio group by 1, 2
    union all
    select servico, case tipo when 'direto' then 'CC0032' else 'CC0002' end, 'Encargos e provisões (leis sociais)', sum(encargos * parte) from rateio group by 1, 2
    union all
    select servico, 'CC0023', 'Reembolso de passagem e alimentação de viagem', sum(v_reembolso * parte) from rateio group by 1, 2)
  insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
  select p_obra, fim, servico, cc, 'folha', d || ' · folha ' || to_char(p_comp, 'MM/YYYY'), round(v, 2), v_ref from linhas where round(v, 2) <> 0;
  get diagnostics n = row_count;
  update ponto_periodos set status = 'folha_fechada', fechado_por = meu_nome(), fechado_em = now() where obra_id = p_obra and competencia = c;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

-- ---------------------------------------------------------------- DGP: ajuste depois da folha paga
create table dgp (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  colaborador_id uuid not null references colaboradores(id),
  competencia_ref date not null check (extract(day from competencia_ref) = 1),   -- mês em que ocorreu o erro
  tipo text not null check (tipo in ('he50','he100','valor','desconto')),
  quantidade numeric, valor numeric,
  motivo text not null check (length(trim(motivo)) > 0),
  anexo_path text,
  status text not null default 'aguardando_engenheiro'
    check (status in ('aguardando_engenheiro','devolvido','aguardando_dp','programado','pago')),
  valor_calculado numeric,
  motivo_devolucao text,
  aberto_por text default meu_nome(), aberto_em timestamptz not null default now(),
  aprovado_por text, programado_por text, pago_em date,
  check ((tipo in ('he50','he100') and quantidade > 0) or (tipo in ('valor','desconto') and valor > 0))
);

create function fn_dgp_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if tg_op = 'INSERT' then
    if new.status <> 'aguardando_engenheiro' or new.valor_calculado is not null then raise exception 'DGP nasce aguardando o engenheiro.'; end if;
    return new;
  end if;
  if old.status <> 'devolvido' then raise exception 'DGP só pode ser alterado quando devolvido.'; end if;
  if tg_op = 'UPDATE' and new.status is distinct from old.status then raise exception 'A situação do DGP só muda pelo fluxo.'; end if;
  return coalesce(new, old);
end $$;
create trigger trg_guard before insert or update or delete on dgp for each row execute function fn_dgp_guard();

create function dgp_transicao(p_id uuid, p_acao text, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare d dgp; p perfil_t := meu_perfil(); novo text; v numeric; sal numeric; col colaboradores; fim date;
begin
  select * into d from dgp where id = p_id for update;
  if not found or not (acesso_pessoal(d.obra_id) or acesso_obra(d.obra_id)) then raise exception 'DGP não encontrado.'; end if;
  perform set_config('app.rpc', '1', true);
  if p_acao = 'reenviar' and d.status = 'devolvido' and p in ('adm','diretor') then
    novo := 'aguardando_engenheiro'; update dgp set status = novo, motivo_devolucao = null where id = p_id;
  elsif p_acao = 'aprovar' and d.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then
    novo := 'aguardando_dp'; update dgp set status = novo, aprovado_por = meu_nome() where id = p_id;
  elsif p_acao = 'devolver' and ((d.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor'))
                              or (d.status = 'aguardando_dp' and p in ('dp','diretor'))) then
    if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
    novo := 'devolvido'; update dgp set status = novo, motivo_devolucao = p_motivo where id = p_id;
  elsif p_acao = 'programar' and d.status = 'aguardando_dp' and p in ('dp','diretor') then
    select * into col from colaboradores where id = d.colaborador_id;
    select salario into sal from colaborador_privado where colaborador_id = d.colaborador_id;
    v := round(case d.tipo when 'he50' then d.quantidade * sal / 220 * 1.5 when 'he100' then d.quantidade * sal / 220 * 2
                           when 'valor' then d.valor else -d.valor end, 2);
    fim := (d.competencia_ref + interval '1 month - 1 day')::date;
    -- o custo entra no mês em que ocorreu o erro, mesmo já fechado no RD (ajuste pós-fechamento, com trilha)
    perform set_config('app.dgp', '1', true);
    perform set_config('app.motivo', 'DGP: ' || d.motivo, true);
    insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor, ref)
    values (d.obra_id, fim, col.servico, case col.tipo when 'direto' then 'CC0031' else 'CC0001' end, 'folha',
            'DGP · ajuste de folha referente a ' || to_char(d.competencia_ref, 'MM/YYYY') || ' · ' || d.motivo,
            d.quantidade, v, 'DGP ' || left(d.id::text, 8));
    perform set_config('app.dgp', '', true);
    perform set_config('app.motivo', '', true);
    novo := 'programado'; update dgp set status = novo, valor_calculado = v, programado_por = meu_nome() where id = p_id;
  elsif p_acao = 'pagar' and d.status = 'programado' and p in ('financeiro','dp','diretor') then
    novo := 'pago'; update dgp set status = novo, pago_em = current_date where id = p_id;
  else
    raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, d.status;
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

-- mês fechado aceita o lançamento automático do DGP (além do diretor com justificativa)
create or replace function fn_bloqueia_fechado() returns trigger
language plpgsql security definer set search_path = public as $$
declare col text := tg_argv[0]; o uuid; dt date; fechado boolean := false;
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  if tg_op <> 'INSERT' then
    o := (to_jsonb(old)->>'obra_id')::uuid; dt := (to_jsonb(old)->>col)::date;
    fechado := mes_fechado(o, dt);
  end if;
  if tg_op <> 'DELETE' and not fechado then
    o := (to_jsonb(new)->>'obra_id')::uuid; dt := (to_jsonb(new)->>col)::date;
    fechado := mes_fechado(o, dt);
  end if;
  if fechado and not ((meu_perfil() = 'diretor' or coalesce(current_setting('app.dgp', true), '') = '1') and em_rpc()
                      and coalesce(current_setting('app.motivo', true), '') <> '') then
    raise exception 'Mês fechado: alteração só pelo diretor, com justificativa (reabra o mês ou use a reclassificação).';
  end if;
  return coalesce(new, old);
end $$;

-- ---------------------------------------------------------------- auditoria
do $$ declare t text; begin
  foreach t in array array['colaboradores','colaborador_privado','ponto_dias','ponto_extras','ponto_periodos','ponto_config','dgp','folha_parametros','folha_faixas'] loop
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- permissões
do $$ declare t text; begin
  foreach t in array array['ponto_config','feriados','equipes','colaboradores','colaborador_privado','admissao_docs','ponto_periodos',
    'ponto_dias','ponto_extras','folha_parametros','folha_faixas','folha_itens','dgp'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
  end loop;
end $$;
revoke execute on all functions in schema public from public, anon;
grant execute on function acesso_pessoal(uuid), colaborador_transicao(uuid, text, jsonb), ponto_periodo(uuid, date), ponto_competencia(uuid, date),
  ponto_travado(uuid, date), ponto_pendencias(uuid, date), ponto_transicao(uuid, date, text, text), folha_inss(numeric, int), folha_irrf(numeric, int),
  folha_calcular(uuid, date), folha_fechar(uuid, date), dgp_transicao(uuid, text, text) to authenticated;
revoke execute on function fn_obra_ponto_config(), fn_colaborador_guard(), fn_doc_guard(), fn_ponto_calc(), fn_ponto_del(), fn_extra_guard(), fn_dgp_guard() from authenticated;

-- quem trabalha com pessoal: diretor e DP (todas as obras), ADM e engenheiro (obras liberadas). Controller e financeiro não veem ponto nem salário.
create policy sel on ponto_config for select to authenticated using (eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id));
create policy upd on ponto_config for update to authenticated using (eh('diretor','dp') and acesso_pessoal(obra_id)) with check (eh('diretor','dp'));
create policy sel on feriados for select to authenticated using (eh('diretor','dp','adm','engenheiro') and (obra_id is null or acesso_pessoal(obra_id)));
create policy esc on feriados for all to authenticated using (eh('diretor','dp') or (eh('adm') and obra_id is not null and acesso_pessoal(obra_id)))
  with check (eh('diretor','dp') or (eh('adm') and obra_id is not null and acesso_pessoal(obra_id)));
create policy sel on equipes for select to authenticated using (eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id));
create policy esc on equipes for all to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id)) with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id));

create policy sel on colaboradores for select to authenticated
  using ((eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id)) or (eh('financeiro') and exists (select 1 from dgp d where d.colaborador_id = id)));
create policy ins on colaboradores for insert to authenticated with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id));
create policy upd on colaboradores for update to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id)) with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id));
create policy del on colaboradores for delete to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id));
create policy sel on colaborador_privado for select to authenticated
  using (eh('diretor','dp','adm') and exists (select 1 from colaboradores c where c.id = colaborador_id and acesso_pessoal(c.obra_id)));
create policy esc on colaborador_privado for all to authenticated
  using (eh('diretor','dp','adm') and exists (select 1 from colaboradores c where c.id = colaborador_id and acesso_pessoal(c.obra_id)))
  with check (eh('diretor','dp','adm') and exists (select 1 from colaboradores c where c.id = colaborador_id and acesso_pessoal(c.obra_id)));
create policy sel on admissao_docs for select to authenticated
  using (eh('diretor','dp','adm') and exists (select 1 from colaboradores c where c.id = colaborador_id and acesso_pessoal(c.obra_id)));
create policy esc on admissao_docs for all to authenticated
  using (eh('diretor','dp','adm') and exists (select 1 from colaboradores c where c.id = colaborador_id and acesso_pessoal(c.obra_id)))
  with check (eh('diretor','dp','adm') and exists (select 1 from colaboradores c where c.id = colaborador_id and acesso_pessoal(c.obra_id)));

create policy sel on ponto_periodos for select to authenticated using (eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id));
create policy sel on ponto_dias for select to authenticated using (eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id));
create policy esc on ponto_dias for all to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id)) with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id));
create policy sel on ponto_extras for select to authenticated using (eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id));
create policy esc on ponto_extras for all to authenticated using (eh('diretor','dp','adm') and acesso_pessoal(obra_id)) with check (eh('diretor','dp','adm') and acesso_pessoal(obra_id));

create policy sel on folha_parametros for select to authenticated using (eh('diretor','dp'));
create policy esc on folha_parametros for all to authenticated using (eh('diretor','dp')) with check (eh('diretor','dp'));
create policy sel on folha_faixas for select to authenticated using (eh('diretor','dp'));
create policy esc on folha_faixas for all to authenticated using (eh('diretor','dp')) with check (eh('diretor','dp'));
create policy sel on folha_itens for select to authenticated using (eh('diretor','dp'));

create policy sel on dgp for select to authenticated
  using ((eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id)) or eh('financeiro'));
create policy ins on dgp for insert to authenticated with check (eh('diretor','adm') and acesso_pessoal(obra_id));
create policy upd on dgp for update to authenticated using (eh('diretor','adm') and acesso_pessoal(obra_id)) with check (eh('diretor','adm') and acesso_pessoal(obra_id));

-- documentos pessoais: bucket próprio, mais restrito que o de notas fiscais
insert into storage.buckets (id, name, public) values ('pessoal', 'pessoal', false) on conflict do nothing;
create policy pessoal_sel on storage.objects for select to authenticated
  using (bucket_id = 'pessoal' and public.eh('diretor','dp','adm') and public.acesso_pessoal(((storage.foldername(name))[1])::uuid));
create policy pessoal_ins on storage.objects for insert to authenticated
  with check (bucket_id = 'pessoal' and public.eh('diretor','dp','adm') and public.acesso_pessoal(((storage.foldername(name))[1])::uuid));

-- ---------------------------------------------------------------- tabelas de EXEMPLO (referência de 2024) para o cálculo funcionar na demonstração.
-- O DP deve conferir os valores do ano e desmarcar "exemplo"; enquanto isso a folha não pode ser fechada.
insert into folha_parametros (ano, deducao_dependente, exemplo) values (2026, 189.59, true), (2027, 189.59, true);
insert into folha_faixas (ano, tipo, ate, aliquota, deduzir)
select a, t, ate, al, ded from (values (2026), (2027)) anos(a), (values
  ('inss', 1412.00, 7.5, 0), ('inss', 2666.68, 9, 0), ('inss', 4000.03, 12, 0), ('inss', 7786.02, 14, 0),
  ('irrf', 2259.20, 0, 0), ('irrf', 2826.65, 7.5, 169.44), ('irrf', 3751.05, 15, 381.44), ('irrf', 4664.68, 22.5, 662.77), ('irrf', null, 27.5, 896.00)
) f(t, ate, al, ded);

-- o ADM da obra precisa da lista de funções para abrir a admissão
drop policy sel on funcoes;
create policy sel on funcoes for select to authenticated using (eh('diretor','engenheiro','dp','adm'));
