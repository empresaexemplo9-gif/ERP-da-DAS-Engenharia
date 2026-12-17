-- Equipe do dia no ponto (trocar a equipe do colaborador não muda relatórios nem preço de alimentação de datas passadas)
-- e valor da NF emitida na medição (depois da emissão, faturamento e impostos seguem o valor da nota).

alter table ponto_dias add column equipe_id uuid references equipes(id);
update ponto_dias d set equipe_id = c.equipe_id from colaboradores c where c.id = d.colaborador_id and c.equipe_id is not null;
create function fn_ponto_equipe() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.equipe_id is null then select c.equipe_id into new.equipe_id from colaboradores c where c.id = new.colaborador_id; end if;
  return new;
end $$;
create trigger trg_equipe before insert on ponto_dias for each row execute function fn_ponto_equipe();

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('he_acima_painel(uuid, date, date)', 'left join equipes e on e.id = c.equipe_id', 'left join equipes e on e.id = coalesce(d.equipe_id, c.equipe_id)');
select pg_temp._troca('prod_he(uuid, date, date)', 'join equipes e on e.id = c.equipe_id', 'join equipes e on e.id = coalesce(pd.equipe_id, c.equipe_id)');
select pg_temp._troca('alim_mapa(uuid, date, date)', 'select pd.data, c.equipe_id, r.refeicao', 'select pd.data, coalesce(pd.equipe_id, c.equipe_id) equipe_id, r.refeicao');
select pg_temp._troca('alim_rateio(uuid, date, date, uuid)', 'alim_regra(p_obra, pd.data, r.refeicao, c.equipe_id)', 'alim_regra(p_obra, pd.data, r.refeicao, coalesce(pd.equipe_id, c.equipe_id))');
select pg_temp._troca('fn_alim_trava()', 'alim_regra(new.obra_id, pd.data, r.refeicao, c.equipe_id)', 'alim_regra(new.obra_id, pd.data, r.refeicao, coalesce(pd.equipe_id, c.equipe_id))');

-- valor da NF emitida
alter table medicoes add column nf_valor numeric check (nf_valor is null or nf_valor > 0);
do $$ declare d text := pg_get_viewdef('v_faturamento'::regclass, false); n text;
begin
  n := regexp_replace(d, 'm\.nf_numero,\s+COALESCE\(', 'm.nf_numero, COALESCE(m.nf_valor, ');
  if n = d then raise exception 'Trecho não encontrado em v_faturamento'; end if;
  execute 'create or replace view v_faturamento with (security_invoker = true) as ' || n;
end $$;
create function medicao_nf_valor(p_id uuid, p_valor numeric) returns void
language plpgsql security definer set search_path = public as $$
declare m medicoes;
begin
  select * into m from medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) or meu_perfil() not in ('engenheiro','diretor') then raise exception 'Medição não encontrada.'; end if;
  if m.status <> 'aprovada' then raise exception 'O valor da NF só é informado depois da aprovação da medição.'; end if;
  if mes_fechado(m.obra_id, m.competencia) then raise exception 'Mês fechado.'; end if;
  if p_valor is not null and p_valor <= 0 then raise exception 'Informe o valor da NF.'; end if;
  perform set_config('app.rpc', '1', true);
  update medicoes set nf_valor = p_valor where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;
revoke execute on function medicao_nf_valor(uuid, numeric), fn_ponto_equipe() from public, anon;
grant execute on function medicao_nf_valor(uuid, numeric) to authenticated;

-- exclusão de produção e de apontamento de equipamento só com motivo; o registro excluído fica inteiro na auditoria, com o motivo
create function fn_exclusao_motivo() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() or coalesce(current_setting('app.motivo', true), '') <> '' then return old; end if;
  raise exception 'Informe o motivo da exclusão.';
end $$;
create trigger trg_excl_motivo before delete on producao for each row execute function fn_exclusao_motivo();
create trigger trg_excl_motivo before delete on equip_apontamentos for each row execute function fn_exclusao_motivo();
-- roda com as permissões de quem chama: as regras de acesso e de mês fechado continuam valendo
create function excluir_com_motivo(p_tabela text, p_id uuid, p_motivo text) returns void
language plpgsql set search_path = public as $$
declare n int;
begin
  if p_tabela not in ('producao','equip_apontamentos') then raise exception 'Tabela não permitida.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da exclusão.'; end if;
  perform set_config('app.motivo', 'Exclusão: ' || trim(p_motivo), true);
  execute format('delete from %I where id = $1', p_tabela) using p_id;
  get diagnostics n = row_count;
  perform set_config('app.motivo', '', true);
  if n = 0 then raise exception 'Registro não encontrado ou sem permissão para excluir.'; end if;
end $$;
revoke execute on function excluir_com_motivo(text, uuid, text), fn_exclusao_motivo() from public, anon;
grant execute on function excluir_com_motivo(text, uuid, text) to authenticated;
