-- Seção 12 do documento de funcionalidades: acesso, controle e inteligência artificial.
-- Perfil apontador (só as fichas de campo, sem valores e sem conferência), travas para cadastro incompleto,
-- leitura de fichas, notas e tickets por foto com conferência humana, e painel de divergências
-- entre foto, lançamento e valor calculado.

-- 1. Perfil apontador
-- O valor novo do tipo só pode ser usado como perfil_t depois de confirmada a migração; aqui tudo compara por texto.
alter type perfil_t add value if not exists 'apontador';

create or replace function sou_apontador() returns boolean language sql stable security definer set search_path = public as $$
  select meu_perfil()::text = 'apontador' $$;

-- regra da empresa ligada (true) ou desligada; sem regra, vale o padrão informado
create or replace function regra_sim(p_chave text, p_obra uuid, p_padrao boolean) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((regra(p_chave, p_obra) #>> '{}')::boolean, p_padrao) $$;
create or replace function regra_num(p_chave text, p_obra uuid, p_padrao numeric) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(rel_num(regra(p_chave, p_obra) #>> '{}'), p_padrao) $$;

-- o apontador enxerga as fichas das obras dele, cria e corrige enquanto não foram conferidas; conferir continua com o controller
create policy apont_sel on fichas for select to authenticated
  using (sou_apontador() and acesso_obra(obra_id) and (not regra_sim('apontador_so_proprias', obra_id, false) or criado_por = meu_nome()));
create policy apont_ins on fichas for insert to authenticated
  with check (sou_apontador() and acesso_obra(obra_id) and not conferida and producao_id is null and item_id is null);
create policy apont_upd on fichas for update to authenticated
  using (sou_apontador() and acesso_obra(obra_id) and not conferida and (not regra_sim('apontador_so_proprias', obra_id, false) or criado_por = meu_nome()))
  with check (sou_apontador() and acesso_obra(obra_id) and not conferida and producao_id is null);
create policy apont_del on fichas for delete to authenticated
  using (sou_apontador() and acesso_obra(obra_id) and not conferida and (not regra_sim('apontador_so_proprias', obra_id, false) or criado_por = meu_nome()));

-- foto da ficha em papel: o apontador grava e abre só a pasta de fichas das obras dele
create policy anexos_ins_apont on storage.objects for insert to authenticated
  with check (bucket_id = 'anexos' and sou_apontador() and (storage.foldername(name))[2] = 'fichas' and acesso_obra(((storage.foldername(name))[1])::uuid));
create policy anexos_sel_apont on storage.objects for select to authenticated
  using (bucket_id = 'anexos' and sou_apontador() and (storage.foldername(name))[2] = 'fichas' and acesso_obra(((storage.foldername(name))[1])::uuid));

create or replace function ficha_anexar(p_id uuid, p_path text) returns void language plpgsql security definer set search_path = public as $$
declare f fichas;
begin
  select * into f from fichas where id = p_id;
  if not found or not acesso_obra(f.obra_id) or meu_perfil()::text not in ('diretor','engenheiro','controller','apontador') then raise exception 'Ficha não encontrada.'; end if;
  if sou_apontador() and f.conferida then raise exception 'Ficha conferida: peça ao controller para anexar a foto.'; end if;
  if sou_apontador() and p_path not like f.obra_id::text || '/fichas/%' then raise exception 'A foto da ficha precisa ficar na pasta de fichas da obra.'; end if;
  perform set_config('app.rpc', '1', true);
  update fichas set anexo_path = p_path where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;

-- o que a tela do apontador precisa dos cadastros, sem preços, valores de contrato nem dados de terceiros
create or replace function campo_contexto() returns jsonb language sql stable security definer set search_path = public as $$
  with o as (select ob.* from obras ob where sou_apontador() and exists (select 1 from usuario_obras u where u.user_id = auth.uid() and u.obra_id = ob.id))
  select case when sou_apontador() then jsonb_build_object(
    'obras', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'codigo', o.codigo, 'nome', o.nome, 'cliente', o.cliente, 'rodovia', o.rodovia, 'trecho', o.trecho, 'situacao', o.situacao,
               'estaca_ini', o.estaca_ini, 'estaca_fim', o.estaca_fim, 'estaca_m', o.estaca_m, 'localiza_por', o.localiza_por) order by o.codigo) from o), '[]'::jsonb),
    'servicos', coalesce((select jsonb_agg(jsonb_build_object('codigo', s.codigo, 'nome', s.nome, 'ordem', s.ordem, 'ativo', s.ativo) order by s.ordem) from servicos s where s.ativo), '[]'::jsonb),
    'insumos', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'codigo', i.codigo, 'descricao', i.descricao, 'unidade', i.unidade, 'unidade_consumo', i.unidade_consumo) order by i.codigo) from insumos i), '[]'::jsonb),
    'depositos', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'obra_id', d.obra_id, 'nome', d.nome, 'tipo', d.tipo, 'estaca', d.estaca, 'afastamento_m', d.afastamento_m, 'densidade', d.densidade, 'ativo', d.ativo) order by d.nome)
               from depositos d where d.obra_id in (select id from o)), '[]'::jsonb),
    'veiculos', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'placa', v.placa, 'prefixo', v.prefixo, 'cubagem_m3', v.cubagem_m3, 'fornecedores', jsonb_build_object('razao', f.razao)) order by v.placa)
               from veiculos_terceiros v left join fornecedores f on f.id = v.fornecedor_id where v.ativo), '[]'::jsonb),
    'equipamentos', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'obra_id', e.obra_id, 'codigo', e.codigo, 'descricao', e.descricao) order by e.codigo)
               from equipamentos e where e.ativo and e.obra_id in (select id from o)), '[]'::jsonb),
    'materiais', coalesce((select jsonb_agg(jsonb_build_object('servico', m.servico, 'insumo_id', m.insumo_id)) from servico_materiais m), '[]'::jsonb)) end $$;

-- parâmetros técnicos que viram o padrão do cabeçalho da ficha (planejamento aprovado do ano e densidade com vigência)
create or replace function campo_parametros(p_obra uuid, p_data date) returns jsonb language sql stable security definer set search_path = public as $$
  select case when sou_apontador() and acesso_obra(p_obra) then
    coalesce((select jsonb_object_agg(k.key, k.value) from planejamentos p, jsonb_each(coalesce(p.parametros, '{}'::jsonb)) k
              where p.id = (select pp.id from planejamentos pp where pp.obra_id = p_obra and pp.ano = extract(year from p_data)::int and pp.status = 'aprovado' order by pp.versao desc limit 1)
                and k.key in ('densidade_cbuq', 'esp_cbuq_cm', 'tol_esp_cm', 'teor_cap_pct', 'taxa_imprimacao', 'taxa_brita_tsd', 'taxa_emulsao_tsd', 'densidade_micro', 'esp_micro_mm')), '{}'::jsonb)
    || coalesce((select jsonb_build_object('densidade_cbuq', v) from (select parametro_vigente(p_obra, 'densidade_cbuq', p_data) v) x where v is not null), '{}'::jsonb) end $$;

-- 2. Barreira geral do apontador: tudo o que não está na lista abaixo é recusado antes de chegar às tabelas,
-- inclusive o que vier a ser criado depois. Os demais perfis passam direto.
create or replace function fn_pre_requisicao() returns void language plpgsql stable security definer set search_path = public as $$
declare v_p text; v_c text;
begin
  if auth.uid() is null then return; end if;
  select perfil::text into v_p from perfis where user_id = auth.uid();
  if v_p is distinct from 'apontador' then return; end if;
  v_c := coalesce(current_setting('request.path', true), '');
  if v_c in ('/perfis', '/regras', '/notificacoes', '/fichas', '/ficha_linhas', '/leituras_ia',
             '/rpc/meu_perfil', '/rpc/meu_nome', '/rpc/notif_ler', '/rpc/campo_contexto', '/rpc/campo_parametros', '/rpc/ficha_anexar', '/rpc/usina_tickets_dia',
             '/rpc/deposito_local', '/rpc/cubagem_em', '/rpc/excluir_com_motivo', '/rpc/leitura_ia_iniciar', '/rpc/leitura_ia_concluir', '/rpc/leitura_ia_aplicar', '/rpc/leitura_ia_descartar') then return; end if;
  raise exception 'O perfil apontador não tem acesso a esta informação.' using errcode = '42501';
end $$;
revoke all on function fn_pre_requisicao() from public;
grant execute on function fn_pre_requisicao() to anon, authenticated, service_role;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute format('alter role authenticator in database %I set pgrst.db_pre_request = %L', current_database(), 'public.fn_pre_requisicao');
  end if;
end $$;
notify pgrst, 'reload config';

-- 3. Travas para cadastro incompleto (regra "trava_cadastro_incompleto", ligada por padrão)
-- Cadastro novo não entra sem o essencial; o que já existia incompleto não pode ser usado em lançamento novo até ser completado.
create or replace function fn_trava_cadastro() returns trigger language plpgsql security definer set search_path = public as $$
declare v text;
begin
  if auth.uid() is null then return new; end if;
  if tg_table_name = 'fornecedores' then
    if not regra_sim('trava_cadastro_incompleto', null, true) then return new; end if;
    if coalesce(regexp_replace(new.cnpj, '\D', '', 'g'), '') = '' and (tg_op = 'INSERT' or coalesce(regexp_replace(old.cnpj, '\D', '', 'g'), '') <> '') then
      raise exception 'Cadastro incompleto: informe o CNPJ ou o CPF de “%”.', new.razao; end if;
  elsif tg_table_name = 'equipamentos' then
    if not regra_sim('trava_cadastro_incompleto', new.obra_id, true) then return new; end if;
    if new.propriedade = 'alugado' and (tg_op = 'INSERT' or old.propriedade is distinct from 'alugado') then
      if new.locador_id is null and coalesce(trim(new.locador), '') = '' then raise exception 'Cadastro incompleto: informe o locador do equipamento alugado %.', new.codigo; end if;
      if coalesce(new.valor, 0) <= 0 then raise exception 'Cadastro incompleto: informe o valor de aluguel do equipamento %. Sem ele a medição sai zerada.', new.codigo; end if;
    end if;
  elsif tg_table_name = 'obra_trechos' then
    if not regra_sim('trava_cadastro_incompleto', new.obra_id, true) then return new; end if;
    if new.ativo and (new.estaca_ini is null or new.estaca_fim is null) and (new.km_ini is null or new.km_fim is null) then
      raise exception 'Cadastro incompleto: informe a estaca inicial e a final (ou o km inicial e o final) do trecho “%”.', new.nome; end if;
  else   -- compras e contratos de terceiros: o fornecedor precisa estar completo
    if not regra_sim('trava_cadastro_incompleto', new.obra_id, true) then return new; end if;
    select f.razao into v from fornecedores f where f.id = new.fornecedor_id and coalesce(regexp_replace(f.cnpj, '\D', '', 'g'), '') = '';
    if v is not null then raise exception 'Cadastro incompleto: o fornecedor “%” está sem CNPJ ou CPF. Complete em Cadastros → Fornecedores antes de lançar.', v; end if;
  end if;
  return new;
end $$;
create trigger trg_0trava_cad before insert or update on fornecedores for each row execute function fn_trava_cadastro();
create trigger trg_0trava_cad before insert or update on equipamentos for each row execute function fn_trava_cadastro();
create trigger trg_0trava_cad before insert or update on obra_trechos for each row execute function fn_trava_cadastro();
create trigger trg_0trava_cad before insert on compras for each row execute function fn_trava_cadastro();
create trigger trg_0trava_cad before insert on terc_contratos for each row execute function fn_trava_cadastro();

-- lista do que falta nos cadastros: "trava" impede o lançamento, "aviso" deixa um cálculo ou alerta sem funcionar
create or replace function cadastro_pendencias(p_obra uuid)
returns table(gravidade text, grupo text, item text, falta text, onde text)
language sql stable security definer set search_path = public as $$
  with ok as (select acesso_obra(p_obra) and meu_perfil()::text in ('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip') pode),
  o as (select * from obras where id = p_obra),
  usados as (select fornecedor_id from compras where obra_id = p_obra union select fornecedor_id from terc_contratos where obra_id = p_obra union select fornecedor_id from entradas_material where obra_id = p_obra),
  prod as (select servico, bool_or(un_norm(unidade) in ('t', 'm3')) massa from producao where obra_id = p_obra group by 1),
  x as (
    select 'trava' gravidade, 'Fornecedores' grupo, f.razao item, 'Sem CNPJ ou CPF: compra e contrato novos não são lançados.' falta, 'Cadastros → Fornecedores' onde
      from fornecedores f where coalesce(regexp_replace(f.cnpj, '\D', '', 'g'), '') = '' and f.id in (select fornecedor_id from usados)
    union all select 'aviso', 'Fornecedores', f.razao, 'Sem CNPJ ou CPF (ainda sem lançamentos nesta obra).', 'Cadastros → Fornecedores'
      from fornecedores f where coalesce(regexp_replace(f.cnpj, '\D', '', 'g'), '') = '' and f.id not in (select fornecedor_id from usados where fornecedor_id is not null)
    union all select 'trava', 'Trechos da obra', t.nome, 'Sem estaca inicial e final nem km: o trecho não filtra os relatórios.', 'Cadastros → Trechos da obra'
      from obra_trechos t where t.obra_id = p_obra and t.ativo and (t.estaca_ini is null or t.estaca_fim is null) and (t.km_ini is null or t.km_fim is null)
    union all select 'aviso', 'Obra', o.codigo, 'Sem estaca inicial e final: o avanço físico usa só os trechos lançados.', 'Cadastros → Obras'
      from o where o.estaca_ini is null or o.estaca_fim is null
    union all select 'aviso', 'Equipamentos', e.codigo || ' · ' || e.descricao, 'Sem consumo padrão: o alerta de consumo de combustível não funciona.', 'Equipamentos e diesel → Cadastro de frota'
      from equipamentos e where e.obra_id = p_obra and e.ativo and coalesce(e.consumo_padrao, 0) = 0
    union all select 'aviso', 'Equipamentos', e.codigo || ' · ' || e.descricao, 'Alugado sem valor de aluguel: a medição sai zerada.', 'Equipamentos e diesel → Cadastro de frota'
      from equipamentos e where e.obra_id = p_obra and e.ativo and e.propriedade = 'alugado' and coalesce(e.valor, 0) = 0
    union all select 'aviso', 'Serviços', p.servico, 'Sem período previsto e dados de projeto nesta obra: a previsão de término não é comparada.', 'Cadastros → Serviços'
      from prod p where not exists (select 1 from obra_servicos os where os.obra_id = p_obra and os.servico = p.servico)
    union all select 'aviso', 'Serviços', p.servico, 'Medido em t ou m³ sem espessura de projeto: o material previsto do avanço e do fechamento depende só da ficha.', 'Cadastros → Serviços'
      from prod p join obra_servicos os on os.obra_id = p_obra and os.servico = p.servico where p.massa and os.espessura_proj_cm is null
    union all select 'aviso', 'Serviços', p.servico, 'Sem materiais ligados: as listas de material mostram todos os insumos.', 'Cadastros → Serviços'
      from prod p where not exists (select 1 from servico_materiais m where m.servico = p.servico)
    union all select 'aviso', 'Depósitos', d.nome, 'Origem de material sem estaca: a distância de transporte não é calculada.', 'Materiais e estoque → Depósitos'
      from depositos d where d.obra_id = p_obra and d.ativo and not coalesce(d.movel, false) and d.tipo in ('Jazida', 'Caixa de empréstimo', 'Areal', 'Usina') and d.estaca is null
    union all select 'aviso', 'Veículos de terceiros', v.placa, 'Sem cubagem: o volume da viagem precisa ser digitado em cada ficha.', 'Cadastros → Fornecedores'
      from veiculos_terceiros v where v.ativo and v.cubagem_m3 is null and v.cubagem_inicial_m3 is null
    union all select 'aviso', 'Tipos de ensaio', t.nome, 'Sem limite mínimo nem máximo: todo resultado sai como dentro do limite.', 'Relatórios e painéis → Qualidade'
      from ensaio_tipos t where t.ativo and t.minimo is null and t.maximo is null
    union all select 'aviso', 'Usuários', coalesce(nullif(p.nome, ''), p.email), 'Sem obra vinculada: não enxerga nenhuma obra.', 'Usuários e acessos'
      from perfis p where meu_perfil()::text = 'diretor' and p.perfil::text not in ('pendente', 'diretor', 'financeiro', 'dp') and not exists (select 1 from usuario_obras u where u.user_id = p.user_id))
  select x.* from x, ok where ok.pode order by (x.gravidade <> 'trava'), x.grupo, x.item $$;

-- 4. Leitura por foto com inteligência artificial: o que foi lido fica guardado para comparar com o que foi gravado
create table leituras_ia (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id),
  tipo text not null check (tipo in ('ficha', 'nota', 'ticket', 'abastecimento')),
  subtipo text,
  rotulos jsonb not null default '{}',
  anexo_path text,
  situacao text not null default 'iniciada' check (situacao in ('iniciada', 'lida', 'falhou', 'aplicada', 'descartada')),
  lido jsonb,
  aplicado jsonb,
  avisos jsonb,
  ref_tabela text check (ref_tabela in ('fichas', 'compras', 'entradas_material', 'equip_apontamentos')),
  ref_id uuid,
  modelo text,
  tokens_entrada int,
  tokens_saida int,
  erro text,
  user_id uuid default auth.uid(),
  por text,
  em timestamptz not null default now(),
  concluida_em timestamptz
);
create index on leituras_ia (obra_id, em);
create index on leituras_ia (ref_tabela, ref_id);
revoke all on leituras_ia from anon, authenticated;
grant select on leituras_ia to authenticated;
alter table leituras_ia enable row level security;
create policy sel on leituras_ia for select to authenticated
  using (acesso_obra(obra_id) and (user_id = (select auth.uid()) or meu_perfil()::text in ('diretor', 'engenheiro', 'controller')));
create trigger trg_audit after insert or update or delete on leituras_ia for each row execute function fn_audit();

create or replace function leitura_ia_pode(p_obra uuid, p_tipo text) returns boolean language sql stable security definer set search_path = public as $$
  select acesso_obra(p_obra) and meu_perfil()::text = any (case p_tipo
    when 'ficha' then array['diretor', 'engenheiro', 'controller', 'apontador']
    when 'nota' then array['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip', 'financeiro']
    when 'ticket' then array['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip']
    when 'abastecimento' then array['diretor', 'engenheiro', 'adm_equip'] else array[]::text[] end) $$;

create or replace function leitura_ia_iniciar(p_obra uuid, p_tipo text, p_subtipo text default null, p_rotulos jsonb default '{}', p_path text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_n int; v_lim numeric;
begin
  if not leitura_ia_pode(p_obra, p_tipo) then raise exception 'Seu perfil não pode usar a leitura por foto neste lançamento.'; end if;
  if not regra_sim('ia_leitura_ativa', p_obra, true) then raise exception 'A leitura por foto está desligada nas regras da empresa.'; end if;
  v_lim := regra_num('ia_leituras_dia', p_obra, 200);
  select count(*) into v_n from leituras_ia where obra_id = p_obra and (em at time zone 'America/Sao_Paulo')::date = hoje_br() and situacao <> 'falhou';
  if v_lim > 0 and v_n >= v_lim then raise exception 'Limite de % leituras por foto por dia nesta obra atingido. O limite fica nas regras da empresa.', v_lim; end if;
  if jsonb_typeof(coalesce(p_rotulos, '{}'::jsonb)) <> 'object' or length(p_rotulos::text) > 20000 then raise exception 'Pedido inválido.'; end if;
  insert into leituras_ia (obra_id, tipo, subtipo, rotulos, anexo_path, por) values (p_obra, p_tipo, left(p_subtipo, 60), coalesce(p_rotulos, '{}'::jsonb), left(p_path, 400), meu_nome()) returning id into v_id;
  return v_id;
end $$;

create or replace function leitura_ia_concluir(p_id uuid, p_lido jsonb, p_avisos jsonb default null, p_modelo text default null, p_tokens_entrada int default null, p_tokens_saida int default null, p_erro text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  update leituras_ia set situacao = case when p_erro is null and p_lido is not null then 'lida' else 'falhou' end, lido = p_lido, avisos = p_avisos, modelo = left(p_modelo, 80),
         tokens_entrada = p_tokens_entrada, tokens_saida = p_tokens_saida, erro = left(p_erro, 500), concluida_em = now()
   where id = p_id and user_id = auth.uid() and situacao = 'iniciada';
  if not found then raise exception 'Leitura não encontrada.'; end if;
end $$;

-- a pessoa conferiu a leitura: guarda o que ela aceitou e, quando já existe, o registro em que foi usada
create or replace function leitura_ia_aplicar(p_id uuid, p_aplicado jsonb, p_ref_tabela text default null, p_ref_id uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  update leituras_ia set situacao = 'aplicada', aplicado = coalesce(p_aplicado, aplicado), ref_tabela = coalesce(p_ref_tabela, ref_tabela), ref_id = coalesce(p_ref_id, ref_id)
   where id = p_id and user_id = auth.uid() and situacao in ('lida', 'aplicada');
  if not found then raise exception 'Leitura não encontrada.'; end if;
end $$;

create or replace function leitura_ia_descartar(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update leituras_ia set situacao = 'descartada' where id = p_id and user_id = auth.uid() and situacao in ('lida', 'iniciada');
end $$;

-- 5. Divergências
-- campo a campo: o que a foto trazia × o que está gravado (números comparados como números, textos sem pontuação nem maiúsculas).
-- "quando" separa o que a pessoa ajustou ao conferir a leitura do que mudou depois dela.
create or replace function ia_igual(a text, b text) returns boolean language sql immutable as $$
  select case when rel_num(a) is not null and rel_num(b) is not null then abs(rel_num(a) - rel_num(b)) <= 0.005
              else regexp_replace(lower(coalesce(a, '')), '[^a-z0-9à-ú]', '', 'g') = regexp_replace(lower(coalesce(b, '')), '[^a-z0-9à-ú]', '', 'g') end $$;
create or replace function ia_difs(p_lido jsonb, p_atual jsonb, p_aplic jsonb) returns table(campo text, foto text, lancado text, diferenca numeric, quando text)
language sql immutable as $$
  select k.key, k.value, a.v,
         case when rel_num(k.value) is not null and rel_num(a.v) is not null then round(rel_num(a.v) - rel_num(k.value), 4) end,
         case when jsonb_typeof(p_aplic) = 'object' and p_aplic ? k.key and ia_igual(p_aplic ->> k.key, a.v) then 'foto · ajustado ao conferir a leitura'
              when jsonb_typeof(p_aplic) = 'object' then 'foto · alterado depois da leitura' else 'foto' end
  from jsonb_each_text(case when jsonb_typeof(p_lido) = 'object' then p_lido else '{}'::jsonb end) k
  cross join lateral (select coalesce(p_atual, '{}'::jsonb) ->> k.key v) a
  where coalesce(trim(k.value), '') <> '' and left(k.key, 1) <> '_' and not ia_igual(k.value, a.v) $$;

-- só os campos da leitura que existem no lançamento entram na comparação (fornecedor e material lidos como texto servem só para preencher a tela)
create or replace function ia_so_chaves(p_lido jsonb, p_atual jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k.key, k.value), '{}'::jsonb) from jsonb_each(case when jsonb_typeof(p_lido) = 'object' then p_lido else '{}'::jsonb end) k where coalesce(p_atual, '{}'::jsonb) ? k.key $$;

create table divergencia_revisoes (
  obra_id uuid not null references obras(id),
  chave text not null,
  nota text not null check (length(trim(nota)) > 0),
  por text,
  em timestamptz not null default now(),
  primary key (obra_id, chave)
);
revoke all on divergencia_revisoes from anon, authenticated;
grant select on divergencia_revisoes to authenticated;
alter table divergencia_revisoes enable row level security;
create policy sel on divergencia_revisoes for select to authenticated using (rel_pode(obra_id));
create trigger trg_audit after insert or update or delete on divergencia_revisoes for each row execute function fn_audit();

create or replace function divergencia_revisar(p_obra uuid, p_chave text, p_nota text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not rel_pode(p_obra) then raise exception 'Sem permissão.'; end if;
  if coalesce(trim(p_nota), '') = '' then raise exception 'Escreva o que foi verificado.'; end if;
  insert into divergencia_revisoes (obra_id, chave, nota, por) values (p_obra, left(p_chave, 200), left(trim(p_nota), 500), meu_nome())
    on conflict (obra_id, chave) do update set nota = excluded.nota, por = excluded.por, em = now();
end $$;
create or replace function divergencia_reabrir(p_obra uuid, p_chave text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not rel_pode(p_obra) then raise exception 'Sem permissão.'; end if;
  delete from divergencia_revisoes where obra_id = p_obra and chave = p_chave;
end $$;

create or replace function divergencias(p_obra uuid, p_ini date, p_fim date)
returns table(chave text, grupo text, tipo text, data date, referencia text, campo text, lancado text, comparado text, comparado_com text, diferenca numeric, tela text,
              revisada boolean, revisao_nota text, revisao_por text)
language plpgsql stable security definer set search_path = public as $$
declare v_tol numeric; v_jor numeric; v_m numeric;
begin
  if not rel_pode(p_obra) then return; end if;
  if p_ini is null or p_fim is null or p_fim < p_ini then raise exception 'Informe o período: o fim não pode ser anterior ao início.'; end if;
  v_tol := regra_num('divergencia_tolerancia_pct', p_obra, 5);
  v_jor := regra_num('equip_jornada_h', p_obra, 0);
  select coalesce(nullif(estaca_m, 0), 20) into v_m from obras where id = p_obra;
  return query
  with li as (select l.* from leituras_ia l where l.obra_id = p_obra and l.situacao = 'aplicada' and l.ref_id is not null and (l.em at time zone 'America/Sao_Paulo')::date between p_ini and p_fim),
  d as (
    -- foto × lançamento: fichas (cabeçalho e linhas, na ordem do papel)
    select 'ia:' || li.id || ':c:' || x.campo ch, 'foto' gr, 'Ficha: foto × digitado' tp, f.data dt, coalesce(li.subtipo, f.tipo) || ' · ' || f.servico rf, coalesce(li.rotulos ->> x.campo, x.campo) cp,
           x.lancado la, x.foto co, x.quando cc, x.diferenca df, 'fichas' tl
      from li join fichas f on li.ref_tabela = 'fichas' and f.id = li.ref_id cross join lateral ia_difs(li.lido -> 'campos', f.cabecalho, li.aplicado -> 'campos') x
    union all
    select 'ia:' || li.id || ':l' || n.i || ':' || x.campo, 'foto', 'Ficha: foto × digitado', f.data, coalesce(li.subtipo, f.tipo) || ' · ' || f.servico, 'Linha ' || n.i || ' · ' || coalesce(li.rotulos ->> x.campo, x.campo),
           x.lancado, x.foto, x.quando, x.diferenca, 'fichas'
      from li join fichas f on li.ref_tabela = 'fichas' and f.id = li.ref_id
      cross join lateral jsonb_array_elements(case when jsonb_typeof(li.lido -> 'linhas') = 'array' then li.lido -> 'linhas' else '[]'::jsonb end) with ordinality n(v, i)
      cross join lateral ia_difs(n.v, (select fl.dados from ficha_linhas fl where fl.ficha_id = f.id order by fl.ordem offset (n.i - 1) limit 1), li.aplicado -> 'linhas' -> (n.i - 1)::int) x
    union all
    -- foto × lançamento: ticket de entrada, nota e abastecimento
    select 'ia:' || li.id || ':' || x.campo, 'foto', 'Ticket: foto × lançado', e.data, 'Ticket ' || coalesce(e.ticket, '—'), coalesce(li.rotulos ->> x.campo, x.campo), x.lancado, x.foto, x.quando, x.diferenca, 'estoque'
      from li join entradas_material e on li.ref_tabela = 'entradas_material' and e.id = li.ref_id cross join lateral ia_difs(ia_so_chaves(li.lido -> 'campos', to_jsonb(e)), to_jsonb(e), li.aplicado -> 'campos') x
    union all
    select 'ia:' || li.id || ':' || x.campo, 'foto', 'Nota: foto × lançado', c.data_emissao, coalesce(c.tipo_doc, 'Nota') || ' ' || coalesce(c.numero, '—'), coalesce(li.rotulos ->> x.campo, x.campo), x.lancado, x.foto, x.quando, x.diferenca, 'compras'
      from li join compras c on li.ref_tabela = 'compras' and c.id = li.ref_id
      cross join lateral ia_difs(((li.lido -> 'campos') - 'cnpj' - 'razao' - 'vencimento') || case when coalesce(regexp_replace(li.lido -> 'campos' ->> 'cnpj', '\D', '', 'g'), '') <> '' then jsonb_build_object('cnpj', regexp_replace(li.lido -> 'campos' ->> 'cnpj', '\D', '', 'g')) else '{}'::jsonb end,
        jsonb_build_object('numero', c.numero, 'serie', c.serie, 'data_emissao', c.data_emissao,
          'cnpj', (select regexp_replace(coalesce(fo.cnpj, ''), '\D', '', 'g') from fornecedores fo where fo.id = c.fornecedor_id),
          'valor_total', (select round(sum(ci.valor_total), 2) from compra_itens ci where ci.compra_id = c.id)), li.aplicado -> 'campos') x
    union all
    select 'ia:' || li.id || ':' || x.campo, 'foto', 'Abastecimento: foto × lançado', a.data, (select eq.codigo from equipamentos eq where eq.id = a.equipamento_id), coalesce(li.rotulos ->> x.campo, x.campo), x.lancado, x.foto, x.quando, x.diferenca, 'equipamentos'
      from li join equip_apontamentos a on li.ref_tabela = 'equip_apontamentos' and a.id = li.ref_id cross join lateral ia_difs(ia_so_chaves(li.lido -> 'campos', to_jsonb(a)), to_jsonb(a), li.aplicado -> 'campos') x
    union all
    -- lançamento × calculado: espessura da carga ou do trecho fora da tolerância do projeto
    select 'esp:' || s.producao_id || ':' || coalesce(nullif(s.ticket, ''), s.e1::text || '-' || coalesce(s.lado, '')), 'calculo', 'Espessura fora da tolerância', s.data,
           s.servico || ' · estacas ' || s.e1 || ' a ' || s.e2 || coalesce(' · ticket ' || nullif(s.ticket, ''), ''), 'Espessura (cm)', round(s.espessura * 100, 2)::text, round(s.esp_proj_cm, 2)::text, 'projeto',
           round(s.espessura * 100 - s.esp_proj_cm, 2), 'producao'
      from rel_segmentos_mat(p_obra, p_fim) s
      where s.data >= p_ini and s.area > 0 and s.espessura > 0 and s.esp_proj_cm > 0 and abs(s.espessura * 100 - s.esp_proj_cm) > coalesce(s.tol_cm, s.esp_proj_cm * 0.05)
    union all
    -- quantidade digitada × estacas, largura e espessura do próprio lançamento
    select 'qtd:' || p.id, 'calculo', 'Quantidade × dimensões do lançamento', p.data, p.servico || ' · estacas ' || p.estaca_ini || ' a ' || p.estaca_fim, 'Quantidade (' || p.unidade || ')', round(p.quantidade, 3)::text, round(g.calc, 3)::text,
           'estacas × largura' || case when un_norm(p.unidade) = 'm3' then ' × espessura' else '' end, round(p.quantidade - g.calc, 3), 'producao'
      from producao p cross join lateral (select abs(p.estaca_fim - p.estaca_ini) * v_m * p.largura * case when un_norm(p.unidade) = 'm3' then p.espessura else 1 end calc) g
      where p.obra_id = p_obra and p.data between p_ini and p_fim and p.ficha_id is null and p.estaca_ini is not null and p.estaca_fim is not null and p.largura > 0
        and (un_norm(p.unidade) = 'm2' or (un_norm(p.unidade) = 'm3' and p.espessura > 0)) and g.calc > 0 and abs(p.quantidade - g.calc) > g.calc * v_tol / 100
    union all
    -- horas trabalhadas × diferença do horímetro
    select 'hor:' || a.id, 'calculo', 'Horas × horímetro', a.data, e.codigo || ' · ' || e.descricao, 'Horas trabalhadas', round(a.horas_trab, 2)::text, round(a.medidor_fim - a.medidor_ini, 2)::text, 'horímetro final − inicial',
           round(a.horas_trab - (a.medidor_fim - a.medidor_ini), 2), 'equipamentos'
      from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id
      where a.obra_id = p_obra and a.data between p_ini and p_fim and e.medidor = 'horimetro' and a.medidor_ini is not null and a.medidor_fim is not null and a.horas_trab is not null
        and abs(a.horas_trab - (a.medidor_fim - a.medidor_ini)) > 0.5
    union all
    -- horas do dia do equipamento × jornada (regra "equip_jornada_h"; sem regra, só o que passa de 24 h)
    select 'jor:' || a.equipamento_id || ':' || a.data, 'calculo', 'Horas do dia × jornada', a.data, e.codigo || ' · ' || e.descricao, 'Trabalhadas + paradas + à disposição + manutenção', round(a.h, 2)::text,
           case when v_jor > 0 then round(v_jor, 2)::text else '24' end, case when v_jor > 0 then 'jornada da regra' else 'limite do dia' end, round(a.h - case when v_jor > 0 then v_jor else 24 end, 2), 'equipamentos'
      from (select x.equipamento_id, x.data, sum(coalesce(x.horas_trab, 0) + coalesce(x.horas_paradas, 0) + coalesce(x.horas_disposicao, 0) + coalesce(x.horas_manutencao, 0)) h
              from equip_apontamentos x where x.obra_id = p_obra and x.data between p_ini and p_fim group by 1, 2) a join equipamentos e on e.id = a.equipamento_id
      where a.h > 0 and case when v_jor > 0 then abs(a.h - v_jor) > 0.25 else a.h > 24 end
    union all
    -- litros lançados × encerrante da bomba
    select 'enc:' || a.id, 'calculo', 'Litros × encerrante', a.data, e.codigo || ' · ' || e.descricao, 'Litros', round(a.litros, 2)::text, round(a.encerrante_fim - a.encerrante_ini, 2)::text, 'encerrante final − inicial',
           round(a.litros - (a.encerrante_fim - a.encerrante_ini), 2), 'equipamentos'
      from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id
      where a.obra_id = p_obra and a.data between p_ini and p_fim and a.litros > 0 and a.encerrante_ini is not null and a.encerrante_fim is not null and abs(a.litros - (a.encerrante_fim - a.encerrante_ini)) > 0.5
    union all
    -- peso aplicado na pista × pesagem do mesmo ticket na usina
    select 'tkt:' || u.data || ':' || u.tk, 'calculo', 'Aplicado × pesagem da usina', u.data, 'Ticket ' || u.tk, 'Peso aplicado (t)', round(a.peso, 3)::text, round(u.liq, 3)::text, 'pesagem da usina', round(a.peso - u.liq, 3), 'fichas'
      from (select f.data, trim(l.dados ->> 'ticket') tk, sum(coalesce(rel_num(l.dados ->> 'bruto'), 0) - coalesce(rel_num(l.dados ->> 'tara'), 0)) liq
              from fichas f join ficha_linhas l on l.ficha_id = f.id where f.obra_id = p_obra and f.tipo = 'usina' and f.data between p_ini and p_fim group by 1, 2) u
      join (select f.data, trim(l.dados ->> 'ticket') tk, sum(coalesce(rel_num(l.dados ->> 'peso'), 0)) peso
              from fichas f join ficha_linhas l on l.ficha_id = f.id where f.obra_id = p_obra and f.tipo = 'aplicacao' and f.data between p_ini and p_fim group by 1, 2) a on a.data = u.data and a.tk = u.tk
      where coalesce(u.tk, '') <> '' and abs(a.peso - u.liq) > 0.05
    union all
    -- quantidade da nota × soma dos tickets recebidos
    select 'nf:' || n.compra_id || ':' || n.insumo_id, 'calculo', 'Nota × tickets recebidos', n.data_emissao, n.documento || ' · ' || n.fornecedor, n.insumo || ' (' || n.unidade || ')', round(n.qtd_nota, 3)::text, round(n.qtd_tickets, 3)::text,
           n.tickets || ' ticket(s)', round(n.qtd_nota - n.qtd_tickets, 3), 'estoque'
      from entradas_nota_conferencia(p_obra) n where n.data_emissao between p_ini and p_fim and abs(n.qtd_nota - n.qtd_tickets) > greatest(0.005, abs(n.qtd_nota) * 0.0005))
  select d.ch, d.gr, d.tp, d.dt, d.rf, d.cp, d.la, d.co, d.cc, d.df, d.tl, r.chave is not null, r.nota, r.por
  from d left join divergencia_revisoes r on r.obra_id = p_obra and r.chave = d.ch
  order by (r.chave is not null), d.dt desc, d.tp, d.rf, d.cp;
end $$;

-- 6. Permissões: nada aberto a quem não entrou; funções de apoio só por dentro das demais
revoke all on function regra_num(text, uuid, numeric), fn_trava_cadastro(), leitura_ia_pode(uuid, text), ia_igual(text, text), ia_difs(jsonb, jsonb, jsonb), ia_so_chaves(jsonb, jsonb) from public, anon, authenticated;
-- usadas dentro das políticas, que rodam com a permissão de quem consulta
revoke all on function sou_apontador(), regra_sim(text, uuid, boolean) from public, anon;
grant execute on function sou_apontador(), regra_sim(text, uuid, boolean) to authenticated;
revoke all on function campo_contexto(), campo_parametros(uuid, date), cadastro_pendencias(uuid), leitura_ia_iniciar(uuid, text, text, jsonb, text), leitura_ia_concluir(uuid, jsonb, jsonb, text, int, int, text),
  leitura_ia_aplicar(uuid, jsonb, text, uuid), leitura_ia_descartar(uuid), divergencia_revisar(uuid, text, text), divergencia_reabrir(uuid, text), divergencias(uuid, date, date) from public, anon;
grant execute on function campo_contexto(), campo_parametros(uuid, date), cadastro_pendencias(uuid), leitura_ia_iniciar(uuid, text, text, jsonb, text), leitura_ia_concluir(uuid, jsonb, jsonb, text, int, int, text),
  leitura_ia_aplicar(uuid, jsonb, text, uuid), leitura_ia_descartar(uuid), divergencia_revisar(uuid, text, text), divergencia_reabrir(uuid, text), divergencias(uuid, date, date) to authenticated;
