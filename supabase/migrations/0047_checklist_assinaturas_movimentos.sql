-- EAR · Checklists de entrada e saída: assinaturas obrigatórias (quem fez e operador/motorista) e diferenças entrada × saída como ocorrência;
-- equipamento com situação e movimentação entre obras com medidor

alter table chk add column assinatura_operador_path text;
alter table equipamentos add column situacao text not null default 'rodando' check (situacao in ('rodando','a_disposicao','parado','manutencao'));
alter table equip_alocacoes add column medidor numeric, add column obs text;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('chk_finalizar(uuid)', 'declare c chk; n int; falt text;', 'declare c chk; n int; falt text; ent chk;');
select pg_temp._troca('chk_finalizar(uuid)', '    if falt is not null then raise exception ''Faltam as fotos obrigatórias: %.'', falt; end if;',
$t$    if falt is not null then raise exception 'Faltam as fotos obrigatórias: %.', falt; end if;
    if c.assinatura_path is null or c.assinatura_operador_path is null then
      raise exception 'Checklist de % exige as duas assinaturas: de quem fez o checklist e do operador ou motorista.', case c.tipo when 'entrada' then 'entrada' else 'saída' end; end if;$t$);
select pg_temp._troca('chk_finalizar(uuid)', '  perform set_config(''app.rpc'', '''', true);
end',
$t$  -- saída: o que mudou em relação à entrada do mesmo equipamento na obra vira ocorrência para cobrança
  if c.tipo = 'saida' then
    select * into ent from chk e where e.equipamento_id = c.equipamento_id and e.obra_id = c.obra_id and e.tipo = 'entrada' and e.status = 'finalizado' and e.data_hora <= c.data_hora order by e.data_hora desc limit 1;
    if found then
      update ocorrencias o set descricao = o.descricao || ' · estava OK na entrada'
      from chk_respostas rs join chk_respostas re on re.chk_id = ent.id and re.item_id = rs.item_id and re.resposta = 'ok'
      where rs.chk_id = p_id and rs.resposta = 'nao_ok' and o.chk_id = p_id and o.descricao like rs.grupo || ': ' || rs.descricao || '%';
      if array_position(array['vazio','1/4','1/2','3/4','cheio'], c.tanque) < array_position(array['vazio','1/4','1/2','3/4','cheio'], ent.tanque) then
        insert into ocorrencias (obra_id, equipamento_id, chk_id, tipo, descricao)
        values (c.obra_id, c.equipamento_id, p_id, 'corretiva', 'Diferença entrada × saída: tanque entrou ' || ent.tanque || ' e saiu ' || c.tanque);
      end if;
      insert into ocorrencias (obra_id, equipamento_id, chk_id, tipo, descricao)
      select c.obra_id, c.equipamento_id, p_id, 'corretiva', 'Diferença entrada × saída: acessório "' || a.k || '" veio na entrada e não consta na saída'
      from jsonb_each(case when jsonb_typeof(ent.acessorios) = 'object' then ent.acessorios else '{}'::jsonb end) a(k, v)
      where a.v = 'true'::jsonb and coalesce(case when jsonb_typeof(c.acessorios) = 'object' then c.acessorios -> a.k end, 'false'::jsonb) <> 'true'::jsonb;
    end if;
  end if;
  perform set_config('app.rpc', '', true);
end$t$);

-- movimentação do equipamento entre obras (ou devolução ao pátio), com data, medidor e observação no histórico
create function equip_mover(p_equip uuid, p_obra uuid, p_servico text, p_medidor numeric, p_data date default current_date, p_obs text default null) returns void
language plpgsql security definer set search_path = public as $$
declare e equipamentos;
begin
  select * into e from equipamentos where id = p_equip for update;
  if not found or meu_perfil() not in ('adm_equip','engenheiro','diretor') or (e.obra_id is not null and not acesso_obra(e.obra_id)) or (p_obra is not null and not acesso_obra(p_obra)) then
    raise exception 'Sem permissão para movimentar este equipamento.'; end if;
  if p_obra is not distinct from e.obra_id then raise exception 'O equipamento já está nesta obra.'; end if;
  if p_medidor is null then raise exception 'Informe o horímetro ou odômetro na movimentação.'; end if;
  if exists (select 1 from equip_alocacoes a where a.equipamento_id = p_equip and a.medidor > p_medidor) then raise exception 'O medidor informado é menor que o da movimentação anterior.'; end if;
  if e.obra_id is not null and exists (select 1 from equip_apontamentos a where a.equipamento_id = p_equip and a.obra_id = e.obra_id and a.data > p_data) then
    raise exception 'Há apontamento na obra atual depois de %.', to_char(p_data, 'DD/MM/YYYY'); end if;
  update equipamentos set obra_id = p_obra, servico = case when p_obra is null then null else coalesce(p_servico, servico) end,
         situacao = case when p_obra is null then 'a_disposicao' else situacao end where id = p_equip;
  update equip_alocacoes set ate = p_data where equipamento_id = p_equip and ate = current_date and obra_id is not distinct from e.obra_id;
  update equip_alocacoes set de = p_data, medidor = p_medidor, obs = p_obs where equipamento_id = p_equip and ate is null;
  if p_obra is null then
    insert into equip_alocacoes (equipamento_id, obra_id, servico, de, ate, medidor, obs) values (p_equip, e.obra_id, e.servico, p_data, p_data, p_medidor, coalesce(p_obs, 'Saída da obra'));
  end if;
end $$;
revoke execute on function equip_mover(uuid, uuid, text, numeric, date, text) from public, anon;
grant execute on function equip_mover(uuid, uuid, text, numeric, date, text) to authenticated;
