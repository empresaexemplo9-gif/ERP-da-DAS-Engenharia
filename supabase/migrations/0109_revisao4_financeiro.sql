-- Correções da 4ª revisão independente: financeiro, contábil e impostos.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. estorno de baixa parcial com o título já quitado: primeiro estorna a quitação (senão o título fica "pago" por menos do que vale)
select pg_temp._troca('fin_estornar(text, text, text)'::regprocedure, 'delete from fin_parciais where origem = p_origem',
  'if (select f.situacao from fin_titulos(null) f where f.origem = p_origem and f.origem_id = split_part(p_id, ''#'', 1)) = ''pago'' then
      raise exception ''Este título já foi quitado. Estorne primeiro a baixa final e, depois, a parcial.''; end if;
    delete from fin_parciais where origem = p_origem');
-- 12. estorno de compra que foi paga sem passar pela programação: volta para "aprovada" (só fica "programada" se alguma parcela estiver programada)
select pg_temp._troca('fin_estornar(text, text, text)'::regprocedure, 'update compras set status = ''programada'' where id = cid and status = ''paga'';',
  'update compras set status = case when exists (select 1 from fin_estado e join compra_parcelas p on p.id::text = e.origem_id
        where e.origem = ''compra'' and p.compra_id = cid and e.programado_para is not null) then ''programada'' else ''aprovada'' end
    where id = cid and status = ''paga'';');

-- 4. baixa: o valor pago tem de fechar com o título (saldo + juros + multa − desconto), com tolerância de 1 centavo
select pg_temp._troca('fin_baixar(text, text, date, uuid, numeric, numeric, numeric, numeric, text)'::regprocedure, 'perform set_config(''app.rpc'', ''1'', true);
  insert into fin_estado',
  'if least(coalesce(p_juros, 0), coalesce(p_multa, 0), coalesce(p_desconto, 0)) < 0 then raise exception ''Juros, multa e desconto não podem ser negativos.''; end if;
  if abs(p_valor - (t.valor + coalesce(p_juros, 0) + coalesce(p_multa, 0) - coalesce(p_desconto, 0))) > 0.01 then
    raise exception ''O valor informado (%) não fecha com o título: saldo de % + juros e multa − desconto = %. Para pagar ou receber só uma parte, use a baixa parcial.'',
      p_valor, t.valor, t.valor + coalesce(p_juros, 0) + coalesce(p_multa, 0) - coalesce(p_desconto, 0); end if;
  perform set_config(''app.rpc'', ''1'', true);
  insert into fin_estado');

-- 2 e 3. arquivo de pagamento: boleto, dinheiro e débito em conta não entram; o que já foi num arquivo (sem rejeição do banco) só volta com "reenviar"
do $$
declare d text := pg_get_functiondef('fin_remessa_gerar(uuid, date)'::regprocedure); de text[]; para text[]; i int;
begin
  de := array[
    'fin_remessa_gerar(p_conta uuid, p_data date)',
    'with t as (select * from fin_titulos(null) f where f.tipo = ''pagar'' and f.situacao = ''programado'' and f.programado_para = p_data and f.conta_id = p_conta),',
    'in (11, 14) ok from det d)',
    'from cls where ok), ''[]''),',
    'from cls where not ok
           union all'];
  para := array[
    'fin_remessa_gerar(p_conta uuid, p_data date, p_reenviar boolean DEFAULT false)',
    'with t0 as (select * from fin_titulos(null) f where f.tipo = ''pagar'' and f.situacao = ''programado'' and f.programado_para = p_data and f.conta_id = p_conta),
  t as (select * from t0 where coalesce(t0.forma, '''') not in (''Boleto'', ''Dinheiro'', ''Débito em conta'')),',
    'in (11, 14) ok, ant.sequencial ant from det d
          left join lateral (   -- último arquivo em que o pagamento foi, se o banco não o rejeitou
            select u.sequencial from (select rm.id, rm.sequencial from fin_remessas rm, jsonb_array_elements(rm.itens) i
                                      where i->>''origem'' = d.origem and i->>''origem_id'' = d.origem_id order by rm.gerado_em desc, rm.sequencial desc limit 1) u
            where not exists (select 1 from fin_retornos rt, jsonb_array_elements(rt.resultado) e
                              where e->>''remessa'' = u.id::text and e->>''resultado'' = ''rejeitado'' and upper(e->>''chave'') = fin_remessa_chave(d.origem, d.origem_id))
            ) ant on not coalesce(p_reenviar, false))',
    'from cls where ok and ant is null), ''[]''),',
    'from cls where not ok
           union all
           select jsonb_build_object(''descricao'', nome || '' · '' || ref, ''valor'', valor, ''motivo'', ''Já enviado no arquivo nº '' || ant, ''reenviar'', true) from cls where ok and ant is not null
           union all
           select jsonb_build_object(''descricao'', t0.descricao, ''valor'', t0.valor, ''motivo'', ''Programado como “'' || t0.forma || ''”: não vai no arquivo; pague no banco e dê a baixa'')
           from t0 where t0.forma in (''Boleto'', ''Dinheiro'', ''Débito em conta'')
           union all'];
  for i in 1 .. array_length(de, 1) loop
    if position(de[i] in d) = 0 then raise exception 'trecho não encontrado em fin_remessa_gerar: %', de[i]; end if;
    d := replace(d, de[i], para[i]);
  end loop;
  execute d;
end $$;
drop function fin_remessa_gerar(uuid, date);
revoke all on function fin_remessa_gerar(uuid, date, boolean) from public, anon;
grant execute on function fin_remessa_gerar(uuid, date, boolean) to authenticated;

-- 5. movimentos que não são de obra: a tela já oferecia "editar", mas não havia policy de alteração
create policy upd on fin_movimentos for update to authenticated using (eh('financeiro','diretor')) with check (eh('financeiro','diretor'));

-- 6. contábil por empresa (CNPJ): o que não tem obra (tarifa, transferência, guia sem obra) segue a empresa da conta bancária, e não cai sempre na principal
create or replace function ctb_lancamentos_cnpj(p_ini date, p_fim date, p_empresa uuid default null)
returns table(data date, obra_id uuid, evento text, historico text, debito text, credito text, valor numeric, origem text, origem_id text)
language sql stable security definer set search_path = public as $$
  select l.* from ctb_lancamentos(p_ini, p_fim, null) l
  cross join lateral (select case
      when l.obra_id is not null then (select o.empresa_cnpj_id from obras o where o.id = l.obra_id)
      when l.origem = 'movimento' then (select fc.empresa_cnpj_id from fin_movimentos mv join fin_contas fc on fc.id = mv.conta_id where mv.id::text = l.origem_id)
      when l.origem in ('pagamento','recebimento') then (
        select fc.empresa_cnpj_id from (select origem, origem_id, conta_id from fin_estado where pago_em is not null union all select origem, origem_id, conta_id from fin_parciais) e
        join fin_contas fc on fc.id = e.conta_id
        where (l.origem = 'pagamento' and e.origem || ':' || e.origem_id = l.origem_id) or (l.origem = 'recebimento' and e.origem in ('medicao','avulso') and e.origem_id = l.origem_id) limit 1)
    end emp) x
  where x.emp is not distinct from p_empresa
$$;

-- 7. gerencial × contábil: faltavam duas causas conhecidas de diferença — a depreciação (só contábil) e a compra com competência diferente da data do documento
do $$
declare d text := pg_get_functiondef('ctb_conciliacao(uuid, date)'::regprocedure); de text[]; para text[]; i int;
begin
  de := array[
    'coalesce(sum(l.valor) filter (where l.debito = ctb_p(''deducoes_impostos'')), 0) imp',
    'join ctb_contas c on c.codigo = l.debito)',
    '''contabil_custo'', ctb.custo,',
    'from ger, fat, pl, ctb'];
  para := array[
    'coalesce(sum(l.valor) filter (where l.debito = ctb_p(''deducoes_impostos'')), 0) imp, coalesce(sum(l.valor) filter (where c.tipo = ''custo'' and l.origem = ''depreciacao''), 0) dep',
    'join ctb_contas c on c.codigo = l.debito),
  cmp as (select coalesce(sum(i.valor_total) filter (where coalesce(co.competencia, date_trunc(''month'', co.data_emissao)::date) = per.ini), 0)
               - coalesce(sum(i.valor_total) filter (where co.data_emissao between per.ini and per.fim), 0) v
          from per, compra_itens i join compras co on co.id = i.compra_id where co.obra_id = p_obra and co.status in (''aprovada'',''programada'',''paga''))',
    '''contabil_custo'', ctb.custo, ''depreciacao'', ctb.dep, ''competencia'', cmp.v,',
    'from ger, fat, pl, ctb, cmp'];
  for i in 1 .. array_length(de, 1) loop
    if position(de[i] in d) = 0 then raise exception 'trecho não encontrado em ctb_conciliacao: %', de[i]; end if;
    d := replace(d, de[i], para[i]);
  end loop;
  execute d;
end $$;

-- 8. apoio ao fechamento: compra ainda não aprovada e prévia de medição não são títulos (não estão em fornecedores nem em clientes no balancete)
select pg_temp._troca('ctb_apoio(date, uuid)'::regprocedure, 'where t.situacao <> ''projetado''', 'where t.situacao not in (''projetado'',''pendente_aprovacao'',''previsto'')');

-- 9. guia / título avulso já pago (ou com baixa parcial) não é alterado nem cancelado: estorna-se a baixa antes
create or replace function fn_avulso_cancel() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then raise exception 'Título não é excluído: cancele informando o motivo.'; end if;
  if exists (select 1 from fin_estado e where e.origem = 'avulso' and e.origem_id = old.id::text and e.pago_em is not null)
     or exists (select 1 from fin_parciais p where p.origem = 'avulso' and p.origem_id = old.id::text) then
    raise exception 'Título já pago (ou com baixa parcial) não pode ser alterado nem cancelado. Estorne a baixa antes.'; end if;
  if new.cancelado and not old.cancelado then
    if coalesce(trim(new.cancelado_motivo), '') = '' then raise exception 'Informe o motivo do cancelamento.'; end if;
    new.cancelado_por := meu_nome(); new.cancelado_em := now();
  elsif old.cancelado then raise exception 'Título cancelado não pode ser alterado.';
  end if;
  return new;
end $$;

-- 10. retenções, glosas e material aplicado da NF não passam do valor da NF nem ficam negativos
create function fn_medicao_nf_valida() returns trigger language plpgsql security definer set search_path = public as $$
declare v numeric;
begin
  if least(new.iss_ret, new.inss_ret, new.ir_ret, new.pcc_ret, new.glosa) < 0 then raise exception 'Retenções e glosas não podem ser negativas.'; end if;
  select valor into v from v_faturamento where medicao_id = new.medicao_id;
  if new.iss_ret + new.inss_ret + new.ir_ret + new.pcc_ret + new.glosa > coalesce(v, 0) then
    raise exception 'As retenções e glosas (%) passam do valor da NF (%).', new.iss_ret + new.inss_ret + new.ir_ret + new.pcc_ret + new.glosa, coalesce(v, 0); end if;
  if new.material_aplicado > coalesce(v, 0) then raise exception 'O material aplicado (%) passa do valor da NF (%).', new.material_aplicado, coalesce(v, 0); end if;
  return new;
end $$;
revoke all on function fn_medicao_nf_valida() from public, anon;
create trigger trg_valida before insert or update on medicao_nf for each row execute function fn_medicao_nf_valida();

-- 14. planejamento em rascunho: o percentual de imposto também acompanha a regra "imposto_pct_obra" (antes, só com município cadastrado)
create or replace function fn_plano_imposto() returns trigger language plpgsql security definer set search_path = public as $$
declare v numeric;
begin
  if regra_t('plano_imposto_modo', 'plano', new.obra_id) = 'modulo' and new.status = 'rascunho'
     and (jsonb_typeof(regra('imposto_pct_obra', new.obra_id)) = 'number'
          or exists (select 1 from imp_municipios m where m.obra_id = new.obra_id and m.vigencia_ini <= make_date(new.ano, 1, 1))) then
    v := imposto_pct(new.obra_id, make_date(new.ano, 1, 1));
    if v is not null then new.imposto_pct := v; end if;
  end if;
  return new;
end $$;

-- 15. apuração do ISS: NF com material aplicado destacado usa (valor da NF − material) como base; as demais seguem a dedução percentual do município
select pg_temp._troca('imp_apuracao(uuid, date)'::regprocedure, 'fat as (select coalesce(sum(vf.valor), 0) v from v_faturamento vf, c where',
  'fat as (select coalesce(sum(vf.valor), 0) v, coalesce(sum(vf.valor) filter (where nf.material_aplicado > 0), 0) vm, coalesce(sum(least(nf.material_aplicado, vf.valor)) filter (where nf.material_aplicado > 0), 0) mat
          from v_faturamento vf left join medicao_nf nf on nf.medicao_id = vf.medicao_id, c where');
select pg_temp._troca('imp_apuracao(uuid, date)'::regprocedure, 'round(fat.v * m.participacao_pct / 100 * (1 - m.deducao_materiais_pct / 100), 2) b',
  'round(((fat.v - fat.vm) * (1 - m.deducao_materiais_pct / 100) + fat.vm - fat.mat) * m.participacao_pct / 100, 2) b');
