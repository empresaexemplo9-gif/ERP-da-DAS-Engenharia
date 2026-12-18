-- Negociações de preço com aprovação (opcional) e aplicação ao planejamento ou à projeção em rascunho;
-- DGP com o custo no serviço em que o colaborador trabalhou no mês do erro.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. negociações: aprovação do diretor (quando a regra exigir) e aplicação do preço a um recurso
alter table negociacoes_preco add column aprovada_por text, add column aprovada_em timestamptz, add column aplicada_em timestamptz, add column aplicada_onde text;
create function fn_negociacao_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'INSERT' then new.aprovada_por := null; new.aprovada_em := null; new.aplicada_em := null; new.aplicada_onde := null; return new; end if;
  if old.aplicada_em is not null then raise exception 'Negociação já aplicada: registre uma nova para mudar o preço.'; end if;
  if (new.aprovada_por, new.aprovada_em, new.aplicada_em, new.aplicada_onde) is distinct from (old.aprovada_por, old.aprovada_em, old.aplicada_em, old.aplicada_onde) then raise exception 'Aprovação e aplicação são feitas pelos botões da tela.'; end if;
  if old.aprovada_em is not null and (new.preco_negociado, new.descricao, new.aplica) is distinct from (old.preco_negociado, old.descricao, old.aplica) then new.aprovada_por := null; new.aprovada_em := null; end if;   -- mudou depois de aprovada: volta a precisar de aprovação
  return new;
end $$;
create trigger trg_guard before insert or update on negociacoes_preco for each row execute function fn_negociacao_guard();
create function negociacao_aprovar(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare n negociacoes_preco;
begin
  select * into n from negociacoes_preco where id = p_id for update;
  if not found or meu_perfil() <> 'diretor' or not acesso_obra(n.obra_id) then raise exception 'Só o diretor aprova a negociação de preço.'; end if;
  if n.aprovada_em is not null then raise exception 'Negociação já aprovada.'; end if;
  perform set_config('app.rpc', '1', true);
  update negociacoes_preco set aprovada_por = meu_nome(), aprovada_em = now() where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;
create function negociacao_aplicar(p_id uuid, p_recurso uuid) returns text language plpgsql security definer set search_path = public as $$
declare n negociacoes_preco; v_onde text; v_antes numeric;
begin
  select * into n from negociacoes_preco where id = p_id for update;
  if not found or meu_perfil() not in ('engenheiro','diretor') or not acesso_obra(n.obra_id) then raise exception 'Negociação não encontrada.'; end if;
  if n.aplicada_em is not null then raise exception 'Negociação já aplicada.'; end if;
  if n.aplica = 'historico' then raise exception 'Esta negociação é só histórico: mude “onde se aplica” para planejamento ou projeção.'; end if;
  if regra_b('negociacao_exige_aprovacao', false, n.obra_id) and n.aprovada_em is null then raise exception 'Pela regra da empresa, a negociação precisa da aprovação do diretor antes de ser aplicada.'; end if;
  if n.validade is not null and n.validade < current_date then raise exception 'A negociação venceu em %.', to_char(n.validade, 'DD/MM/YYYY'); end if;
  perform set_config('app.rpc', '1', true);
  if n.aplica = 'planejamento' then
    select r.preco, 'planejamento ' || p.ano || ' v' || p.versao || ' · ' || s.servico || ' · ' || r.descricao into v_antes, v_onde
    from plan_recursos r join plan_servicos s on s.id = r.plan_servico_id join planejamentos p on p.id = s.plan_id where r.id = p_recurso and p.obra_id = n.obra_id and p.status = 'rascunho';
    if not found then raise exception 'Escolha um recurso de um planejamento em rascunho desta obra (o plano aprovado é congelado: crie uma nova versão).'; end if;
    update plan_recursos set preco = n.preco_negociado where id = p_recurso;
  else
    select r.preco, 'projeção ' || p.numero || ' de ' || p.ano || ' · ' || s.servico || ' · ' || r.descricao into v_antes, v_onde
    from projecao_recursos r join projecao_servicos s on s.id = r.projecao_servico_id join projecoes p on p.id = s.projecao_id where r.id = p_recurso and p.obra_id = n.obra_id and p.status = 'rascunho';
    if not found then raise exception 'Escolha um recurso da cópia do plano de uma projeção em rascunho desta obra.'; end if;
    update projecao_recursos set preco = n.preco_negociado where id = p_recurso;
  end if;
  update negociacoes_preco set aplicada_em = now(), aplicada_onde = v_onde || ' (de ' || coalesce(v_antes::text, '—') || ' para ' || n.preco_negociado || ')', preco_anterior = coalesce(preco_anterior, v_antes) where id = p_id;
  perform set_config('app.rpc', '', true);
  return v_onde;
end $$;
revoke execute on function fn_negociacao_guard(), negociacao_aprovar(uuid), negociacao_aplicar(uuid, uuid) from public, anon;
grant execute on function negociacao_aprovar(uuid), negociacao_aplicar(uuid, uuid) to authenticated;

-- 2. DGP: o custo do mês de referência vai para o serviço em que o colaborador mais trabalhou naquele mês (pelo ponto); sem ponto, o do cadastro
select pg_temp._troca('dgp_transicao(uuid, text, text)'::regprocedure, '(d.obra_id, fim, col.servico,',
  '(d.obra_id, fim, coalesce((select pd.servico from ponto_dias pd where pd.colaborador_id = d.colaborador_id and pd.obra_id = d.obra_id and pd.data >= d.competencia_ref and pd.data < d.competencia_ref + interval ''1 month'' and pd.servico is not null group by pd.servico order by count(*) desc, pd.servico limit 1), col.servico),');
