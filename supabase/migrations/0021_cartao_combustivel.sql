-- ERP DAS Engenharia · Integração: extrato do cartão combustível, para conferir com o diesel apontado
-- O extrato não gera custo (o custo entra pela fatura da operadora, em Compras); serve para conferência.

create table comb_cartao (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null,
  hora text,
  placa text not null,                               -- placa ou código de frota, como veio no extrato (sem traço e em maiúsculas)
  equipamento_id uuid references equipamentos(id),   -- reconhecido pela placa ou pelo código de frota; pode ser corrigido à mão
  litros numeric not null check (litros > 0),
  valor numeric not null default 0 check (valor >= 0),
  medidor numeric,
  posto text, produto text, motorista text, cupom text,
  chave text not null,                               -- identifica a transação no arquivo: evita importar duas vezes
  arquivo text,
  importado_por text default meu_nome(),
  importado_em timestamptz not null default now(),
  unique (obra_id, chave)
);
create index on comb_cartao (obra_id, data);

create function comb_equipamento(p_placa text) returns uuid
language sql stable security definer set search_path = public as $$
  select e.id from equipamentos e
  where upper(regexp_replace(coalesce(e.placa, ''), '[^A-Za-z0-9]', '', 'g')) = p_placa
     or upper(regexp_replace(e.codigo, '[^A-Za-z0-9]', '', 'g')) = p_placa
  order by e.ativo desc, e.codigo limit 1
$$;

create function fn_comb_cartao() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.placa := upper(regexp_replace(new.placa, '[^A-Za-z0-9]', '', 'g'));
  if new.placa = '' then raise exception 'Transação sem placa ou código de frota.'; end if;
  if new.equipamento_id is null then new.equipamento_id := comb_equipamento(new.placa); end if;
  return new;
end $$;
create trigger trg_calc before insert or update on comb_cartao for each row execute function fn_comb_cartao();
create trigger trg_audit after update or delete on comb_cartao for each row execute function fn_audit();

alter table comb_cartao enable row level security;
revoke all on comb_cartao from anon;
grant select, insert, update, delete on comb_cartao to authenticated;
create policy sel on comb_cartao for select to authenticated using (eh('diretor','engenheiro','controller','adm_equip') and acesso_obra(obra_id));
create policy esc on comb_cartao for all to authenticated
  using (eh('diretor','engenheiro','adm_equip') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','adm_equip') and acesso_obra(obra_id));

-- grava o extrato lido pela tela: o que já foi importado antes é ignorado
create function comb_importar(p_obra uuid, p_arquivo text, p_linhas jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n_total int; n_novas int; n_sem int;
begin
  if meu_perfil() not in ('diretor','engenheiro','adm_equip') or not acesso_obra(p_obra) then raise exception 'Seu perfil não importa o extrato do cartão combustível desta obra.'; end if;
  n_total := jsonb_array_length(coalesce(p_linhas, '[]'));
  if n_total = 0 then raise exception 'O arquivo não tem transações para importar.'; end if;
  with novas as (
    insert into comb_cartao (obra_id, data, hora, placa, litros, valor, medidor, posto, produto, motorista, cupom, chave, arquivo)
    select p_obra, x.data, nullif(x.hora, ''), x.placa, x.litros, coalesce(x.valor, 0), x.medidor, nullif(x.posto, ''), nullif(x.produto, ''), nullif(x.motorista, ''), nullif(x.cupom, ''), x.chave, p_arquivo
    from jsonb_to_recordset(p_linhas) x(data date, hora text, placa text, litros numeric, valor numeric, medidor numeric, posto text, produto text, motorista text, cupom text, chave text)
    on conflict (obra_id, chave) do nothing
    returning equipamento_id)
  select count(*), count(*) filter (where equipamento_id is null) into n_novas, n_sem from novas;
  return jsonb_build_object('novas', n_novas, 'repetidas', n_total - n_novas, 'sem_equipamento', n_sem);
end $$;

-- cartão × apontamento, por equipamento, no período (a linha sem equipamento reúne as placas não reconhecidas)
create function comb_conferencia(p_obra uuid, p_ini date, p_fim date) returns table (
  equipamento_id uuid, equipamento text, transacoes int, litros_cartao numeric, valor_cartao numeric, litros_apontados numeric, diferenca numeric, preco_medio numeric)
language sql stable security definer set search_path = public as $$
  with c as (select equipamento_id, count(*)::int n, sum(litros) l, sum(valor) v from comb_cartao
             where obra_id = p_obra and data between p_ini and p_fim group by 1),
       a as (select equipamento_id, sum(litros) l from equip_apontamentos where obra_id = p_obra and data between p_ini and p_fim group by 1 having sum(litros) > 0)
  select coalesce(c.equipamento_id, a.equipamento_id), case when e.id is null then null else e.codigo || ' · ' || e.descricao end,
         coalesce(c.n, 0), coalesce(c.l, 0), coalesce(c.v, 0), coalesce(a.l, 0), coalesce(c.l, 0) - coalesce(a.l, 0),
         case when c.l > 0 then round(c.v / c.l, 4) end
  from c full join a on a.equipamento_id = c.equipamento_id
  left join equipamentos e on e.id = coalesce(c.equipamento_id, a.equipamento_id)
  where meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
$$;

revoke execute on function comb_equipamento(text), fn_comb_cartao(), comb_importar(uuid, text, jsonb), comb_conferencia(uuid, date, date) from public, anon;
grant execute on function comb_equipamento(text), comb_importar(uuid, text, jsonb), comb_conferencia(uuid, date, date) to authenticated;
