-- EAR · Caixa da obra com comprovante, responsável e prestação de contas; cancelamento de lançamento de custo com motivo registrado

alter table lancamentos_custo add column cancelado_motivo text, add column cancelado_por text, add column cancelado_em timestamptz, add column responsavel text;

create function fn_lanc_regras() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if tg_op = 'INSERT' and new.origem = 'caixa' and coalesce(trim(new.anexo_path), '') = '' then
    raise exception 'Anexe o comprovante da despesa do caixa (nota, cupom ou recibo).'; end if;
  if tg_op = 'UPDATE' and old.cancelado and not new.cancelado then raise exception 'Lançamento cancelado não volta a valer; faça um novo lançamento.'; end if;
  if new.cancelado and (tg_op = 'INSERT' or not old.cancelado) then
    if coalesce(trim(new.cancelado_motivo), '') = '' then raise exception 'Informe o motivo do cancelamento.'; end if;
    new.cancelado_por := meu_nome(); new.cancelado_em := now();
  end if;
  return new;
end $$;
create trigger trg_regras before insert or update on lancamentos_custo for each row execute function fn_lanc_regras();

-- dinheiro entregue ao responsável pelo caixa da obra (adiantamento e reposições)
create table caixa_reposicoes (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null default current_date,
  valor numeric not null check (valor > 0),
  responsavel text not null check (length(trim(responsavel)) > 0),
  documento text, obs text, criado_por text default meu_nome(), criado_em timestamptz not null default now()
);
alter table caixa_reposicoes enable row level security;
revoke all on caixa_reposicoes from anon; grant select, insert, update, delete on caixa_reposicoes to authenticated;
create policy sel on caixa_reposicoes for select to authenticated using (eh('diretor','engenheiro','controller','adm','financeiro') and acesso_obra(obra_id));
create policy esc on caixa_reposicoes for all to authenticated using (eh('diretor','controller','financeiro') and acesso_obra(obra_id)) with check (eh('diretor','controller','financeiro') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on caixa_reposicoes for each row execute function fn_audit();

-- prestação de contas: quanto foi entregue, quanto foi gasto com comprovante e o saldo em mãos
create function caixa_saldo(p_obra uuid) returns table (entregue numeric, gasto numeric, saldo numeric, fundo numeric, ultima_reposicao date)
language sql stable security definer set search_path = public as $$
  select r.v, g.v, r.v - g.v, o.caixa_fundo, r.d
  from obras o,
       (select coalesce(sum(valor), 0) v, max(data) d from caixa_reposicoes where obra_id = p_obra) r,
       (select coalesce(sum(valor), 0) v from lancamentos_custo where obra_id = p_obra and origem = 'caixa' and not cancelado) g
  where o.id = p_obra and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','adm','financeiro')
$$;
revoke execute on function fn_lanc_regras(), caixa_saldo(uuid) from public, anon;
grant execute on function caixa_saldo(uuid) to authenticated;
