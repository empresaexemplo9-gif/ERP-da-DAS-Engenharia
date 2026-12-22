-- Funcionalidades necessárias (levantamento de 19/12/2026), seção 1: cadastros.
-- Tudo é acréscimo: campos novos em branco mantêm o comportamento anterior.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1.1 obra: estacas inicial e final, comprimento da estaca e forma de localizar os lançamentos
alter table obras
  add column estaca_ini numeric, add column estaca_fim numeric,
  add column estaca_m numeric not null default 20 check (estaca_m > 0),
  add column localiza_por text not null default 'estaca' check (localiza_por in ('estaca','km')),
  add constraint obras_estacas_check check (estaca_ini is null or estaca_fim is null or estaca_fim >= estaca_ini);

create table obra_trechos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  nome text not null check (length(trim(nome)) > 0),
  estaca_ini numeric, estaca_fim numeric, km_ini numeric, km_fim numeric,
  obs text, ativo boolean not null default true,
  unique (obra_id, nome),
  check (estaca_ini is null or estaca_fim is null or estaca_fim >= estaca_ini),
  check (km_ini is null or km_fim is null or km_fim >= km_ini),
  check (estaca_ini is not null or km_ini is not null)
);
create index on obra_trechos (obra_id);
revoke all on obra_trechos from anon; grant select, insert, update, delete on obra_trechos to authenticated;
alter table obra_trechos enable row level security;
create policy sel on obra_trechos for select to authenticated using (acesso_obra(obra_id) and not eh('pendente'));
create policy esc on obra_trechos for all to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro')) with check (acesso_obra(obra_id) and eh('diretor','engenheiro'));
create trigger trg_audit after insert or update or delete on obra_trechos for each row execute function fn_audit();

-- o trecho fica dentro das estacas da obra, quando a obra as tem
create function fn_trecho_limites() returns trigger language plpgsql security definer set search_path = public as $$
declare o record;
begin
  select estaca_ini, estaca_fim, codigo into o from obras where id = new.obra_id;
  if new.estaca_ini is not null and o.estaca_ini is not null and new.estaca_ini < o.estaca_ini then
    raise exception 'O trecho começa na estaca %, antes da estaca inicial da obra % (%).', new.estaca_ini, o.codigo, o.estaca_ini; end if;
  if new.estaca_fim is not null and o.estaca_fim is not null and new.estaca_fim > o.estaca_fim then
    raise exception 'O trecho termina na estaca %, depois da estaca final da obra % (%).', new.estaca_fim, o.codigo, o.estaca_fim; end if;
  return new;
end $$;
create trigger trg_limites before insert or update on obra_trechos for each row execute function fn_trecho_limites();

-- 1.2 equipamento: datas de entrada e de saída; desativado ou fora do período não aceita novos lançamentos
alter table equipamentos
  add column data_entrada date, add column data_saida date, add column contrato_numero text, add column cubagem_m3 numeric check (cubagem_m3 is null or cubagem_m3 > 0),
  add constraint equipamentos_datas_check check (data_entrada is null or data_saida is null or data_saida >= data_entrada);

create function fn_equip_ativo() returns trigger language plpgsql security definer set search_path = public as $$
declare e record;
begin
  if new.equipamento_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.equipamento_id is not distinct from old.equipamento_id and new.data = old.data then return new; end if;
  select codigo, ativo, data_entrada, data_saida into e from equipamentos where id = new.equipamento_id;
  if e.data_entrada is not null and new.data < e.data_entrada then
    raise exception 'O equipamento % entrou em %: não aceita lançamento em data anterior.', e.codigo, to_char(e.data_entrada, 'DD/MM/YYYY'); end if;
  if e.data_saida is not null and new.data > e.data_saida then
    raise exception 'O equipamento % saiu em %: não aceita lançamento depois dessa data.', e.codigo, to_char(e.data_saida, 'DD/MM/YYYY'); end if;
  if not e.ativo and e.data_saida is null then
    raise exception 'O equipamento % está desativado e não aceita novos lançamentos. Reative o cadastro ou informe a data de saída para lançar dias anteriores a ela.', e.codigo; end if;
  return new;
end $$;
create trigger trg_0ativo before insert or update on equip_apontamentos for each row execute function fn_equip_ativo();
create trigger trg_0ativo before insert or update on producao for each row execute function fn_equip_ativo();

-- 1.4 contrato de terceiro: número, forma de pagamento, equipamento e documento anexado
alter table terc_contratos
  add column numero text,
  add column forma_pagamento text check (forma_pagamento in ('mensal','diaria','transporte','producao')),
  add column equipamento_id uuid references equipamentos(id);
alter table terc_itens drop constraint terc_itens_base_check;
alter table terc_itens add constraint terc_itens_base_check check (base in ('viagens','momento','volume','diarias','horas','producao','mensal'));

-- item mensal: a sugestão é a fração do mês coberta pela vigência do contrato (1 = mês inteiro)
select pg_temp._troca('terc_sugestao(uuid)'::regprocedure,
  $a$with m as (select tm.*, c.fornecedor_id from terc_medicoes tm$a$,
  $a$with m as (select tm.*, c.fornecedor_id, c.inicio c_ini, c.fim c_fim from terc_medicoes tm$a$);
select pg_temp._troca('terc_sugestao(uuid)'::regprocedure,
  $a$when 'horas' then car.horas$a$,
  $a$when 'horas' then car.horas
               when 'mensal' then greatest(0, (least(coalesce(m.c_fim, 'infinity'::date), (m.competencia + interval '1 month - 1 day')::date) - greatest(m.c_ini, m.competencia) + 1))::numeric
                                  / extract(day from (m.competencia + interval '1 month - 1 day'))$a$);
select pg_temp._troca('terc_sugestao(uuid)'::regprocedure,
  $a$case i.base when 'producao' then 'produção do mês no serviço ' || i.servico else$a$,
  $a$case i.base when 'producao' then 'produção do mês no serviço ' || i.servico when 'mensal' then 'dias de vigência do contrato no mês' else$a$);

-- anexos de contrato: terceiro, locação de equipamento e contrato da obra
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao','producao','terc_contrato','equip_contrato','obra_contrato'));
drop policy sel on anexos_doc; drop policy ins on anexos_doc;
create policy sel on anexos_doc for select to authenticated using (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller','financeiro') or (eh('adm_equip') and tipo = 'equip_contrato')));
create policy ins on anexos_doc for insert to authenticated with check (
  acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao') or (eh('adm_equip') and tipo = 'equip_contrato')) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = ref_id and p.obra_id = anexos_doc.obra_id)
            when 'producao' then ref_id = obra_id
            when 'obra_contrato' then ref_id = obra_id
            when 'terc_contrato' then exists (select 1 from terc_contratos c where c.id = ref_id and c.obra_id = anexos_doc.obra_id)
            when 'equip_contrato' then exists (select 1 from equipamentos e where e.id = ref_id and e.obra_id = anexos_doc.obra_id)
            else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);

-- 1.5 serviços: período previsto em cada obra e materiais usados
create table obra_servicos (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  servico text not null references servicos(codigo),
  inicio_previsto date, fim_previsto date, obs text,
  unique (obra_id, servico),
  check (inicio_previsto is null or fim_previsto is null or fim_previsto >= inicio_previsto)
);
revoke all on obra_servicos from anon; grant select, insert, update, delete on obra_servicos to authenticated;
alter table obra_servicos enable row level security;
create policy sel on obra_servicos for select to authenticated using (acesso_obra(obra_id) and not eh('pendente','dp'));
create policy esc on obra_servicos for all to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro')) with check (acesso_obra(obra_id) and eh('diretor','engenheiro'));
create trigger trg_audit after insert or update or delete on obra_servicos for each row execute function fn_audit();

create table servico_materiais (
  id uuid primary key default gen_random_uuid(),
  servico text not null references servicos(codigo),
  insumo_id uuid not null references insumos(id) on delete cascade,
  obs text,
  unique (servico, insumo_id)
);
revoke all on servico_materiais from anon; grant select, insert, update, delete on servico_materiais to authenticated;
alter table servico_materiais enable row level security;
create policy sel on servico_materiais for select to authenticated using (not eh('pendente'));
create policy esc on servico_materiais for all to authenticated using (eh('diretor','engenheiro')) with check (eh('diretor','engenheiro'));
create trigger trg_audit after insert or update or delete on servico_materiais for each row execute function fn_audit();

-- 1.6 fornecedor × material na obra: preço e distância até o trecho, com data de vigência
create table fornecedor_materiais (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid not null references fornecedores(id),
  insumo_id uuid not null references insumos(id),
  preco numeric check (preco is null or preco >= 0),
  distancia_km numeric not null default 0 check (distancia_km >= 0),   -- do fornecedor até a entrada no trecho
  estaca_acesso numeric,                                               -- estaca em que o caminhão entra no trecho
  preco_km numeric check (preco_km is null or preco_km >= 0),          -- transporte contratado pela obra: R$ por unidade × km
  vigencia_ini date not null default current_date,
  obs text,
  unique (obra_id, fornecedor_id, insumo_id, vigencia_ini)
);
create index on fornecedor_materiais (obra_id, insumo_id);
revoke all on fornecedor_materiais from anon; grant select, insert, update, delete on fornecedor_materiais to authenticated;
alter table fornecedor_materiais enable row level security;
create policy sel on fornecedor_materiais for select to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller','adm','financeiro'));
create policy esc on fornecedor_materiais for all to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller')) with check (acesso_obra(obra_id) and eh('diretor','engenheiro','controller'));
create trigger trg_audit after insert or update or delete on fornecedor_materiais for each row execute function fn_audit();

-- 1.7 depósitos: estaca e afastamento da rodovia; usina com traço e densidade; usina móvel com histórico de local
alter table depositos
  add column estaca numeric, add column afastamento_m numeric not null default 0 check (afastamento_m >= 0),
  add column lado text, add column traco text, add column densidade numeric check (densidade is null or densidade > 0),
  add column movel boolean not null default false, add column posicao_desde date;

create table deposito_posicoes (
  id uuid primary key default gen_random_uuid(),
  deposito_id uuid not null references depositos(id) on delete cascade,
  desde date not null, estaca numeric, afastamento_m numeric not null default 0, km numeric,
  unique (deposito_id, desde)
);
revoke all on deposito_posicoes from anon; grant select on deposito_posicoes to authenticated;
alter table deposito_posicoes enable row level security;
create policy sel on deposito_posicoes for select to authenticated using (exists (select 1 from depositos d where d.id = deposito_id and acesso_obra(d.obra_id)) and not eh('pendente','dp'));

create function fn_deposito_posicao() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.estaca is not distinct from old.estaca and new.afastamento_m = old.afastamento_m and new.km is not distinct from old.km
     and new.posicao_desde is not distinct from old.posicao_desde then return new; end if;
  if new.estaca is null and new.km is null then return new; end if;
  insert into deposito_posicoes (deposito_id, desde, estaca, afastamento_m, km)
  values (new.id, coalesce(new.posicao_desde, hoje_br()), new.estaca, new.afastamento_m, new.km)
  on conflict (deposito_id, desde) do update set estaca = excluded.estaca, afastamento_m = excluded.afastamento_m, km = excluded.km;
  return new;
end $$;
create trigger trg_posicao after insert or update on depositos for each row execute function fn_deposito_posicao();

-- local do depósito numa data: a posição mais recente até a data; sem histórico, a do cadastro
create function deposito_local(p_deposito uuid, p_data date) returns table (estaca numeric, afastamento_m numeric, km numeric)
language sql stable security definer set search_path = public as $$
  select x.estaca, x.afastamento_m, x.km from (
    select p.estaca, p.afastamento_m, p.km, 0 o, p.desde from deposito_posicoes p where p.deposito_id = p_deposito and p.desde <= p_data
    union all select d.estaca, d.afastamento_m, d.km, 1, null from depositos d where d.id = p_deposito
  ) x where exists (select 1 from depositos d where d.id = p_deposito and acesso_obra(d.obra_id))
  order by x.o, x.desde desc limit 1
$$;
revoke all on function deposito_local(uuid, date) from public, anon; grant execute on function deposito_local(uuid, date) to authenticated;

-- 1.8 cubagem dos caminhões: medidas da caçamba; a nova cubagem vale a partir da data do recadastro
create table cubagens (
  id uuid primary key default gen_random_uuid(),
  veiculo_id uuid references veiculos_terceiros(id) on delete cascade,
  equipamento_id uuid references equipamentos(id) on delete cascade,
  data date not null,
  comprimento_m numeric not null check (comprimento_m > 0),
  largura_m numeric not null check (largura_m > 0),
  alturas text,                                                -- alturas medidas, como na ficha (três linhas × três pontos)
  altura_m numeric not null check (altura_m > 0),              -- média das alturas
  volume_m3 numeric generated always as (round(comprimento_m * largura_m * altura_m, 2)) stored,
  peso_bruto_t numeric check (peso_bruto_t is null or peso_bruto_t > 0), tara_t numeric check (tara_t is null or tara_t >= 0),
  placa_carreta text, motorista text, obs text,
  por text default meu_nome(),
  em timestamptz not null default now(),
  check ((veiculo_id is null) <> (equipamento_id is null)),
  check (peso_bruto_t is null or tara_t is null or peso_bruto_t > tara_t)
);
create unique index on cubagens (veiculo_id, data) where veiculo_id is not null;
create unique index on cubagens (equipamento_id, data) where equipamento_id is not null;
revoke all on cubagens from anon; grant select, insert, update, delete on cubagens to authenticated;
alter table cubagens enable row level security;
create policy sel on cubagens for select to authenticated using (not eh('pendente','dp'));
create policy esc on cubagens for all to authenticated using (eh('diretor','engenheiro','controller','adm_equip')) with check (eh('diretor','engenheiro','controller','adm_equip'));
create trigger trg_audit after insert or update or delete on cubagens for each row execute function fn_audit();

-- o volume do cadastro do veículo acompanha a cubagem em vigor hoje; o volume que valia antes da primeira medição fica guardado
alter table veiculos_terceiros add column cubagem_inicial_m3 numeric;
alter table equipamentos add column cubagem_inicial_m3 numeric;
create function fn_cubagem_sinc() returns trigger language plpgsql security definer set search_path = public as $$
declare r record; v numeric;
begin
  r := coalesce(new, old);
  if r.veiculo_id is not null then
    select c.volume_m3 into v from cubagens c where c.veiculo_id = r.veiculo_id and c.data <= hoje_br() order by c.data desc limit 1;
    if v is not null then update veiculos_terceiros set cubagem_inicial_m3 = coalesce(cubagem_inicial_m3, cubagem_m3), cubagem_m3 = v where id = r.veiculo_id and cubagem_m3 is distinct from v; end if;
  else
    select c.volume_m3 into v from cubagens c where c.equipamento_id = r.equipamento_id and c.data <= hoje_br() order by c.data desc limit 1;
    if v is not null then update equipamentos set cubagem_inicial_m3 = coalesce(cubagem_inicial_m3, cubagem_m3), cubagem_m3 = v where id = r.equipamento_id and cubagem_m3 is distinct from v; end if;
  end if;
  return r;
end $$;
create trigger trg_sinc after insert or update or delete on cubagens for each row execute function fn_cubagem_sinc();

-- cubagem de um veículo de terceiro numa data: a medição mais recente até a data; antes da primeira medição, o volume que o cadastro tinha
create function cubagem_em(p_veiculo uuid, p_data date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select c.volume_m3 from cubagens c where c.veiculo_id = p_veiculo and c.data <= p_data order by c.data desc limit 1),
                  (select coalesce(v.cubagem_inicial_m3, v.cubagem_m3) from veiculos_terceiros v where v.id = p_veiculo))
$$;
create function cubagem_equip_em(p_equip uuid, p_data date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select c.volume_m3 from cubagens c where c.equipamento_id = p_equip and c.data <= p_data order by c.data desc limit 1),
                  (select coalesce(e.cubagem_inicial_m3, e.cubagem_m3) from equipamentos e where e.id = p_equip))
$$;
revoke all on function cubagem_em(uuid, date), cubagem_equip_em(uuid, date) from public, anon;
grant execute on function cubagem_em(uuid, date), cubagem_equip_em(uuid, date) to authenticated;

-- a ficha sem capacidade digitada usa a cubagem que valia no dia da viagem, não a de hoje
select pg_temp._troca('carreteiros_resumo(uuid, date, date)'::regprocedure,
  $a$coalesce(nullif(fx.cabecalho->>'capacidade', '')::numeric, vt.cubagem_m3, 0) vol$a$,
  $a$coalesce(nullif(fx.cabecalho->>'capacidade', '')::numeric, cubagem_em(vt.id, fx.data), 0) vol$a$);
