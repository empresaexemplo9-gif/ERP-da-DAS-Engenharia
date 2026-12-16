-- EAR · Compra com mês de custo diferente do mês de emissão do documento (nota que chega depois do fechamento, ou que pertence
-- a outro mês). O custo gerencial segue a competência informada; a contabilidade continua pela data do documento.

alter table compras add column competencia date check (competencia is null or extract(day from competencia) = 1);

do $$ declare d text := pg_get_viewdef('v_custos'::regclass, false); de text := '(date_trunc(''month''::text, (c.data_emissao)::timestamp with time zone))::date AS competencia';
begin
  if position(de in d) = 0 then raise exception 'Trecho da competência da compra não encontrado em v_custos'; end if;
  execute 'create or replace view v_custos with (security_invoker = true) as ' || replace(d, de, 'COALESCE(c.competencia, (date_trunc(''month''::text, (c.data_emissao)::timestamp with time zone))::date) AS competencia');
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- o mês que precisa estar aberto é o do custo (a competência informada ou, na falta, o da emissão)
select pg_temp._troca('fn_compra_guard()', 'if mes_fechado(new.obra_id, new.data_emissao) then
      raise exception ''Mês fechado: não aceita nova compra com esta data de emissão.''; end if;',
  'if mes_fechado(new.obra_id, coalesce(new.competencia, new.data_emissao)) then
      raise exception ''Mês fechado: não aceita nova compra com esta data de emissão. Informe o mês de custo (um mês em aberto) para lançar a nota que chegou depois do fechamento.''; end if;');
select pg_temp._troca('fn_compra_guard()', 'if mes_fechado(new.obra_id, new.data_emissao) or mes_fechado(old.obra_id, old.data_emissao) then',
  'if mes_fechado(new.obra_id, coalesce(new.competencia, new.data_emissao)) or mes_fechado(old.obra_id, coalesce(old.competencia, old.data_emissao)) then');
select pg_temp._troca('fn_compra_filho_guard()', 'if mes_fechado(c.obra_id, c.data_emissao) then', 'if mes_fechado(c.obra_id, coalesce(c.competencia, c.data_emissao)) then');
select pg_temp._troca('reclassificar_item(uuid, text, text, text)', 'if mes_fechado(c.obra_id, c.data_emissao) and p <> ''diretor'' then', 'if mes_fechado(c.obra_id, coalesce(c.competencia, c.data_emissao)) and p <> ''diretor'' then');
select pg_temp._troca('compra_transicao(uuid, text, text)', 'if novo = ''cancelada'' and mes_fechado(c.obra_id, c.data_emissao) and p <> ''diretor'' then', 'if novo = ''cancelada'' and mes_fechado(c.obra_id, coalesce(c.competencia, c.data_emissao)) and p <> ''diretor'' then');
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)', 'insert into compras (obra_id, fornecedor_id, tipo_doc, numero, serie, data_emissao, obs)
    values (p_obra, (p_cab->>''fornecedor_id'')::uuid, p_cab->>''tipo_doc'', p_cab->>''numero'', nullif(p_cab->>''serie'', ''''),
            (p_cab->>''data_emissao'')::date, p_cab->>''obs'') returning id into v;',
  'insert into compras (obra_id, fornecedor_id, tipo_doc, numero, serie, data_emissao, obs, competencia)
    values (p_obra, (p_cab->>''fornecedor_id'')::uuid, p_cab->>''tipo_doc'', p_cab->>''numero'', nullif(p_cab->>''serie'', ''''),
            (p_cab->>''data_emissao'')::date, p_cab->>''obs'', date_trunc(''month'', nullif(p_cab->>''competencia'', '''')::date)::date) returning id into v;');
select pg_temp._troca('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)', 'data_emissao = (p_cab->>''data_emissao'')::date, obs = p_cab->>''obs'' where id = v;',
  'data_emissao = (p_cab->>''data_emissao'')::date, obs = p_cab->>''obs'', competencia = date_trunc(''month'', nullif(p_cab->>''competencia'', '''')::date)::date where id = v;');

-- mudar o mês de custo de uma compra já lançada (aprovada ou não), com justificativa
create function compra_competencia(p_id uuid, p_comp date, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare c compras; p perfil_t := meu_perfil(); v_novo date := date_trunc('month', p_comp)::date;
begin
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Justificativa obrigatória.'; end if;
  select * into c from compras where id = p_id for update;
  if not found or not acesso_obra(c.obra_id) then raise exception 'Compra não encontrada.'; end if;
  if p not in ('controller','engenheiro','diretor') then raise exception 'Perfil sem permissão para mudar o mês de custo.'; end if;
  if c.status = 'cancelada' then raise exception 'Compra cancelada.'; end if;
  if (mes_fechado(c.obra_id, coalesce(c.competencia, c.data_emissao)) or mes_fechado(c.obra_id, v_novo)) and p <> 'diretor' then
    raise exception 'O mês de origem ou o de destino está fechado: só o diretor pode mudar o mês de custo.'; end if;
  perform set_config('app.rpc', '1', true);
  perform set_config('app.motivo', 'Mês de custo: ' || p_motivo, true);
  update compras set competencia = case when v_novo = date_trunc('month', data_emissao)::date then null else v_novo end where id = p_id;
  perform set_config('app.rpc', '', true);
  perform set_config('app.motivo', '', true);
end $$;
revoke execute on function compra_competencia(uuid, date, text) from public, anon;
grant execute on function compra_competencia(uuid, date, text) to authenticated;
