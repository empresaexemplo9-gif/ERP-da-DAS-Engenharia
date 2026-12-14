-- ERP DAS Engenharia · regras de negócio: auditoria, bloqueios, fluxos e visões

-- ---------------------------------------------------------------- auditoria
create function fn_audit() returns trigger
language plpgsql security definer set search_path = public as $$
declare a jsonb; d jsonb;
begin
  if tg_op <> 'INSERT' then a := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then d := to_jsonb(new); end if;
  insert into auditoria (tabela, registro_id, obra_id, acao, usuario, usuario_nome, antes, depois, motivo)
  values (tg_table_name,
          coalesce(d->>'id', a->>'id', d->>'user_id', a->>'user_id'),
          nullif(coalesce(d->>'obra_id', a->>'obra_id'), '')::uuid,
          tg_op, auth.uid(), meu_nome(), a, d,
          nullif(current_setting('app.motivo', true), ''));
  return coalesce(new, old);
end $$;

do $$ declare t text; begin
  foreach t in array array['perfis','usuario_obras','obras','contrato_itens','contrato_revisoes','contrato_qtd','equipamentos',
    'planejamentos','producao','equip_apontamentos','medicoes','medicao_itens','compras','compra_itens',
    'lancamentos_custo','fechamentos','projecoes'] loop
    execute format('create trigger trg_audit after insert or update or delete on %I for each row execute function fn_audit()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- período fechado
create function mes_fechado(o uuid, d date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from fechamentos
                 where obra_id = o and competencia = date_trunc('month', d)::date and status = 'fechado')
$$;

-- Mês fechado não aceita lançamento nem alteração; só o diretor, por RPC com motivo.
create function fn_bloqueia_fechado() returns trigger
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
  if fechado and not (meu_perfil() = 'diretor' and em_rpc()
                      and coalesce(current_setting('app.motivo', true), '') <> '') then
    raise exception 'Mês fechado: alteração só pelo diretor, com justificativa (reabra o mês ou use a reclassificação).';
  end if;
  return coalesce(new, old);
end $$;

create trigger trg_fechado before insert or update or delete on producao
  for each row execute function fn_bloqueia_fechado('data');
create trigger trg_fechado before insert or update or delete on equip_apontamentos
  for each row execute function fn_bloqueia_fechado('data');
create trigger trg_fechado before insert or update or delete on lancamentos_custo
  for each row execute function fn_bloqueia_fechado('data');
create trigger trg_fechado before insert or update or delete on medicoes
  for each row execute function fn_bloqueia_fechado('competencia');

-- ---------------------------------------------------------------- compras: edição e status
create function fn_compra_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if tg_op = 'INSERT' then
    if new.status <> 'rascunho' then raise exception 'Compra nasce como rascunho.'; end if;
    if mes_fechado(new.obra_id, new.data_emissao) then
      raise exception 'Mês fechado: não aceita nova compra com esta data de emissão.'; end if;
    return new;
  end if;
  if old.status not in ('rascunho','devolvida') then
    raise exception 'Compra em "%" não pode ser editada.', old.status; end if;
  if tg_op = 'DELETE' then raise exception 'Exclusão é lógica: cancele a compra com motivo.'; end if;
  if new.status is distinct from old.status then
    raise exception 'A situação da compra só muda pelo fluxo de aprovação.'; end if;
  if mes_fechado(new.obra_id, new.data_emissao) or mes_fechado(old.obra_id, old.data_emissao) then
    raise exception 'Mês fechado: alteração só pelo diretor, com justificativa.'; end if;
  return new;
end $$;
create trigger trg_compra_guard before insert or update or delete on compras
  for each row execute function fn_compra_guard();

create function fn_compra_filho_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare c compras;
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  select * into c from compras where id = coalesce(new.compra_id, old.compra_id);
  if c.status not in ('rascunho','devolvida') then
    raise exception 'Compra em "%" não pode ser editada.', c.status; end if;
  if mes_fechado(c.obra_id, c.data_emissao) then
    raise exception 'Mês fechado: alteração só pelo diretor, com justificativa.'; end if;
  return coalesce(new, old);
end $$;
create trigger trg_guard before insert or update or delete on compra_itens
  for each row execute function fn_compra_filho_guard();
create trigger trg_guard before insert or update or delete on compra_parcelas
  for each row execute function fn_compra_filho_guard();

create function compra_transicao(p_id uuid, p_acao text, p_motivo text default null) returns text
language plpgsql security definer set search_path = public as $$
declare c compras; p perfil_t := meu_perfil(); novo text; tot numeric; n int;
begin
  select * into c from compras where id = p_id for update;
  if not found or not acesso_obra(c.obra_id) then raise exception 'Compra não encontrada.'; end if;
  if p_acao in ('devolver','cancelar') and coalesce(trim(p_motivo), '') = '' then
    raise exception 'Informe o motivo.'; end if;

  if p_acao = 'enviar' and c.status in ('rascunho','devolvida') and p in ('controller','adm','engenheiro','diretor') then
    select count(*), coalesce(sum(valor_total), 0) into n, tot from compra_itens where compra_id = p_id;
    if n = 0 then raise exception 'Inclua ao menos um item.'; end if;
    if c.anexo_path is null then raise exception 'Sem o arquivo da NF anexado a compra não segue para aprovação.'; end if;
    if not exists (select 1 from compra_parcelas where compra_id = p_id) then
      raise exception 'Informe as parcelas e vencimentos.'; end if;
    if (select round(sum(valor), 2) from compra_parcelas where compra_id = p_id) <> round(tot, 2) then
      raise exception 'A soma das parcelas difere do total dos itens.'; end if;
    novo := 'aguardando_engenheiro';
  elsif p_acao = 'aprovar' and c.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then
    novo := 'aguardando_diretor';
  elsif p_acao = 'aprovar' and c.status = 'aguardando_diretor' and p = 'diretor' then
    novo := 'aprovada';
  elsif p_acao = 'devolver' and ((c.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor'))
                              or (c.status = 'aguardando_diretor' and p = 'diretor')) then
    novo := 'devolvida';
  elsif p_acao = 'cancelar' and c.status in ('rascunho','devolvida') and p in ('controller','adm','engenheiro','diretor') then
    novo := 'cancelada';
  elsif p_acao = 'programar' and c.status = 'aprovada' and p in ('financeiro','diretor') then
    novo := 'programada';
  elsif p_acao = 'pagar' and c.status = 'programada' and p in ('financeiro','diretor') then
    novo := 'paga';
  else
    raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, c.status;
  end if;

  if novo = 'cancelada' and mes_fechado(c.obra_id, c.data_emissao) and p <> 'diretor' then
    raise exception 'Mês fechado: cancelamento só pelo diretor.'; end if;

  perform set_config('app.rpc', '1', true);
  perform set_config('app.motivo', coalesce(p_motivo, ''), true);
  update compras set status = novo, motivo = coalesce(p_motivo, motivo) where id = p_id;
  if novo = 'paga' then
    update compra_parcelas set pago_em = coalesce(pago_em, current_date) where compra_id = p_id;
  end if;
  insert into compra_eventos (compra_id, de, para, usuario, usuario_nome, motivo)
  values (p_id, c.status, novo, auth.uid(), meu_nome(), p_motivo);
  perform set_config('app.rpc', '', true);
  perform set_config('app.motivo', '', true);
  return novo;
end $$;

-- reclassificação com justificativa (seção 7.5); em mês fechado, só o diretor
create function reclassificar_item(p_item uuid, p_servico text, p_cc text, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare c compras; p perfil_t := meu_perfil();
begin
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Justificativa obrigatória.'; end if;
  select co.* into c from compras co join compra_itens i on i.compra_id = co.id where i.id = p_item;
  if not found or not acesso_obra(c.obra_id) then raise exception 'Item não encontrado.'; end if;
  if p not in ('controller','engenheiro','diretor') then raise exception 'Perfil sem permissão para reclassificar.'; end if;
  if mes_fechado(c.obra_id, c.data_emissao) and p <> 'diretor' then
    raise exception 'Mês fechado: só o diretor pode reclassificar.'; end if;
  perform set_config('app.rpc', '1', true);
  perform set_config('app.motivo', p_motivo, true);
  update compra_itens set servico = p_servico, cc = p_cc where id = p_item;
  perform set_config('app.rpc', '', true);
  perform set_config('app.motivo', '', true);
end $$;

-- ---------------------------------------------------------------- planejamento congelado
create function fn_plan_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null and new.status <> 'rascunho' then raise exception 'Planejamento nasce como rascunho.'; end if;
    return new;
  end if;
  if old.status = 'aprovado' then
    raise exception 'Planejamento aprovado está congelado e não pode ser alterado nem excluído.'; end if;
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    raise exception 'A situação do planejamento só muda pelo fluxo de aprovação.'; end if;
  if old.status <> 'rascunho' then raise exception 'Planejamento enviado para aprovação não pode ser editado.'; end if;
  return coalesce(new, old);
end $$;
create trigger trg_plan_guard before insert or update or delete on planejamentos
  for each row execute function fn_plan_guard();

create function fn_plan_filho_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare st text; pid uuid; r record;
begin
  r := coalesce(new, old);
  if tg_table_name = 'plan_servicos' then pid := r.plan_id;
  else select plan_id into pid from plan_servicos where id = r.plan_servico_id; end if;
  select status into st from planejamentos where id = pid;
  if st is null then return r; end if;  -- exclusão em cascata do próprio planejamento
  if st = 'aprovado' then raise exception 'Planejamento aprovado está congelado.'; end if;
  if st <> 'rascunho' and auth.uid() is not null and not em_rpc() then
    raise exception 'Planejamento enviado para aprovação não pode ser editado.'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on plan_servicos for each row execute function fn_plan_filho_guard();
create trigger trg_guard before insert or update or delete on plan_recursos for each row execute function fn_plan_filho_guard();
create trigger trg_guard before insert or update or delete on plan_dist for each row execute function fn_plan_filho_guard();

create function plan_transicao(p_id uuid, p_acao text) returns text
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; p perfil_t := meu_perfil(); novo text;
begin
  select * into pl from planejamentos where id = p_id for update;
  if not found or not acesso_obra(pl.obra_id) then raise exception 'Planejamento não encontrado.'; end if;
  if p_acao = 'enviar' and pl.status = 'rascunho' and p in ('engenheiro','diretor') then novo := 'enviado';
  elsif p_acao = 'devolver' and pl.status = 'enviado' and p = 'diretor' then novo := 'rascunho';
  elsif p_acao = 'aprovar' and pl.status = 'enviado' and p = 'diretor' then
    if exists (select 1 from planejamentos where obra_id = pl.obra_id and ano = pl.ano and status = 'aprovado') then
      raise exception 'Já existe planejamento aprovado para esta obra em %.', pl.ano; end if;
    novo := 'aprovado';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, pl.status;
  end if;
  perform set_config('app.rpc', '1', true);
  update planejamentos set status = novo,
    aprovado_por = case when novo = 'aprovado' then meu_nome() end,
    aprovado_em  = case when novo = 'aprovado' then now() end
  where id = p_id;
  perform set_config('app.rpc', '', true);
  return novo;
end $$;

create function plan_duplicar(p_id uuid, p_nome text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare pl planejamentos; nid uuid; s record; nsid uuid;
begin
  select * into pl from planejamentos where id = p_id;
  if not found or not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro','diretor') then
    raise exception 'Sem permissão para duplicar.'; end if;
  insert into planejamentos (obra_id, ano, versao, nome, fator_dias, adm_central_pct, imposto_pct, obs)
  values (pl.obra_id, pl.ano,
          (select max(versao) + 1 from planejamentos where obra_id = pl.obra_id and ano = pl.ano),
          coalesce(nullif(trim(p_nome), ''), pl.nome || ' (cópia)'),
          pl.fator_dias, pl.adm_central_pct, pl.imposto_pct, pl.obs)
  returning id into nid;
  for s in select * from plan_servicos where plan_id = p_id loop
    insert into plan_servicos (plan_id, servico, unidade, quantidade, producao_dia, faturamento)
    values (nid, s.servico, s.unidade, s.quantidade, s.producao_dia, s.faturamento) returning id into nsid;
    insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses)
      select nsid, cc, tipo, descricao, base, quantidade, coef, preco, meses from plan_recursos where plan_servico_id = s.id;
    insert into plan_dist (plan_servico_id, mes, pct_custo, pct_fat)
      select nsid, mes, pct_custo, pct_fat from plan_dist where plan_servico_id = s.id;
  end loop;
  return nid;
end $$;

-- ---------------------------------------------------------------- medição do cliente
create function fn_medicao_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare m medicoes;
begin
  if auth.uid() is null or em_rpc() then return coalesce(new, old); end if;
  if tg_table_name = 'medicoes' then
    if tg_op = 'INSERT' then
      if new.status <> 'previa' then raise exception 'Medição nasce como prévia.'; end if;
      return new;
    end if;
    if old.status = 'aprovada' then raise exception 'Medição aprovada não pode ser alterada.'; end if;
    if tg_op = 'UPDATE' and new.status is distinct from old.status then
      raise exception 'A medição só é aprovada pelo fluxo.'; end if;
  else
    select * into m from medicoes where id = coalesce(new.medicao_id, old.medicao_id);
    if m.status = 'aprovada' then raise exception 'Medição aprovada não pode ser alterada.'; end if;
    if mes_fechado(m.obra_id, m.competencia) then raise exception 'Mês fechado.'; end if;
  end if;
  return coalesce(new, old);
end $$;
create trigger trg_guard before insert or update or delete on medicoes for each row execute function fn_medicao_guard();
create trigger trg_guard before insert or update or delete on medicao_itens for each row execute function fn_medicao_guard();

create function medicao_aprovar(p_id uuid, p_nf text, p_nf_data date) returns void
language plpgsql security definer set search_path = public as $$
declare m medicoes;
begin
  select * into m from medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) then raise exception 'Medição não encontrada.'; end if;
  if meu_perfil() not in ('engenheiro','diretor') then raise exception 'Só engenheiro ou diretor aprova a medição.'; end if;
  if m.status <> 'previa' then raise exception 'Medição já aprovada.'; end if;
  if mes_fechado(m.obra_id, m.competencia) then raise exception 'Mês fechado.'; end if;
  perform set_config('app.rpc', '1', true);
  update medicoes set status = 'aprovada', nf_numero = p_nf, nf_data = p_nf_data,
         aprovado_por = meu_nome(), aprovado_em = now() where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;

-- ---------------------------------------------------------------- visões (respeitam RLS de quem consulta)
create view v_plan_recursos with (security_invoker = true) as
select r.id, s.plan_id, r.plan_servico_id, s.servico, r.cc, r.tipo, r.descricao, r.base,
       r.quantidade, r.coef, r.preco, r.meses,
       r.quantidade * r.coef * r.preco as custo_base,
       round(case r.base
         when 'dia'     then r.quantidade * r.coef * r.preco * coalesce(s.quantidade / nullif(s.producao_dia, 0), 0)
         when 'unidade' then r.quantidade * r.coef * r.preco * s.quantidade
         else                r.quantidade * r.coef * r.preco * r.meses end, 2) as custo_total,
       round(case r.base
         when 'dia'     then r.quantidade * r.coef * r.preco * 30 / p.fator_dias
         when 'unidade' then r.quantidade * r.coef * r.preco * s.producao_dia * 30 / p.fator_dias
         else                r.quantidade * r.coef * r.preco end, 2) as custo_30d
from plan_recursos r
join plan_servicos s on s.id = r.plan_servico_id
join planejamentos p on p.id = s.plan_id;

create view v_plan_servicos with (security_invoker = true) as
select s.*, p.obra_id, p.ano, p.status, p.fator_dias,
       coalesce(s.quantidade / nullif(s.producao_dia, 0), 0) as dias_trab,
       coalesce(s.quantidade / nullif(s.producao_dia, 0), 0) * p.fator_dias as dias_corridos,
       s.producao_dia * 30 / p.fator_dias as producao_30d,
       coalesce((select sum(custo_total) from v_plan_recursos r where r.plan_servico_id = s.id), 0) as custo_total
from plan_servicos s join planejamentos p on p.id = s.plan_id;

-- quantidade vigente = última revisão aprovada pelo cliente (maior número com data de aprovação)
create view v_saldo_itens with (security_invoker = true) as
select i.id as item_id, i.obra_id, i.codigo, i.descricao, i.unidade, i.preco_unit, i.servico,
       rv.nome as revisao,
       coalesce(q.quantidade, 0) as qtd_contrato,
       coalesce(ex.q, 0) as executado,
       coalesce(md.q, 0) as medido,
       coalesce(pv.q, 0) as em_previa,
       coalesce(ex.q, 0) - coalesce(md.q, 0) as aguardando_medicao,
       coalesce(q.quantidade, 0) - coalesce(ex.q, 0) as a_executar,
       coalesce(q.quantidade, 0) - coalesce(md.q, 0) as saldo_a_medir
from contrato_itens i
left join lateral (select r.id, r.nome from contrato_revisoes r
                   where r.obra_id = i.obra_id and r.data_aprovacao is not null
                   order by r.numero desc limit 1) rv on true
left join contrato_qtd q on q.revisao_id = rv.id and q.item_id = i.id
left join lateral (select sum(quantidade) q from producao p where p.item_id = i.id) ex on true
left join lateral (select sum(mi.quantidade) q from medicao_itens mi join medicoes m on m.id = mi.medicao_id
                   where mi.item_id = i.id and m.status = 'aprovada') md on true
left join lateral (select sum(mi.quantidade) q from medicao_itens mi join medicoes m on m.id = mi.medicao_id
                   where mi.item_id = i.id and m.status = 'previa') pv on true;

create view v_custos with (security_invoker = true) as
select i.id::text as id, c.obra_id, date_trunc('month', c.data_emissao)::date as competencia, c.data_emissao as data,
       i.servico, i.cc, 'compra'::text as origem, i.descricao, f.razao as fornecedor,
       c.tipo_doc || ' ' || c.numero as documento, i.quantidade, i.valor_unit, i.valor_total as valor,
       c.status in ('aguardando_engenheiro','aguardando_diretor','devolvida') as pendente,
       c.status, c.id as compra_id, c.anexo_path, c.criado_por_nome as lancado_por
from compra_itens i
join compras c on c.id = i.compra_id
join fornecedores f on f.id = c.fornecedor_id
where c.status not in ('rascunho','cancelada')
union all
select l.id::text, l.obra_id, date_trunc('month', l.data)::date, l.data, l.servico, l.cc, l.origem, l.descricao,
       null, l.ref, l.quantidade, l.valor_unit, l.valor, false, null, null, null, l.criado_por_nome
from lancamentos_custo l where not l.cancelado;

create view v_faturamento with (security_invoker = true) as
select m.id as medicao_id, m.obra_id, m.competencia, m.status, m.nf_numero,
       coalesce(round(sum(mi.quantidade * i.preco_unit) * (1 - o.desagio_pct / 100), 2), 0) as valor
from medicoes m
join obras o on o.id = m.obra_id
left join medicao_itens mi on mi.medicao_id = m.id
left join contrato_itens i on i.id = mi.item_id
group by m.id, o.desagio_pct;

-- ---------------------------------------------------------------- medição mensal de equipamentos → custo
create function equip_fechar_medicao(p_obra uuid, p_comp date) returns int
language plpgsql security definer set search_path = public as $$
declare ini date := date_trunc('month', p_comp)::date; fim date := (date_trunc('month', p_comp) + interval '1 month - 1 day')::date;
        r record; n int := 0; v numeric; q numeric; tot_h numeric;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('adm_equip','engenheiro','diretor') then
    raise exception 'Sem permissão para fechar a medição de equipamentos.'; end if;
  if mes_fechado(p_obra, ini) then raise exception 'Mês fechado.'; end if;
  perform set_config('app.rpc', '1', true);
  delete from lancamentos_custo where obra_id = p_obra and origem = 'equipamento' and data = fim and ref like 'MED-EQ %';
  for r in
    select e.id, e.codigo, e.descricao, e.valor, e.valor_unidade, e.garantia_horas, e.cc, e.propriedade, a.servico,
           sum(a.horas_trab) h, count(distinct a.data) d,
           sum(sum(a.horas_trab)) over (partition by e.id) h_eq
    from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id
    where a.obra_id = p_obra and a.data between ini and fim
    group by e.id, a.servico
  loop
    if r.valor_unidade = 'hora' then
      tot_h := greatest(r.h_eq, r.garantia_horas);            -- paga o maior entre horas e garantia
      q := case when r.h_eq > 0 then tot_h * r.h / r.h_eq else 0 end;
    elsif r.valor_unidade = 'dia' then q := r.d;
    else q := case when r.h_eq > 0 then r.h / r.h_eq else 0 end;  -- mensal rateado pelas horas por serviço
    end if;
    v := round(q * r.valor, 2);
    if v > 0 then
      insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, quantidade, valor_unit, valor, ref)
      values (p_obra, fim, r.servico, r.cc, 'equipamento',
              r.codigo || ' · ' || r.descricao || case when r.propriedade = 'proprio' then ' (aluguel interno)' else ' (locação)' end,
              round(q, 2), r.valor, v, 'MED-EQ ' || to_char(ini, 'MM/YYYY'));
      n := n + 1;
    end if;
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;

-- ---------------------------------------------------------------- fechamento do mês
create function resultado_mes(p_obra uuid, p_comp date) returns jsonb
language sql stable security definer set search_path = public as $$
  with fat as (select coalesce(sum(valor), 0) v from v_faturamento where obra_id = p_obra and competencia = p_comp),
       cus as (select coalesce(sum(valor), 0) v from v_custos where obra_id = p_obra and competencia = p_comp),
       pl as (select adm_central_pct a, imposto_pct i from planejamentos
              where obra_id = p_obra and ano = extract(year from p_comp) and status = 'aprovado')
  select jsonb_build_object(
    'faturamento', fat.v,
    'custo_lancado', cus.v,
    'adm_central', round(fat.v * coalesce((select a from pl), 0) / 100, 2),
    'impostos',    round(fat.v * coalesce((select i from pl), 0) / 100, 2),
    'custo', cus.v + round(fat.v * coalesce((select a from pl), 0) / 100, 2) + round(fat.v * coalesce((select i from pl), 0) / 100, 2))
  from fat, cus
  where auth.uid() is null or (acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller'))
$$;

create function fechar_mes(p_obra uuid, p_comp date) returns void
language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('engenheiro','diretor') then
    raise exception 'Só o engenheiro da obra ou o diretor fecha o mês.'; end if;
  if mes_fechado(p_obra, c) then raise exception 'Mês já está fechado.'; end if;
  insert into fechamentos (obra_id, competencia, status, fechado_por, fechado_em, snapshot)
  values (p_obra, c, 'fechado', meu_nome(), now(), resultado_mes(p_obra, c))
  on conflict (obra_id, competencia) do update
    set status = 'fechado', fechado_por = excluded.fechado_por, fechado_em = excluded.fechado_em,
        snapshot = coalesce(fechamentos.snapshot, excluded.snapshot);  -- preserva a versão fechada original
end $$;

create function reabrir_mes(p_obra uuid, p_comp date, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor pode reabrir um mês.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Justificativa obrigatória.'; end if;
  perform set_config('app.motivo', p_motivo, true);
  update fechamentos set status = 'reaberto', reaberto_por = meu_nome(), reaberto_em = now(), motivo_reabertura = p_motivo
  where obra_id = p_obra and competencia = date_trunc('month', p_comp)::date and status = 'fechado';
  if not found then raise exception 'Mês não está fechado.'; end if;
  perform set_config('app.motivo', '', true);
end $$;

-- ---------------------------------------------------------------- projeção versionada
create function fn_projecao_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare st text; r record;
begin
  r := coalesce(new, old);
  if tg_table_name = 'projecoes' then
    if tg_op <> 'INSERT' and old.status = 'salva' then
      raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
    if auth.uid() is not null and not em_rpc() and
       ((tg_op = 'INSERT' and new.status <> 'rascunho') or (tg_op = 'UPDATE' and new.status is distinct from old.status)) then
      raise exception 'Use "Salvar projeção".'; end if;
    return r;
  end if;
  select status into st from projecoes where id = r.projecao_id;
  if st is null then return r; end if;
  if st = 'salva' then raise exception 'Projeção salva fica registrada e não pode mais ser alterada.'; end if;
  if auth.uid() is not null and not em_rpc() and
     (tg_op <> 'UPDATE' or old.realizado or new.realizado) then
    raise exception 'Meses realizados vêm do fechamento e não são editáveis na projeção.'; end if;
  return r;
end $$;
create trigger trg_guard before insert or update or delete on projecoes for each row execute function fn_projecao_guard();
create trigger trg_guard before insert or update or delete on projecao_meses for each row execute function fn_projecao_guard();

create function projecao_nova(p_obra uuid, p_ano int) returns uuid
language plpgsql security definer set search_path = public as $$
declare nid uuid; ant uuid; m int; c date; res jsonb; pl uuid; vc numeric; vf numeric;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('engenheiro','diretor') then
    raise exception 'Só o engenheiro da obra ou o diretor cria projeção.'; end if;
  if exists (select 1 from projecoes where obra_id = p_obra and ano = p_ano and status = 'rascunho') then
    raise exception 'Já existe uma projeção em rascunho.'; end if;
  select id into pl from planejamentos where obra_id = p_obra and ano = p_ano and status = 'aprovado';
  if pl is null then raise exception 'Não há planejamento aprovado para %.', p_ano; end if;
  select id into ant from projecoes where obra_id = p_obra and ano = p_ano and status = 'salva' order by numero desc limit 1;
  perform set_config('app.rpc', '1', true);
  insert into projecoes (obra_id, ano, numero)
  values (p_obra, p_ano, coalesce((select max(numero) from projecoes where obra_id = p_obra and ano = p_ano), 0) + 1)
  returning id into nid;
  for m in 1..12 loop
    c := make_date(p_ano, m, 1);
    if mes_fechado(p_obra, c) then
      res := resultado_mes(p_obra, c);
      insert into projecao_meses values (nid, m, (res->>'custo')::numeric, (res->>'faturamento')::numeric, true);
    elsif ant is not null then
      insert into projecao_meses select nid, m, custo, faturamento, false from projecao_meses where projecao_id = ant and mes = m;
    else
      select coalesce(sum(s.custo_total * d.pct_custo / 100), 0), coalesce(sum(s.faturamento * d.pct_fat / 100), 0)
        into vc, vf from v_plan_servicos s join plan_dist d on d.plan_servico_id = s.id where s.plan_id = pl and d.mes = m;
      insert into projecao_meses values (nid, m, round(vc, 2), round(vf, 2), false);
    end if;
  end loop;
  perform set_config('app.rpc', '', true);
  return nid;
end $$;

create function projecao_salvar(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pj projecoes;
begin
  select * into pj from projecoes where id = p_id for update;
  if not found or not acesso_obra(pj.obra_id) or meu_perfil() not in ('engenheiro','diretor') then
    raise exception 'Sem permissão.'; end if;
  if pj.status = 'salva' then raise exception 'Projeção já está salva.'; end if;
  perform set_config('app.rpc', '1', true);
  update projecoes set status = 'salva', salvo_em = now() where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;

-- ---------------------------------------------------------------- liberação de usuários (diretor)
create function usuario_definir(p_user uuid, p_perfil perfil_t, p_nome text, p_obras uuid[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if meu_perfil() <> 'diretor' then raise exception 'Só o diretor gerencia usuários.'; end if;
  if p_user = auth.uid() and p_perfil <> 'diretor' then raise exception 'Você não pode remover o seu próprio perfil de diretor.'; end if;
  update perfis set perfil = p_perfil, nome = coalesce(nullif(trim(p_nome), ''), nome) where user_id = p_user;
  delete from usuario_obras where user_id = p_user and not (obra_id = any(coalesce(p_obras, '{}')));
  insert into usuario_obras select p_user, o from unnest(coalesce(p_obras, '{}')) o on conflict do nothing;
end $$;
