-- Fecha pontos atendidos em parte: acerto de diesel com o locador, colaborador transferido no ponto da obra de origem,
-- exclusão com motivo nos demais documentos e configuração do ponto com vigência.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. acerto de diesel: capacidade do tanque no cadastro e preço médio do litro nas compras dos últimos 90 dias
alter table equipamentos add column tanque_l numeric check (tanque_l > 0);
create function diesel_preco(p_obra uuid, p_data date) returns numeric
language sql stable security definer set search_path = public as $$
  select round(sum(i.quantidade * i.valor_unit) / nullif(sum(i.quantidade * coalesce(s.fator_conversao, 1)), 0), 4)
  from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
  where s.combustivel and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_data - 90 and p_data
    and meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
$$;
revoke execute on function diesel_preco(uuid, date) from public, anon;
grant execute on function diesel_preco(uuid, date) to authenticated;

-- 2. quem foi transferido continua na lista do ponto da obra de origem, até a véspera da transferência
create function ponto_transferidos(p_obra uuid, p_ini date, p_fim date)
returns table (id uuid, chapa text, nome text, funcao text, tipo text, admissao date, saiu_em date, equipe_id uuid)
language sql stable security definer set search_path = public as $$
  select distinct on (c.id) c.id, c.chapa, c.nome, f.nome, c.tipo, c.admissao, t.data,
         (select d.equipe_id from ponto_dias d where d.colaborador_id = c.id and d.obra_id = p_obra and d.equipe_id is not null order by d.data desc limit 1)
  from colab_transferencias t join colaboradores c on c.id = t.colaborador_id left join funcoes f on f.id = c.funcao_id
  where t.de_obra = p_obra and t.data > p_ini and c.obra_id <> p_obra and c.admissao <= p_fim
    and meu_perfil() in ('diretor','dp','adm','engenheiro') and acesso_pessoal(p_obra)
  order by c.id, t.data desc
$$;
revoke execute on function ponto_transferidos(uuid, date, date) from public, anon;
grant execute on function ponto_transferidos(uuid, date, date) to authenticated;

-- 3. exclusão com motivo nos demais documentos e cadastros que a tela deixa excluir (o registro e o motivo ficam na auditoria)
do $$
declare t text; lista text[] := array['fichas','chk','medicoes','planejamentos','projecoes','ocorrencias','ponto_extras','terc_itens','anexos_doc','colaboradores',
  'equipamentos','fornecedores','depositos','contrato_revisoes','alim_contratos','alim_excecoes','obras','equipes','lancamentos_custo','veiculos_terceiros','insumos','funcoes'];
begin
  foreach t in array lista loop
    if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = t and column_name = 'id' and data_type = 'uuid') then raise exception 'tabela % sem id uuid', t; end if;
    execute format('create trigger trg_excl_motivo before delete on %I for each row execute function fn_exclusao_motivo()', t);
  end loop;
end $$;
create or replace function excluir_com_motivo(p_tabela text, p_id uuid, p_motivo text) returns void
language plpgsql set search_path = public as $$
declare n int;
begin
  if not exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.' || quote_ident(p_tabela)) and g.tgname = 'trg_excl_motivo') then raise exception 'Tabela não permitida.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da exclusão.'; end if;
  perform set_config('app.motivo', 'Exclusão: ' || trim(p_motivo), true);
  execute format('delete from %I where id = $1', p_tabela) using p_id;
  get diagnostics n = row_count;
  perform set_config('app.motivo', '', true);
  if n = 0 then raise exception 'Registro não encontrado ou sem permissão para excluir.'; end if;
end $$;

-- 4. configuração do ponto com vigência: a mudança vale a partir de uma data; os dias anteriores seguem a configuração antiga
alter table ponto_config add column vigente_desde date;   -- data escolhida para a próxima mudança; vazio = vale para os períodos ainda abertos
create table ponto_config_vig (
  obra_id uuid not null references obras(id) on delete cascade,
  ate date not null,                       -- último dia em que esta configuração valeu
  cfg jsonb not null,
  por text default meu_nome(), em timestamptz not null default now(),
  primary key (obra_id, ate)
);
alter table ponto_config_vig enable row level security;
revoke all on ponto_config_vig from anon, public; grant select on ponto_config_vig to authenticated;
create policy sel on ponto_config_vig for select to authenticated using (eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id));
create function fn_ponto_config_vig() returns trigger language plpgsql security definer set search_path = public as $$
declare d date; u date;
begin
  if to_jsonb(new) - 'vigente_desde' = to_jsonb(old) - 'vigente_desde' then return new; end if;
  -- sem data informada, a mudança vale para os períodos ainda abertos: os já enviados, aprovados ou fechados seguem a configuração antiga
  d := coalesce(new.vigente_desde, (select max((select p.fim from ponto_periodo(new.obra_id, pp.competencia) p)) + 1 from ponto_periodos pp where pp.obra_id = new.obra_id and pp.status <> 'aberto'));
  if d is null then return new; end if;
  select max(ate) into u from ponto_config_vig where obra_id = new.obra_id;
  if u is not null and new.vigente_desde is null then d := greatest(d, u + 1); end if;
  if u is not null and u > d - 1 then raise exception 'A mudança não pode valer antes de %, data da última alteração da configuração.', to_char(u + 1, 'DD/MM/YYYY'); end if;
  if u is null or u < d - 1 then insert into ponto_config_vig (obra_id, ate, cfg) values (new.obra_id, d - 1, to_jsonb(old)); end if;
  return new;
end $$;
create trigger trg_vigencia before update on ponto_config for each row execute function fn_ponto_config_vig();
create function ponto_cfg(p_obra uuid, p_data date) returns ponto_config
language sql stable set search_path = public as $$
  select jsonb_populate_record(c, coalesce((select v.cfg - 'vigente_desde' from ponto_config_vig v where v.obra_id = p_obra and v.ate >= p_data order by v.ate limit 1), '{}'::jsonb))
  from ponto_config c where c.obra_id = p_obra
$$;
revoke execute on function ponto_cfg(uuid, date), fn_ponto_config_vig() from public, anon;
grant execute on function ponto_cfg(uuid, date) to authenticated;
select pg_temp._troca('fn_ponto_calc()'::regprocedure, 'select * into cfg from ponto_config where obra_id = new.obra_id;', 'cfg := ponto_cfg(new.obra_id, new.data);');
select pg_temp._troca('folha_calcular(uuid, date)'::regprocedure, 'from ponto_config k where k.obra_id = p_obra', 'from ponto_cfg(p_obra, (p_comp + interval ''1 month - 1 day'')::date) k');
select pg_temp._troca('folha_dsr_perdidos(uuid, uuid, date, date)'::regprocedure, 'from ponto_config k where k.obra_id = p_obra', 'from ponto_cfg(p_obra, p_fim) k');

-- 5. ponto de quem foi transferido: cada dia só pode ser lançado na obra em que o colaborador estava naquela data
create function fn_ponto_obra_do_dia() returns trigger language plpgsql security definer set search_path = public as $$
declare v_obra uuid;
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  select coalesce((select t.para_obra from colab_transferencias t where t.colaborador_id = new.colaborador_id and t.data <= new.data order by t.data desc, t.em desc limit 1),
                  (select t.de_obra from colab_transferencias t where t.colaborador_id = new.colaborador_id order by t.data, t.em limit 1)) into v_obra;
  if v_obra is not null and v_obra <> new.obra_id then
    raise exception 'Em % o colaborador estava em outra obra (%): o ponto desse dia é lançado lá.', to_char(new.data, 'DD/MM/YYYY'), (select codigo from obras where id = v_obra); end if;
  return new;
end $$;
create trigger trg_obra_do_dia before insert or update of data, obra_id, colaborador_id on ponto_dias for each row execute function fn_ponto_obra_do_dia();
revoke execute on function fn_ponto_obra_do_dia() from public, anon, authenticated;

-- 6. comparação entre duas versões salvas da projeção, serviço a serviço e recurso a recurso
create function projecao_recursos_mudancas(p_proj uuid) returns table (servico text, recurso text, campo text, antes text, depois text)
language sql stable security definer set search_path = public as $$
  with pj as (select * from projecoes where id = p_proj),
  ant as (select p.id from projecoes p, pj where p.obra_id = pj.obra_id and p.ano = pj.ano and p.status = 'salva' and p.numero < pj.numero order by p.numero desc limit 1),
  sa as (select * from projecao_servicos where projecao_id = (select id from ant)),
  sd as (select * from projecao_servicos where projecao_id = p_proj),
  ra as (select s.servico, s.unidade, coalesce(r.plan_recurso_id::text, r.cc || '|' || r.descricao) k, r.* from projecao_recursos r join sa s on s.id = r.projecao_servico_id),
  rd as (select s.servico, s.unidade, coalesce(r.plan_recurso_id::text, r.cc || '|' || r.descricao) k, r.* from projecao_recursos r join sd s on s.id = r.projecao_servico_id),
  s as (select coalesce(a.servico, d.servico) servico, a.id a_id, d.id d_id, a.incluido a_inc, d.incluido d_inc, a.producao_dia a_prod, d.producao_dia d_prod, a.quantidade a_qtd, d.quantidade d_qtd, a.faturamento a_fat, d.faturamento d_fat
        from sa a full join sd d on d.servico = a.servico and d.unidade = a.unidade),
  r as (select coalesce(a.servico, d.servico) servico, coalesce(d.descricao, a.descricao) recurso, a.id a_id, d.id d_id, a.incluido a_inc, d.incluido d_inc,
               a.preco a_preco, d.preco d_preco, a.quantidade a_qtd, d.quantidade d_qtd, a.coef a_coef, d.coef d_coef, a.meses a_meses, d.meses d_meses,
               a.quantidade * a.coef * a.preco a_tot, d.quantidade * d.coef * d.preco d_tot
        from ra a full join rd d on d.servico = a.servico and d.unidade = a.unidade and d.k = a.k),
  x as (
    select s.servico, null::text recurso, 'serviço incluído' campo, null::text antes, null::text depois, 1 o from s where s.a_id is null
    union all select s.servico, null, 'serviço retirado', null, null, 2 from s where s.d_id is null
    union all select s.servico, null, 'serviço na projeção', case when s.a_inc then 'sim' else 'não' end, case when s.d_inc then 'sim' else 'não' end, 3 from s where s.a_id is not null and s.d_id is not null and s.a_inc <> s.d_inc
    union all select s.servico, null, 'produção por dia', s.a_prod::text, s.d_prod::text, 4 from s where s.a_id is not null and s.d_id is not null and s.a_prod <> s.d_prod
    union all select s.servico, null, 'quantidade', s.a_qtd::text, s.d_qtd::text, 5 from s where s.a_id is not null and s.d_id is not null and s.a_qtd <> s.d_qtd
    union all select s.servico, null, 'faturamento', s.a_fat::text, s.d_fat::text, 6 from s where s.a_id is not null and s.d_id is not null and s.a_fat <> s.d_fat
    union all select r.servico, r.recurso, 'recurso incluído', null, r.d_tot::text, 7 from r where r.a_id is null
    union all select r.servico, r.recurso, 'recurso retirado', r.a_tot::text, null, 8 from r where r.d_id is null
    union all select r.servico, r.recurso, 'recurso na projeção', case when r.a_inc then 'sim' else 'não' end, case when r.d_inc then 'sim' else 'não' end, 9 from r where r.a_id is not null and r.d_id is not null and r.a_inc <> r.d_inc
    union all select r.servico, r.recurso, 'preço', r.a_preco::text, r.d_preco::text, 10 from r where r.a_id is not null and r.d_id is not null and r.a_preco <> r.d_preco
    union all select r.servico, r.recurso, 'quantidade', r.a_qtd::text, r.d_qtd::text, 11 from r where r.a_id is not null and r.d_id is not null and r.a_qtd <> r.d_qtd
    union all select r.servico, r.recurso, 'coeficiente', r.a_coef::text, r.d_coef::text, 12 from r where r.a_id is not null and r.d_id is not null and r.a_coef <> r.d_coef
    union all select r.servico, r.recurso, 'meses', r.a_meses::text, r.d_meses::text, 13 from r where r.a_id is not null and r.d_id is not null and r.a_meses <> r.d_meses)
  select x.servico, x.recurso, x.campo, x.antes, x.depois from x, pj
  where exists (select 1 from ant) and acesso_obra(pj.obra_id) and meu_perfil() in ('diretor','engenheiro','controller') order by x.servico, x.o, x.recurso
$$;
revoke execute on function projecao_recursos_mudancas(uuid) from public, anon;
grant execute on function projecao_recursos_mudancas(uuid) to authenticated;
