-- Terceira auditoria da especificação, equipamentos e diesel: locação mensal proporcional sem desconto em dobro, diária rateada
-- entre os serviços do dia, custo só com checklist de entrada, troca de obra só pela movimentação, tanque obrigatório no
-- abastecimento por tanque ou comboio, salto de odômetro, envio e prazo de resposta do checklist.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. medição de locação mensal: o custo do mês já vem proporcional aos dias de alocação; o desconto só cobre a diferença para os dias dos checklists
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure, 'd1 date; d2 date; dias int;', 'd1 date; d2 date; dias int; dias_al int;');
select pg_temp._troca('equip_medicao_gerar(uuid, date)'::regprocedure,
  'v_prop := case when r.valor_unidade not in (''hora'',''dia'') and dias < v_fim - v_ini + 1 then round(r.bruto * (1 - dias::numeric / (v_fim - v_ini + 1)), 2) else 0 end;',
  'select least(coalesce(sum(least(coalesce(al.ate, v_fim), v_fim) - greatest(al.de, v_ini) + 1), v_fim - v_ini + 1), v_fim - v_ini + 1) into dias_al from equip_alocacoes al
      where al.equipamento_id = r.id and al.obra_id = p_obra and al.de <= v_fim and coalesce(al.ate, v_fim) >= v_ini;
    if dias_al <= 0 then dias_al := v_fim - v_ini + 1; end if;
    v_prop := case when r.valor_unidade not in (''hora'',''dia'') and dias < dias_al then round(r.bruto * (1 - dias::numeric / dias_al), 2) else 0 end;');

-- 2. equipamento por diária em dois serviços no mesmo dia: uma diária só, dividida pelas horas de cada serviço
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure,
  'for r in select a.servico, count(distinct a.data) d from equip_apontamentos a where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim group by 1 loop',
  'for r in select x.servico, round(sum(x.f), 4) d from (
          select a.data, a.servico, case when sum(sum(a.horas_trab)) over (partition by a.data) > 0 then sum(a.horas_trab) / sum(sum(a.horas_trab)) over (partition by a.data)
                                         else 1.0 / count(*) over (partition by a.data) end f
          from equip_apontamentos a where a.equipamento_id = e.id and a.obra_id = p_obra and a.data between p_ini and p_fim group by a.data, a.servico) x group by 1 loop');
-- 3. sem apontamento, só gera garantia ou mensal se houver checklist de entrada finalizado na obra
select pg_temp._troca('equip_fechar_medicao(uuid, date)'::regprocedure, 'elsif base > 0 and v_serv is not null then',
  'elsif base > 0 and v_serv is not null and exists (select 1 from chk c where c.equipamento_id = e.id and c.obra_id = p_obra and c.tipo = ''entrada'' and c.status = ''finalizado'' and c.data_hora::date <= p_fim) then');

-- 4. a obra do equipamento só muda pela movimentação (que exige o checklist de saída e o medidor)
select pg_temp._troca('equip_mover(uuid, uuid, text, numeric, date, text)'::regprocedure, '  update equipamentos set obra_id = p_obra,', '  perform set_config(''app.rpc'', ''1'', true);
  update equipamentos set obra_id = p_obra,');
select pg_temp._troca('equip_mover(uuid, uuid, text, numeric, date, text)'::regprocedure, 'situacao = case when p_obra is null then ''a_disposicao'' else situacao end where id = p_equip;', 'situacao = case when p_obra is null then ''a_disposicao'' else situacao end where id = p_equip;
  perform set_config(''app.rpc'', '''', true);');
create function fn_equip_obra_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if old.obra_id is not null and new.obra_id is distinct from old.obra_id then
    raise exception 'Para tirar o equipamento da obra ou levá-lo a outra, use "Movimentar": a saída exige o checklist de saída e a leitura do medidor.'; end if;
  return new;
end $$;
create trigger trg_obra_guard before update of obra_id on equipamentos for each row execute function fn_equip_obra_guard();

-- 5. abastecimento por tanque ou comboio precisa dizer de qual tanque saiu (para baixar o estoque)
create function fn_apont_origem() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if coalesce(new.litros, 0) > 0 and new.abast_origem in ('tanque','comboio') and new.deposito_id is null
     and exists (select 1 from depositos d where d.obra_id = new.obra_id and d.ativo and d.insumo_id is not null) then
    raise exception 'Informe de qual tanque saiu o diesel: abastecimento por tanque ou comboio baixa o estoque da obra.'; end if;
  return new;
end $$;
create trigger trg_origem before insert or update of litros, abast_origem, deposito_id on equip_apontamentos for each row execute function fn_apont_origem();

-- 6. salto de odômetro num só dia, com limite por obra (como o do horímetro)
alter table obras add column medidor_salto_km numeric not null default 800 check (medidor_salto_km > 0);
select pg_temp._troca('fn_apont_medidor()'::regprocedure, '  if med = ''horimetro'' and', '  if med = ''odometro'' and new.medidor_fim is not null and new.medidor_fim - new.medidor_ini > (select o.medidor_salto_km from obras o where o.id = new.obra_id) then
    raise exception ''O odômetro avançou % km num só dia (o limite da obra é % km). Confira a leitura ou informe a justificativa na observação da leitura.'', new.medidor_fim - new.medidor_ini, (select o.medidor_salto_km from obras o where o.id = new.obra_id); end if;
  if med = ''horimetro'' and');

-- 7. checklist: o envio do link fica registrado e o prazo de resposta conta do último envio; depois do prazo a resposta é recusada
create function chk_registrar_envio(p_id uuid) returns timestamptz language plpgsql security definer set search_path = public as $$
declare c chk; v_prazo int;
begin
  select * into c from chk where id = p_id for update;
  if not found or meu_perfil() not in ('adm_equip','engenheiro','diretor') or not acesso_obra(c.obra_id) then raise exception 'Sem permissão.'; end if;
  if c.status <> 'finalizado' or c.tipo not in ('entrada','saida') or c.validacao <> 'pendente' then return c.enviado_em; end if;
  select chk_prazo_dias into v_prazo from obras where id = c.obra_id;
  if c.enviado_em is not null and now() > c.enviado_em + v_prazo * interval '1 day' then return c.enviado_em; end if;   -- prazo já vencido: validado por falta de resposta
  perform set_config('app.rpc', '1', true);
  update chk set enviado_em = now() where id = p_id;
  perform set_config('app.rpc', '', true);
  return now();
end $$;
revoke execute on function chk_registrar_envio(uuid), fn_apont_origem(), fn_equip_obra_guard() from public, anon;
grant execute on function chk_registrar_envio(uuid) to authenticated;
select pg_temp._troca('chk_responder(uuid, boolean, text)'::regprocedure, '  if not p_aceito and coalesce(trim(p_comentario), '''') = '''' then',
  '  if c.enviado_em is not null and now() > c.enviado_em + (select o.chk_prazo_dias from obras o where o.id = c.obra_id) * interval ''1 day'' then
    raise exception ''O prazo para responder terminou; o checklist foi considerado validado por falta de resposta. Procure a obra.''; end if;
  if not p_aceito and coalesce(trim(p_comentario), '''') = '''' then');

-- 8. saldo de estoque somado no banco (a tela somava os movimentos e perdia os antigos quando a lista crescia)
create function estoque_saldo(p_obra uuid, p_ate date default null) returns table (deposito_id uuid, insumo_id uuid, saldo numeric, ultimo date)
language sql stable set search_path = public as $$
  select m.deposito_id, m.insumo_id, sum(m.quantidade), max(m.data) from v_estoque_mov m where m.obra_id = p_obra and (p_ate is null or m.data <= p_ate) group by 1, 2
$$;
revoke execute on function estoque_saldo(uuid, date) from public, anon;
grant execute on function estoque_saldo(uuid, date) to authenticated;
