-- Rastreabilidade e travas: fornecedor e anexo dos lançamentos no RD, impostos com vigência que não alcança mês fechado,
-- auditoria nas tabelas que faltavam, destino físico obrigatório para insumo de estoque, cancelamento de avulso com motivo.

-- 1. v_custos: lançamentos de terceiros, caixa e alojamento mostram o fornecedor e o documento anexado
do $$ declare d text := pg_get_viewdef('v_custos'::regclass, false);
  de1 text := 'NULL::text AS fornecedor'; de2 text := 'NULL::text AS anexo_path';
begin
  if position(de1 in d) = 0 or position(de2 in d) = 0 then raise exception 'Trecho não encontrado em v_custos'; end if;
  execute 'create or replace view v_custos with (security_invoker = true) as ' ||
    replace(replace(d, de1, '(SELECT fo.razao FROM fornecedores fo WHERE fo.id = l.fornecedor_id) AS fornecedor'), de2, 'l.anexo_path');
end $$;

-- 2. o módulo de impostos vale a partir da primeira vigência cadastrada (antes disso segue o % do planejamento)
create or replace function imposto_pct(p_obra uuid, p_data date) returns numeric
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from imp_municipios where obra_id = p_obra and vigencia_ini <= p_data) then
    coalesce((select sum(participacao_pct / 100 * iss_aliquota * (1 - deducao_materiais_pct / 100)) from imp_municipios
              where obra_id = p_obra and vigencia_ini <= p_data and (vigencia_fim is null or vigencia_fim >= p_data)), 0)
    + coalesce((select sum(f.aliquota) from imp_federais f join obras o on o.tipo = f.tipo_obra and (f.regime = o.regime or (f.regime is null and not exists (select 1 from imp_federais f2 where f2.tipo_obra = o.tipo and f2.regime = o.regime)))
                where o.id = p_obra and f.vigencia_ini <= p_data and (f.vigencia_fim is null or f.vigencia_fim >= p_data)), 0)
  else coalesce((select imposto_pct from planejamentos where obra_id = p_obra and ano = extract(year from p_data) and status = 'aprovado'), 0) end
$$;

-- alíquota não muda mês fechado: só entra com vigência a partir do primeiro mês em aberto; a anterior só pode ser encerrada
create function fn_imp_vigencia_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare v_obra uuid; v_ult date; v_fim_ult date; o jsonb; n jsonb;
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  o := case when tg_op <> 'INSERT' then to_jsonb(old) end; n := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_obra := nullif(coalesce(n, o)->>'obra_id', '')::uuid;
  select max(competencia) into v_ult from fechamentos where status = 'fechado' and (v_obra is null or obra_id = v_obra);
  if v_ult is null then return coalesce(new, old); end if;
  v_fim_ult := (v_ult + interval '1 month - 1 day')::date;
  if tg_op = 'INSERT' then
    if (n->>'vigencia_ini')::date <= v_fim_ult then raise exception 'A vigência alcança % que já está fechado. Use uma vigência a partir do primeiro mês em aberto.', to_char(v_ult, 'MM/YYYY'); end if;
  elsif (o->>'vigencia_ini')::date <= v_fim_ult then      -- a linha já vale para mês fechado
    if tg_op = 'DELETE' then raise exception 'Esta alíquota já foi usada em mês fechado (até %) e não pode ser excluída. Encerre a vigência e cadastre a nova.', to_char(v_ult, 'MM/YYYY'); end if;
    if (n - 'vigencia_fim') is distinct from (o - 'vigencia_fim') or ((n->>'vigencia_fim') is not null and (n->>'vigencia_fim')::date < v_fim_ult) then
      raise exception 'Esta alíquota já foi usada em mês fechado (até %). Só é possível encerrar a vigência (fim a partir de %) e cadastrar a nova.', to_char(v_ult, 'MM/YYYY'), to_char(v_fim_ult, 'DD/MM/YYYY'); end if;
  elsif tg_op = 'UPDATE' and (n->>'vigencia_ini')::date <= v_fim_ult then
    raise exception 'A vigência alcança % que já está fechado. Use uma vigência a partir do primeiro mês em aberto.', to_char(v_ult, 'MM/YYYY');
  end if;
  return coalesce(new, old);
end $$;
create trigger trg_vigencia before insert or update or delete on imp_municipios for each row execute function fn_imp_vigencia_guard();
create trigger trg_vigencia before insert or update or delete on imp_federais for each row execute function fn_imp_vigencia_guard();
create trigger trg_vigencia before insert or update or delete on imp_retencoes for each row execute function fn_imp_vigencia_guard();

-- 3. auditoria nas tabelas que faltavam
create trigger trg_audit after insert or update or delete on equip_alocacoes for each row execute function fn_audit();
create trigger trg_audit after insert or update or delete on fin_extrato for each row execute function fn_audit();
create trigger trg_audit after insert or update or delete on chk_fotos for each row execute function fn_audit();

-- 4. título avulso: cancelamento com motivo, e nunca exclusão
alter table fin_avulsos add column cancelado_motivo text, add column cancelado_por text, add column cancelado_em timestamptz;
create function fn_avulso_cancel() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then raise exception 'Título não é excluído: cancele informando o motivo.'; end if;
  if new.cancelado and not old.cancelado then
    if coalesce(trim(new.cancelado_motivo), '') = '' then raise exception 'Informe o motivo do cancelamento.'; end if;
    new.cancelado_por := meu_nome(); new.cancelado_em := now();
  elsif old.cancelado then raise exception 'Título cancelado não pode ser alterado.';
  end if;
  return new;
end $$;
create trigger trg_cancel before update or delete on fin_avulsos for each row execute function fn_avulso_cancel();

revoke execute on function fn_imp_vigencia_guard(), fn_avulso_cancel() from public, anon, authenticated;

-- 5. insumo de estoque precisa de destino físico (depósito ou equipamento) para a compra seguir
create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('compra_transicao(uuid, text, text)',
  'if n = 0 then raise exception ''Inclua ao menos um item.''; end if;',
  'if n = 0 then raise exception ''Inclua ao menos um item.''; end if;
    if exists (select 1 from compra_itens ci join insumos s on s.id = ci.insumo_id where ci.compra_id = p_id and s.estoque and ci.deposito_id is null and ci.equipamento_id is null) then
      raise exception ''Há insumo de estoque sem destino físico. Informe o depósito (ou o equipamento, quando vai direto para ele) em cada item de estoque.''; end if;');
