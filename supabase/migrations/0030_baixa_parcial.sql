-- ERP DAS Engenharia · Baixa parcial de um título (a pagar ou a receber)
-- Cada pagamento parcial vira uma linha paga própria (com data, conta e valor) e o título original segue em aberto
-- pelo saldo. Assim saldo dos bancos, fluxo de caixa, conciliação, arquivo ao banco e contabilidade enxergam a parte
-- paga na data certa sem regra especial. A última parte é quitada pela baixa normal.

create table fin_parciais (
  id uuid primary key default gen_random_uuid(),
  origem text not null, origem_id text not null,
  seq int not null,
  obra_id uuid,
  conta_id uuid not null references fin_contas(id),
  forma text,
  data date not null,
  valor numeric not null check (valor > 0),
  por text default meu_nome(), em timestamptz not null default now(),
  unique (origem, origem_id, seq)
);
alter table fin_parciais enable row level security;
revoke all on fin_parciais from anon;
grant select on fin_parciais to authenticated;
create policy sel on fin_parciais for select to authenticated using (eh('financeiro','diretor'));   -- gravação só pelas funções
create trigger trg_audit after insert or update or delete on fin_parciais for each row execute function fn_audit();

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

-- títulos: o valor do título aberto passa a ser o saldo; cada parcial aparece como linha paga (identificador com "#n")
select pg_temp._troca('fin_titulos(uuid)',
'  from base b left join fin_estado e on e.origem = b.origem and e.origem_id = b.origem_id
  where meu_perfil() in (''financeiro'',''diretor'') and b.valor > 0 and (p_obra is null or b.obra_id = p_obra)',
'  from base b left join fin_estado e on e.origem = b.origem and e.origem_id = b.origem_id
  left join (select origem, origem_id, sum(valor) pago from fin_parciais group by 1, 2) pp on pp.origem = b.origem and pp.origem_id = b.origem_id
  where meu_perfil() in (''financeiro'',''diretor'') and b.valor > 0 and (p_obra is null or b.obra_id = p_obra)
  union all
  select b.origem, b.origem_id || ''#'' || p.seq, b.tipo, b.obra_id, b.descricao || '' · parcial '' || p.seq, b.favorecido, b.documento, b.vencimento, p.valor,
         ''pago'', null, p.conta_id, p.forma, p.data, p.valor, 0, 0, 0
  from base b join fin_parciais p on p.origem = b.origem and p.origem_id = b.origem_id
  where meu_perfil() in (''financeiro'',''diretor'') and (p_obra is null or b.obra_id = p_obra)');

select pg_temp._troca('fin_titulos(uuid)', 'b.vencimento, b.valor,', 'b.vencimento, b.valor - coalesce(pp.pago, 0),');

create function fin_parcial(p_origem text, p_id text, p_data date, p_conta uuid, p_valor numeric, p_forma text default null) returns numeric
language plpgsql security definer set search_path = public as $$
declare t record;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor registra pagamentos e recebimentos.'; end if;
  if p_data is null or p_conta is null or coalesce(p_valor, 0) <= 0 then raise exception 'Informe data, conta e valor.'; end if;
  if p_data > current_date then raise exception 'A data da baixa não pode ser futura.'; end if;
  if not exists (select 1 from fin_contas where id = p_conta) then raise exception 'Conta não encontrada.'; end if;
  perform pg_advisory_xact_lock(hashtext(p_origem || ':' || p_id));
  select * into t from fin_titulos(null) f where f.origem = p_origem and f.origem_id = p_id;
  if not found or t.situacao not in ('aberto','programado') then
    raise exception 'Título não está disponível para baixa: precisa estar aprovado (ou com NF emitida) e ainda em aberto.'; end if;
  if p_valor >= t.valor then raise exception 'A baixa parcial precisa ser menor que o saldo do título (%). Para quitar, use a baixa normal.', t.valor; end if;
  insert into fin_parciais (origem, origem_id, seq, obra_id, conta_id, forma, data, valor)
  values (p_origem, p_id, coalesce((select max(seq) from fin_parciais where origem = p_origem and origem_id = p_id), 0) + 1, t.obra_id, p_conta, p_forma, p_data, p_valor);
  return t.valor - p_valor;   -- saldo que continua em aberto
end $$;
revoke execute on function fin_parcial(text, text, date, uuid, numeric, text) from public, anon;
grant execute on function fin_parcial(text, text, date, uuid, numeric, text) to authenticated;

-- estorno de uma baixa parcial (identificador com "#n"): apaga a parcial, com o motivo na auditoria
select pg_temp._troca('fin_estornar(text, text, text)',
'  perform set_config(''app.rpc'', ''1'', true);
  perform set_config(''app.motivo'', ''Estorno: '' || p_motivo, true);',
'  if position(''#'' in p_id) > 0 then
    perform set_config(''app.motivo'', ''Estorno: '' || p_motivo, true);
    delete from fin_parciais where origem = p_origem and origem_id || ''#'' || seq = p_id;
    if not found then raise exception ''Não há baixa parcial a estornar.''; end if;
    perform set_config(''app.motivo'', '''', true);
    return;
  end if;
  perform set_config(''app.rpc'', ''1'', true);
  perform set_config(''app.motivo'', ''Estorno: '' || p_motivo, true);');

-- contabilidade: cada parcial é um pagamento (ou recebimento) na sua data
select pg_temp._troca('ctb_lancamentos(date, date, uuid)',
'from fin_estado e left join fin_contas fc on fc.id = e.conta_id where e.pago_em is not null)',
'from (select * from fin_estado
          union all
          select origem, origem_id, obra_id, null::date, conta_id, forma, data, valor, 0, 0, 0, por, em from fin_parciais) e
    left join fin_contas fc on fc.id = e.conta_id where e.pago_em is not null)');
