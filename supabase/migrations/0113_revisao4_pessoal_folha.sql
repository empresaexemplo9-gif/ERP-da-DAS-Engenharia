-- Revisão 4 · pessoal, ponto, alimentação e folha: correções dos 21 defeitos confirmados.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. ADM da obra só mexe nos dados de quem ainda está em levantamento ou devolvido; depois disso, só equipe, serviço e alojamento
create function fn_privado_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() or meu_perfil() <> 'adm' then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' and to_jsonb(new) = to_jsonb(old) then return new; end if;
  if (select c.situacao from colaboradores c where c.id = coalesce(new.colaborador_id, old.colaborador_id)) not in ('em_levantamento','devolvida') then
    raise exception 'Depois de enviada ao DP, só o DP ou o diretor alteram salário, dados bancários, PIX e documentos do colaborador.'; end if;
  return coalesce(new, old);
end $$;
revoke all on function fn_privado_guard() from public, anon;
create trigger trg_guard before insert or update or delete on colaborador_privado for each row execute function fn_privado_guard();
select pg_temp._troca('fn_colaborador_guard()'::regprocedure, '  return new;
end $function$', '  if new.obra_id is distinct from old.obra_id and old.situacao not in (''em_levantamento'',''devolvida'') then
    raise exception ''A obra do colaborador só muda pela transferência feita pelo DP.''; end if;
  if meu_perfil() = ''adm'' and old.situacao not in (''em_levantamento'',''devolvida'')
     and to_jsonb(new) - array[''equipe_id'',''servico'',''alojado'',''alojamento_id''] <> to_jsonb(old) - array[''equipe_id'',''servico'',''alojado'',''alojamento_id''] then
    raise exception ''Depois de enviada ao DP, a obra só altera equipe, serviço de custo e alojamento do colaborador; os demais dados são do DP.''; end if;
  return new;
end $function$');

-- 2. folha e DGP usam a configuração do ponto vigente no fim do PERÍODO (dia 25), não no fim do mês civil
select pg_temp._troca('folha_calcular(uuid, date)'::regprocedure, 'ponto_cfg(p_obra, (p_comp + interval ''1 month - 1 day'')::date)', 'ponto_cfg(p_obra, pr.fim)');
select pg_temp._troca('dgp_valor_he(uuid, uuid, date, numeric, boolean)'::regprocedure, 'ponto_cfg(p_obra, (p_comp + interval ''1 month - 1 day'')::date)', 'ponto_cfg(p_obra, pr.fim)');

-- 3. engenheiro abre o anexo do DGP e a foto da folha de ponto; financeiro abre o anexo do DGP (documentos de admissão continuam restritos)
create policy pessoal_sel_fluxo on storage.objects for select to authenticated
  using (bucket_id = 'pessoal' and ((public.eh('engenheiro') and (storage.foldername(name))[2] in ('dgp','ponto') and public.acesso_obra(((storage.foldername(name))[1])::uuid))
                                 or (public.eh('financeiro') and (storage.foldername(name))[2] = 'dgp')));

-- 4 e 14. dia de período travado não sai dele por mudança de data; ponto em data futura só com a regra "ponto_antecipado" (férias aprovadas seguem marcando FE)
select pg_temp._troca('fn_ponto_calc()'::regprocedure, 'and ponto_travado(new.obra_id, new.data) then
    raise exception ''O ponto deste período já foi enviado para aprovação e está travado.''; end if;',
  'and (ponto_travado(new.obra_id, new.data) or (tg_op = ''UPDATE'' and ponto_travado(old.obra_id, old.data))) then
    raise exception ''O ponto deste período já foi enviado para aprovação e está travado.''; end if;
  if auth.uid() is not null and not em_rpc() and new.data > current_date and new.tipo <> ''FE'' and not regra_b(''ponto_antecipado'', false, new.obra_id) then
    raise exception ''O ponto é lançado até a data de hoje: % ainda não aconteceu.'', to_char(new.data, ''DD/MM/YYYY''); end if;');

-- 4 e 5. lançamento complementar: não muda de período travado para aberto; o que nasceu de DGP ou de adiantamento não é alterado à mão
create or replace function fn_extra_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare r record;
begin
  r := coalesce(new, old);
  if auth.uid() is null or em_rpc() then return r; end if;
  if exists (select 1 from ponto_periodos pp where pp.status <> 'aberto' and ((pp.obra_id = r.obra_id and pp.competencia = r.competencia)
             or (tg_op = 'UPDATE' and pp.obra_id = old.obra_id and pp.competencia = old.competencia))) then
    raise exception 'O ponto deste período está travado.'; end if;
  if tg_op <> 'DELETE' and new.subtipo = 'DGP' and (tg_op = 'INSERT' or old.subtipo is distinct from 'DGP') then
    raise exception 'O detalhe "DGP" é reservado aos lançamentos gerados pelo fluxo do DGP.'; end if;
  if tg_op <> 'INSERT' and (old.subtipo = 'DGP' or (old.subtipo = 'Adiantamento' and old.memoria like 'Adiantamento salarial pago em % · título %')) then
    raise exception 'Este lançamento foi gerado pelo % e não pode ser alterado nem excluído aqui.', case old.subtipo when 'DGP' then 'DGP aprovado' else 'adiantamento salarial pago' end; end if;
  return r;
end $$;

-- 6, 7 e 8. DGP na próxima folha
do $$ begin
  -- 7. desconto sempre na próxima folha (como avulso não gerava título nem desconto)
  perform pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'and d.forma = ''proxima_folha'' then', 'and (d.forma = ''proxima_folha'' or d.tipo = ''desconto'') then');
  -- 6. quem saiu antes do período da folha de destino não entra nela: o DGP precisa ser avulso
  -- 8. com centro de custo informado, o valor entra na folha como reembolso (sem INSS, IRRF, FGTS nem encargos)
  perform pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, subtipo, valor, memoria)',
    'if exists (select 1 from colaboradores cx where cx.id = d.colaborador_id and cx.demissao is not null and cx.demissao < (select pp.ini from ponto_periodo(d.obra_id, v_comp) pp)) then
      raise exception ''O colaborador foi desligado antes do período da folha de %: ele não entra nessa folha. Devolva o DGP para a obra trocar para pagamento avulso.'', to_char(v_comp, ''MM/YYYY''); end if;
    insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, subtipo, valor, memoria)');
  perform pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'case when v < 0 then ''desconto'' else ''gratificacao'' end, ''DGP''',
    'case when v < 0 then ''desconto'' when d.cc is not null then ''reembolso'' else ''gratificacao'' end, ''DGP''');
  -- 8. a folha leva o reembolso para despesas de viagem (CC0023): o custo fica no centro de custo do DGP e o estorno anula o que a folha lança
  perform pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, 'if d.competencia_ref <> v_comp then', 'if d.competencia_ref <> v_comp or (v > 0 and d.cc is not null and d.cc <> ''CC0023'') then');
  perform pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure,
    '(d.obra_id, (v_comp + interval ''1 month - 1 day'')::date, col.servico, coalesce(d.cc, case col.tipo when ''direto'' then ''CC0031'' else ''CC0001'' end), ''folha'',',
    '(d.obra_id, (v_comp + interval ''1 month - 1 day'')::date, col.servico, case when v > 0 and d.cc is not null then ''CC0023'' else coalesce(d.cc, case col.tipo when ''direto'' then ''CC0031'' else ''CC0001'' end) end, ''folha'',');
end $$;
select pg_temp._troca('fn_dgp_guard()'::regprocedure, 'if tg_op = ''INSERT'' then', 'if tg_op <> ''DELETE'' and new.tipo = ''desconto'' then new.forma := ''proxima_folha''; end if;
  if tg_op = ''INSERT'' then');
-- 6. ao fechar a folha, só baixa o DGP de quem está nela
select pg_temp._troca('folha_fechar(uuid, date)'::regprocedure, 'and folha_competencia = c and status = ''programado'';',
  'and folha_competencia = c and status = ''programado'' and exists (select 1 from folha_itens fi where fi.colaborador_id = dgp.colaborador_id and fi.competencia = c);');

-- 9. férias: saldo em dias (30 por período aquisitivo completo, menos gozo e abono já aprovados); a rescisão indeniza o saldo
do $$ declare f regprocedure; begin
  foreach f in array array['ferias_calcular(uuid, date, integer, integer, numeric)'::regprocedure, 'rescisao_calcular(uuid, date, text, boolean, numeric, numeric)'::regprocedure] loop
    perform pg_temp._troca(f, 'select count(*) into gozadas from folha_eventos', 'select coalesce(sum((parametros->>''dias'')::int + coalesce((parametros->>''abono'')::int, 0)), 0) into gozadas from folha_eventos');
  end loop;
  perform pg_temp._troca('ferias_calcular(uuid, date, integer, integer, numeric)'::regprocedure, 'if completos - gozadas < 1 then raise exception ''O colaborador ainda não tem período aquisitivo completo de férias a gozar.''; end if;',
    'if completos * 30 - gozadas < p_dias + coalesce(p_abono, 0) then
    raise exception ''Saldo de férias insuficiente: % dia(s) disponíveis (períodos aquisitivos completos menos os dias já gozados ou vendidos).'', greatest(completos * 30 - gozadas, 0); end if;');
  perform pg_temp._troca('rescisao_calcular(uuid, date, text, boolean, numeric, numeric)'::regprocedure, 'vencidas := greatest(extract(year from id_age)::int - gozadas, 0);', 'vencidas := greatest(extract(year from id_age)::int * 30 - gozadas, 0);   -- em dias');
  perform pg_temp._troca('rescisao_calcular(uuid, date, text, boolean, numeric, numeric)'::regprocedure, 'v_fv := round(rem * vencidas, 2);', 'v_fv := round(rem * vencidas / 30.0, 2);');
  perform pg_temp._troca('rescisao_calcular(uuid, date, text, boolean, numeric, numeric)'::regprocedure, ''' período(s))''', ''' dia(s))''');
end $$;
-- férias com gozo em período de ponto enviado ou aprovado (folha ainda aberta): o ponto volta para a obra antes, senão a folha pagaria salário e férias nos mesmos dias
select pg_temp._troca('evento_transicao(uuid, text, text)'::regprocedure, 'for d in select g::date from generate_series(e.data_ref, (e.parametros->>''fim'')::date, ''1 day'') g loop',
  'if exists (select 1 from generate_series(e.data_ref, (e.parametros->>''fim'')::date, ''1 day'') g join ponto_periodos pp on pp.obra_id = e.obra_id and pp.competencia = ponto_competencia(e.obra_id, g::date) and pp.status in (''enviado'',''aprovado'')) then
        raise exception ''O gozo cai em período de ponto já enviado ou aprovado. Devolva o ponto à obra antes de aprovar as férias, para os dias serem marcados como férias.''; end if;
      for d in select g::date from generate_series(e.data_ref, (e.parametros->>''fim'')::date, ''1 day'') g loop');

-- 10. trava da nota de alimentação: soma as outras notas do mesmo fornecedor vinculadas a período que se sobrepõe
select pg_temp._troca('fn_alim_trava()'::regprocedure, 'into v_nf from compra_itens i where i.compra_id = new.id and',
  'into v_nf from compra_itens i where (i.compra_id = new.id or i.compra_id in (select c2.id from compras c2 join alim_nf n2 on n2.compra_id = c2.id
      where c2.obra_id = new.obra_id and c2.fornecedor_id = new.fornecedor_id and c2.id <> new.id and c2.status not in (''cancelada'',''rascunho'',''devolvida'') and n2.ini <= n.fim and n2.fim >= n.ini)) and');
select pg_temp._troca('fn_alim_trava()'::regprocedure, 'Nota de alimentação acima do apurado no ponto: nota %', 'Nota de alimentação acima do apurado no ponto: nota (somada às outras do fornecedor no mesmo período) %');

-- 13. financeiro vê o nome do colaborador nos DGP e nos recibos aprovados (o "id" solto apontava para a tabela de dentro)
drop policy sel on colaboradores;
create policy sel on colaboradores for select to authenticated
  using ((eh('diretor','dp','adm','engenheiro') and acesso_pessoal(obra_id)) or (eh('financeiro') and exists (select 1 from dgp d where d.colaborador_id = colaboradores.id)));
drop policy sel_financeiro_recibos on colaboradores;
create policy sel_financeiro_recibos on colaboradores for select to authenticated
  using (eh('financeiro') and exists (select 1 from folha_eventos e where e.colaborador_id = colaboradores.id and e.status in ('aprovado','pago')));

-- 14. o ponto só é enviado depois do último dia do período (regra "ponto_antecipado" libera)
select pg_temp._troca('ponto_transicao(uuid, date, text, text)'::regprocedure, 'select coalesce(sum(faltam), 0) into n from ponto_pendencias(p_obra, c);',
  'if current_date < (select pp.fim from ponto_periodo(p_obra, c) pp) and not regra_b(''ponto_antecipado'', false, p_obra) then
      raise exception ''O período vai até %: o ponto só é enviado depois do último dia, com todos os dias lançados.'', to_char((select pp.fim from ponto_periodo(p_obra, c) pp), ''DD/MM/YYYY''); end if;
    select coalesce(sum(faltam), 0) into n from ponto_pendencias(p_obra, c);');

-- 16. DP também rateia a nota de alimentação
select pg_temp._troca('alim_ratear_nota(uuid)'::regprocedure, 'not acesso_obra(c.obra_id) or meu_perfil() not in (''diretor'',''engenheiro'',''controller'',''adm'')',
  'not (acesso_obra(c.obra_id) or acesso_pessoal(c.obra_id)) or meu_perfil() not in (''diretor'',''engenheiro'',''controller'',''adm'',''dp'')');

-- 19. folha por rubrica: a premiação sai na rubrica própria (0051), como no cálculo
select pg_temp._troca('folha_por_rubrica(uuid, date)'::regprocedure, '(''gratificacao'', null, fi.v_gratificacao)', '(''gratificacao'', null, fi.v_gratificacao - fi.v_premiacao), (''premiacao'', null, fi.v_premiacao)');

-- 20. banco de horas: a coluna de crédito soma o crédito pela regra do dia da semana
select pg_temp._troca('banco_horas(uuid)'::regprocedure, 'select c.id, c.chapa, c.nome, e.nome, coalesce(sum(d.acima) filter (where d.banco), 0),',
  'select c.id, c.chapa, c.nome, e.nome, coalesce(sum(d.acima) filter (where d.banco), 0) + coalesce(sum(d.banco_h) filter (where d.banco_h > 0), 0),');

-- 21. desligamento: recibo do eSocial obrigatório, data depois da admissão e sem ponto lançado depois dela
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)'::regprocedure, 'if (p_dados->>''demissao'') is null then raise exception ''Informe a data de demissão.''; end if;',
  'if (p_dados->>''demissao'') is null then raise exception ''Informe a data de demissão.''; end if;
    if coalesce(trim(p_dados->>''recibo''), '''') = '''' then raise exception ''Informe o número do recibo do eSocial do desligamento.''; end if;
    if (p_dados->>''demissao'')::date < c.admissao then raise exception ''A data de demissão não pode ser anterior à admissão.''; end if;
    if exists (select 1 from ponto_dias pd where pd.colaborador_id = p_id and pd.data > (p_dados->>''demissao'')::date and pd.tipo in (''T'',''DT'')) then
      raise exception ''Há dia trabalhado lançado no ponto depois de %: corrija o ponto ou a data de demissão.'', to_char((p_dados->>''demissao'')::date, ''DD/MM/YYYY''); end if;');
