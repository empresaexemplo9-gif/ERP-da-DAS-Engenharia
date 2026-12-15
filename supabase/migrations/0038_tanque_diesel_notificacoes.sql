-- EAR · Diesel pelo tanque da obra (seção 6.3) e avisos a quem precisa agir (7.2, 6.7, 8.2)

-- ---------------------------------------------------------------- tanque: o abastecimento baixa o estoque do depósito
alter table depositos
  add column insumo_id uuid references insumos(id),            -- o combustível guardado neste depósito (tanque ou comboio)
  add column minimo numeric check (minimo >= 0);                -- abaixo disto, a tela sugere pedir carga
alter table equip_apontamentos
  add column deposito_id uuid references depositos(id),        -- de onde saiu o diesel (em branco = posto ou cartão)
  add column abast_origem text check (abast_origem in ('tanque','comboio','cartao','posto')),
  add column medidor_abast numeric;                             -- horímetro ou odômetro no momento do abastecimento
alter table est_mov add column apontamento_id uuid references equip_apontamentos(id) on delete cascade;
alter table est_mov drop constraint est_mov_tipo_check;
alter table est_mov add constraint est_mov_tipo_check check (tipo in ('requisicao','transferencia','inventario','abastecimento'));

-- a saída do tanque acompanha o apontamento: nasce, muda e some junto com ele
create function fn_apont_tanque() returns trigger language plpgsql security definer set search_path = public as $$
declare d depositos; r equip_apontamentos; cod text;
begin
  if tg_op in ('UPDATE','DELETE') then delete from est_mov where apontamento_id = old.id; end if;
  if tg_op = 'DELETE' then return old; end if;
  r := new;
  if r.deposito_id is not null and r.litros > 0 then
    select * into d from depositos where id = r.deposito_id;
    if d.obra_id <> r.obra_id then raise exception 'O tanque escolhido é de outra obra.'; end if;
    if d.insumo_id is null then raise exception 'O depósito "%" não tem o combustível definido. Informe o insumo no cadastro do depósito.', d.nome; end if;
    select codigo into cod from equipamentos where id = r.equipamento_id;
    insert into est_mov (obra_id, deposito_id, insumo_id, data, tipo, quantidade, obs, apontamento_id)
    values (r.obra_id, r.deposito_id, d.insumo_id, r.data, 'abastecimento', -r.litros, 'Abastecimento de ' || cod, r.id);
  end if;
  return new;
end $$;
create trigger trg_tanque after insert or update or delete on equip_apontamentos for each row execute function fn_apont_tanque();
revoke execute on function fn_apont_tanque() from public, anon;

-- ---------------------------------------------------------------- avisos
create table notificacoes (
  id uuid primary key default gen_random_uuid(),
  perfil perfil_t,                       -- para todos de um perfil com acesso à obra...
  user_id uuid,                          -- ...ou para uma pessoa
  obra_id uuid references obras(id) on delete cascade,
  titulo text not null, corpo text, tela text,
  criado_em timestamptz not null default now(),
  lida_por uuid[] not null default '{}'
);
create index on notificacoes (criado_em desc);
alter table notificacoes enable row level security;
revoke all on notificacoes from anon;
grant select on notificacoes to authenticated;
create policy sel on notificacoes for select to authenticated
  using ((user_id = auth.uid() or (user_id is null and perfil = meu_perfil())) and (obra_id is null or eh('diretor','financeiro','dp') or acesso_obra(obra_id)));

create function notificar(p_perfil perfil_t, p_user uuid, p_obra uuid, p_titulo text, p_corpo text, p_tela text) returns void
language sql security definer set search_path = public as $$
  insert into notificacoes (perfil, user_id, obra_id, titulo, corpo, tela) values (p_perfil, p_user, p_obra, p_titulo, p_corpo, p_tela)
$$;
create function notif_ler(p_id uuid default null) returns void     -- em branco = marca todas como lidas
language sql security definer set search_path = public as $$
  update notificacoes set lida_por = lida_por || auth.uid()
  where (p_id is null or id = p_id) and not (auth.uid() = any (lida_por))
    and (user_id = auth.uid() or (user_id is null and perfil = meu_perfil())) and (obra_id is null or meu_perfil() in ('diretor','financeiro','dp') or acesso_obra(obra_id))
$$;

-- compra: avisa quem precisa agir em cada passo
create function fn_compra_notifica() returns trigger language plpgsql security definer set search_path = public as $$
declare doc text; f text; v numeric;
begin
  if new.status is not distinct from old.status then return new; end if;
  select razao into f from fornecedores where id = new.fornecedor_id;
  select coalesce(sum(valor_total), 0) into v from compra_itens where compra_id = new.id;
  doc := new.tipo_doc || ' ' || new.numero || ' · ' || coalesce(f, '') || ' · R$ ' || translate(to_char(v, 'FM999,999,990.00'), ',.', '.,');
  if new.status = 'aguardando_engenheiro' then perform notificar('engenheiro', null, new.obra_id, 'Compra aguardando a sua aprovação', doc, 'compras');
  elsif new.status = 'aguardando_diretor' then perform notificar('diretor', null, new.obra_id, 'Compra aguardando a aprovação do diretor', doc, 'compras');
  elsif new.status = 'devolvida' then perform notificar(null, new.created_by, new.obra_id, 'Compra devolvida para correção', doc || coalesce(' · ' || new.motivo, ''), 'compras');
  elsif new.status = 'aprovada' then perform notificar('financeiro', null, new.obra_id, 'Compra aprovada: programar o pagamento', doc, 'financeiro');
  end if;
  return new;
end $$;
create trigger trg_notifica after update of status on compras for each row execute function fn_compra_notifica();

-- checklist contestado pelo dono do equipamento: avisa o ADM de equipamentos e o engenheiro
create function fn_chk_notifica() returns trigger language plpgsql security definer set search_path = public as $$
declare e text;
begin
  if new.validacao = 'contestado' and new.validacao is distinct from old.validacao then
    select codigo || ' · ' || descricao into e from equipamentos where id = new.equipamento_id;
    perform notificar('adm_equip', null, new.obra_id, 'Checklist contestado pelo dono do equipamento', e || coalesce(' · ' || new.validacao_comentario, ''), 'equipamentos');
    perform notificar('engenheiro', null, new.obra_id, 'Checklist contestado pelo dono do equipamento', e || coalesce(' · ' || new.validacao_comentario, ''), 'equipamentos');
  end if;
  return new;
end $$;
create trigger trg_notifica after update of validacao on chk for each row execute function fn_chk_notifica();

-- admissão: avisa o DP quando a obra envia e a obra quando o DP finaliza ou devolve
create function fn_colab_notifica() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.situacao is not distinct from old.situacao then return new; end if;
  if new.situacao = 'enviada_dp' then perform notificar('dp', null, new.obra_id, 'Admissão enviada pela obra', new.nome, 'colaboradores');
  elsif new.situacao = 'ativo' and old.situacao in ('enviada_dp','em_levantamento','devolvida') then perform notificar('adm', null, new.obra_id, 'Contratação finalizada pelo DP', new.nome || coalesce(' · chapa ' || new.chapa, ''), 'colaboradores');
  elsif new.situacao = 'devolvida' then perform notificar('adm', null, new.obra_id, 'Admissão devolvida pelo DP', new.nome || coalesce(' · ' || new.motivo, ''), 'colaboradores');
  end if;
  return new;
end $$;
create trigger trg_notifica after update of situacao on colaboradores for each row execute function fn_colab_notifica();

revoke execute on function notificar(perfil_t, uuid, uuid, text, text, text), notif_ler(uuid), fn_compra_notifica(), fn_chk_notifica(), fn_colab_notifica() from public, anon;
revoke execute on function notificar(perfil_t, uuid, uuid, text, text, text) from authenticated;
grant execute on function notif_ler(uuid) to authenticated;

-- ---------------------------------------------------------------- estoque: o saldo é o mesmo para todos os perfis que o enxergam
-- (antes, quem não via compras, como o ADM de equipamentos, via o saldo sem as entradas por compra)
create function est_movimentos() returns table (obra_id uuid, deposito_id uuid, insumo_id uuid, data date, origem text, quantidade numeric, documento text, por text)
language sql stable security definer set search_path = public as $$
  select x.* from (
    select c.obra_id, i.deposito_id, i.insumo_id, c.data_emissao, 'compra'::text, round(i.quantidade * s.fator_conversao, 4), c.tipo_doc || ' ' || c.numero, c.criado_por_nome
    from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
    where i.deposito_id is not null and c.status not in ('rascunho','cancelada')
    union all
    select p.obra_id, p.deposito_id, p.insumo_id, p.data, 'producao', -p.material_qtd, p.servico || coalesce(' · ' || p.frente, ''), null
    from producao p where p.deposito_id is not null and p.insumo_id is not null and p.material_qtd is not null
    union all
    select m.obra_id, m.deposito_id, m.insumo_id, m.data, m.tipo, m.quantidade, m.obs, m.por from est_mov m) x(obra_id, deposito_id, insumo_id, data, origem, quantidade, documento, por)
  where auth.uid() is null or (meu_perfil() in ('diretor','engenheiro','controller','adm','adm_equip') and acesso_obra(x.obra_id))
$$;
create or replace view v_estoque_mov with (security_invoker = true) as select * from est_movimentos();
revoke execute on function est_movimentos() from public, anon;
grant execute on function est_movimentos() to authenticated;
