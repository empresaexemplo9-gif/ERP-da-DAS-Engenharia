-- Custo de terceiro lançado à mão (e aluguel de alojamento) passa por engenheiro e diretor antes de virar conta a pagar liberada.
alter table lancamentos_custo add column aprovacao text check (aprovacao in ('aguardando_engenheiro','aguardando_diretor','aprovada')),
  add column aprovado_por text, add column aprovado_em timestamptz;

create function fn_terceiro_aprovacao() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if tg_op = 'INSERT' then
    if new.origem = 'terceiro' and new.terc_medicao_id is null then
      new.aprovacao := case meu_perfil() when 'diretor' then 'aprovada' when 'engenheiro' then 'aguardando_diretor' else 'aguardando_engenheiro' end;
      if new.aprovacao = 'aprovada' then new.aprovado_por := meu_nome(); new.aprovado_em := now(); end if;
      perform notificar(case when new.aprovacao = 'aguardando_engenheiro' then 'engenheiro' else 'diretor' end::perfil_t, null, new.obra_id,
                        'Custo de terceiro aguardando aprovação', new.descricao || ' · R$ ' || to_char(new.valor, 'FM999G999G990D00'), 'outros')
        where new.aprovacao <> 'aprovada';
    else new.aprovacao := null;
    end if;
  elsif not em_rpc() and (new.aprovacao is distinct from old.aprovacao or new.aprovado_por is distinct from old.aprovado_por) then
    raise exception 'A aprovação do custo de terceiro é feita pelo botão “Aprovar”.';
  elsif not em_rpc() and old.aprovacao = 'aprovada' and meu_perfil() <> 'diretor' and (new.valor is distinct from old.valor or new.fornecedor_id is distinct from old.fornecedor_id or new.vencimento is distinct from old.vencimento) then
    raise exception 'Custo de terceiro já aprovado: valor, fornecedor e vencimento só mudam pelo diretor.';
  end if;
  return new;
end $$;
create trigger trg_terc_aprov before insert or update on lancamentos_custo for each row execute function fn_terceiro_aprovacao();

create function custo_terceiro_aprovar(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare l lancamentos_custo; p perfil_t := meu_perfil(); novo text;
begin
  select * into l from lancamentos_custo where id = p_id for update;
  if not found or not acesso_obra(l.obra_id) or l.origem <> 'terceiro' or l.cancelado then raise exception 'Lançamento não encontrado.'; end if;
  if l.aprovacao = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := case when p = 'diretor' then 'aprovada' else 'aguardando_diretor' end;
  elsif l.aprovacao = 'aguardando_diretor' and p = 'diretor' then novo := 'aprovada';
  else raise exception 'Este lançamento não está aguardando a sua aprovação.'; end if;
  perform set_config('app.rpc', '1', true);
  update lancamentos_custo set aprovacao = novo, aprovado_por = case when novo = 'aprovada' then meu_nome() end, aprovado_em = case when novo = 'aprovada' then now() end where id = p_id;
  perform set_config('app.rpc', '', true);
  if novo = 'aguardando_diretor' then perform notificar('diretor', null, l.obra_id, 'Custo de terceiro aguardando aprovação', l.descricao, 'outros'); end if;
  return novo;
end $$;
revoke execute on function custo_terceiro_aprovar(uuid), fn_terceiro_aprovacao() from public, anon;
grant execute on function custo_terceiro_aprovar(uuid) to authenticated;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('fin_titulos(uuid)',
  'coalesce(l.vencimento, l.data + coalesce(f.prazo_dias, 30)), l.valor, ''aberto'', null',
  'coalesce(l.vencimento, l.data + coalesce(f.prazo_dias, 30)), l.valor, case when l.aprovacao in (''aguardando_engenheiro'',''aguardando_diretor'') then ''pendente_aprovacao'' else ''aberto'' end, null');
