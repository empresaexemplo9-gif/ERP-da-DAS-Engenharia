-- Revisão 4: equipamentos, checklists, diesel, cartão combustível, medição de locação, compras e estoque.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 8. dia do checklist no fuso da empresa (o banco roda em UTC: um checklist das 22h caía no dia seguinte)
create function dia_br(t timestamptz) returns date language sql stable set search_path = public as $$ select (t at time zone 'America/Sao_Paulo')::date $$;
create function hoje_br() returns date language sql stable set search_path = public as $$ select (now() at time zone 'America/Sao_Paulo')::date $$;
revoke all on function dia_br(timestamptz), hoje_br() from public, anon;
grant execute on function dia_br(timestamptz), hoje_br() to authenticated;

create or replace function chk_na_obra(p_equip uuid, p_obra uuid, p_data date) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from chk e where e.equipamento_id = p_equip and e.obra_id = p_obra and e.tipo = 'entrada' and e.status = 'finalizado' and dia_br(e.data_hora) <= p_data
    and not exists (select 1 from chk s where s.equipamento_id = p_equip and s.obra_id = p_obra and s.tipo = 'saida' and s.status = 'finalizado' and s.data_hora > e.data_hora and dia_br(s.data_hora) < p_data))
$$;
select pg_temp._troca('chk_novo(uuid, uuid, text)'::regprocedure, 'data_hora::date = current_date', 'dia_br(data_hora) = hoje_br()');
select pg_temp._troca('chk_novo(uuid, uuid, text)'::regprocedure, 'current_date + 1', 'hoje_br() + 1');
select pg_temp._troca('fn_apont_medidor()'::regprocedure, 'c.data_hora::date', 'dia_br(c.data_hora)');
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure, 'c.data_hora::date', 'dia_br(c.data_hora)');
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'c.data_hora::date', 'dia_br(c.data_hora)');

-- 1. conta a pagar ao locador só com a medição de locação aprovada (sem medição ou com medição cancelada não libera)
select pg_temp._troca('fin_titulos(uuid)'::regprocedure, 'em.status not in (''aprovada'',''cancelada''))', 'em.status = ''aprovada'')');
select pg_temp._troca('fin_titulos(uuid)'::regprocedure, 'and not exists (select 1 from equip_medicoes em', 'and exists (select 1 from equip_medicoes em');

-- 2. custo gerado pela medição de equipamentos não é editado à mão (refaz-se a medição); 10. sem horas ou litros negativos, parada com motivo
create or replace function fn_lanc_regras() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'UPDATE' and (old.origem = 'equipamento' or new.origem = 'equipamento') then
    raise exception 'O custo de equipamentos vem da medição: refaça a medição do mês em “Equipamentos e diesel” ou lance um ajuste; este lançamento não é alterado à mão.'; end if;
  if tg_op = 'INSERT' and new.origem = 'caixa' and coalesce(trim(new.anexo_path), '') = '' then
    raise exception 'Anexe o comprovante da despesa do caixa (nota, cupom ou recibo).'; end if;
  if tg_op = 'UPDATE' and old.cancelado and not new.cancelado then raise exception 'Lançamento cancelado não volta a valer; faça um novo lançamento.'; end if;
  if new.cancelado and (tg_op = 'INSERT' or not old.cancelado) then
    if coalesce(trim(new.cancelado_motivo), '') = '' then raise exception 'Informe o motivo do cancelamento.'; end if;
    new.cancelado_por := meu_nome(); new.cancelado_em := now();
  end if;
  return new;
end $$;
alter table equip_apontamentos add constraint equip_apontamentos_nao_negativo check (horas_trab >= 0 and horas_paradas >= 0 and litros >= 0) not valid;
alter table equip_apontamentos add constraint equip_apontamentos_parada_motivo check (horas_paradas = 0 or ficha_id is not null or length(trim(coalesce(motivo_parada, ''))) > 0) not valid;

-- 3. rascunho de compra não entra em mês fechado ao ser enviado; no rascunho, o mês de custo pode ir para um mês aberto
select pg_temp._troca('compra_transicao(uuid, text, text)'::regprocedure, 'if n = 0 then raise exception ''Inclua ao menos um item.''; end if;',
  'if n = 0 then raise exception ''Inclua ao menos um item.''; end if;
    if c.status = ''rascunho'' and not regra_b(''custo_compra_desde_lancamento'', false, c.obra_id) and regra_t(''nf_pos_fechamento'', ''mes_aberto'', c.obra_id) <> ''reabrir''
       and mes_fechado(c.obra_id, coalesce(c.competencia, c.data_emissao)) then
      raise exception ''O mês de custo desta compra (%) já está fechado. Edite o rascunho e informe o mês de custo (um mês em aberto) antes de enviar.'', to_char(coalesce(c.competencia, c.data_emissao), ''MM/YYYY''); end if;');
-- 15. ADM de equipamentos só movimenta as compras que ele lançou
select pg_temp._troca('compra_transicao(uuid, text, text)'::regprocedure, 'if not found or not acesso_obra(c.obra_id) then raise exception ''Compra não encontrada.''; end if;',
  'if not found or not acesso_obra(c.obra_id) or (p = ''adm_equip'' and c.created_by is distinct from auth.uid()) then raise exception ''Compra não encontrada.''; end if;');
select pg_temp._troca('fn_compra_guard()'::regprocedure,
  'if mes_fechado(new.obra_id, coalesce(new.competencia, new.data_emissao)) or mes_fechado(old.obra_id, coalesce(old.competencia, old.data_emissao)) then',
  'if mes_fechado(new.obra_id, coalesce(new.competencia, new.data_emissao)) or (mes_fechado(old.obra_id, coalesce(old.competencia, old.data_emissao))
     and not (old.status = ''rascunho'' and not regra_b(''custo_compra_desde_lancamento'', false, old.obra_id))) then');

-- 4. locação mensal: dias distintos na obra (o dia da saída ou da troca de serviço era contado duas vezes)
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure, '(select sum(least(coalesce(al.ate, p_fim), p_fim) - greatest(al.de, p_ini) + 1) from equip_alocacoes al',
  '(select count(distinct g.d) from equip_alocacoes al cross join lateral generate_series(greatest(al.de, p_ini), least(coalesce(al.ate, p_fim), p_fim), interval ''1 day'') g(d)');
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure,
  'select least(coalesce(sum(least(coalesce(al.ate, v_fim), v_fim) - greatest(al.de, v_ini) + 1), v_fim - v_ini + 1), v_fim - v_ini + 1) into dias_al from equip_alocacoes al',
  'select least(coalesce(nullif(count(distinct g.d), 0), v_fim - v_ini + 1), v_fim - v_ini + 1) into dias_al from equip_alocacoes al cross join lateral generate_series(greatest(al.de, v_ini), least(coalesce(al.ate, v_fim), v_fim), interval ''1 day'') g(d)');
-- a saída fica no histórico sem obra (não soma dia à obra de onde saiu)
select pg_temp._troca('equip_mover(uuid, uuid, text, numeric, date, text)'::regprocedure, 'values (p_equip, e.obra_id, e.servico, p_data, p_data, p_medidor, coalesce(p_obs, ''Saída da obra''));',
  'values (p_equip, null, null, p_data, p_data, p_medidor, coalesce(p_obs, ''Saída da obra''));');

-- 5. desconto sugerido só pelas horas paradas por manutenção (chuva e falta de frente não são parada mecânica)
do $$ begin
  perform pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'a.data between v_ini and v_fim) hp',
    'a.data between v_ini and v_fim) hp,
           (select coalesce(sum(a.horas_paradas), 0) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = e.id and a.data between v_ini and v_fim and a.motivo_parada ilike ''manuten%'') hpm');
  perform pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'greatest(r.hp - r.parada_franquia_h, 0)', 'greatest(r.hpm - r.parada_franquia_h, 0)');
  perform pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'r.hp > r.parada_franquia_h then ''Desconto por parada mecânica: '' || (r.hp - r.parada_franquia_h)',
    'r.hpm > r.parada_franquia_h then ''Desconto por parada mecânica: '' || (r.hpm - r.parada_franquia_h)');
end $$;

-- 6. conferência do cartão: só o diesel apontado como cartão ou posto (o do tanque e do comboio não entra)
select pg_temp._troca('comb_conferencia(uuid, date, date)'::regprocedure, 'from equip_apontamentos where obra_id = p_obra and data between p_ini and p_fim group by 1 having',
  'from equip_apontamentos where obra_id = p_obra and data between p_ini and p_fim and deposito_id is null and coalesce(abast_origem, ''cartao'') in (''cartao'',''posto'') group by 1 having');

-- 9. preço de locação do alugado já cadastrado: como no próprio, só o diretor altera
create or replace function fn_equip_aluguel_interno() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or meu_perfil() = 'diretor' then return new; end if;
  if tg_op = 'INSERT' then
    if new.propriedade = 'proprio' and coalesce(new.valor, 0) <> 0 then raise exception 'O valor de aluguel interno do equipamento próprio é definido pelo diretor. Cadastre sem valor e peça a ele.'; end if;
  elsif new.valor is distinct from old.valor or new.valor_unidade is distinct from old.valor_unidade or new.garantia_horas is distinct from old.garantia_horas or new.propriedade is distinct from old.propriedade
     or new.parada_franquia_h is distinct from old.parada_franquia_h or new.parada_desconto_pct is distinct from old.parada_desconto_pct then
    if new.propriedade = 'proprio' or old.propriedade = 'proprio' then raise exception 'O valor de aluguel interno do equipamento próprio só pode ser alterado pelo diretor.'; end if;
    raise exception 'Valor, unidade, garantia e desconto por parada do equipamento alugado já cadastrado só são alterados pelo diretor (negociação de locação aprovada).';
  end if;
  return new;
end $$;

-- 12. preço médio do diesel pela unidade de consumo, igual ao usado no acerto com o locador
select pg_temp._troca('equip_custos(uuid, date, date)'::regprocedure, 'nullif(sum(i.quantidade), 0) v', 'nullif(sum(i.quantidade * coalesce(s.fator_conversao, 1)), 0) v');
select pg_temp._troca('equip_custos_servico(uuid, date, date)'::regprocedure, 'nullif(sum(i.quantidade), 0) v', 'nullif(sum(i.quantidade * coalesce(s.fator_conversao, 1)), 0) v');

-- 16. horas apontadas pelo mesmo período da medição (dia de corte da obra)
select pg_temp._troca('equip_plan_real(uuid, date)'::regprocedure, 'from equip_apontamentos a, c where a.obra_id = p_obra and a.data between c.ini and c.fim group by 1)',
  'from equip_apontamentos a, equip_periodo(p_obra, p_comp) pp where a.obra_id = p_obra and a.data between pp.ini and pp.fim group by 1)');

-- 13. o financeiro abre a fatura do locador anexada à medição de locação; 17. histórico de movimentação só das obras do usuário
drop policy if exists equip_sel on storage.objects;
create policy equip_sel on storage.objects for select to authenticated
  using (bucket_id = 'equip' and acesso_obra(((storage.foldername(name))[1])::uuid)
    and (eh('adm_equip','engenheiro','diretor','controller') or (eh('financeiro') and (storage.foldername(name))[2] = 'locacao')));
drop policy sel on equip_alocacoes;
create policy sel on equip_alocacoes for select to authenticated
  using (eh('diretor','engenheiro','controller','adm_equip') and (obra_id is null or acesso_obra(obra_id)));

-- checklist de saída com leitura menor que a da entrada: só com explicação
select pg_temp._troca('chk_finalizar(uuid)'::regprocedure, 'if c.medidor is null then raise exception ''Informe o horímetro ou odômetro.''; end if;',
  'if c.medidor is null then raise exception ''Informe o horímetro ou odômetro.''; end if;
  if c.tipo = ''saida'' and coalesce(trim(c.obs), '''') = '''' and c.medidor < (select e.medidor from chk e where e.equipamento_id = c.equipamento_id and e.obra_id = c.obra_id and e.tipo = ''entrada'' and e.status = ''finalizado'' and e.data_hora <= c.data_hora order by e.data_hora desc limit 1) then
    raise exception ''A leitura da saída é menor que a do checklist de entrada. Confira o medidor ou explique em “Outras observações” (ex.: medidor trocado).''; end if;');
