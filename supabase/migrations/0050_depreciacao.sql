-- EAR · Depreciação de equipamento próprio na contabilidade: quota mensal linear a partir da aquisição, pela vida útil cadastrada
-- (o gerencial continua usando o aluguel interno; a depreciação é só contábil)

alter table equipamentos add column valor_aquisicao numeric check (valor_aquisicao >= 0), add column data_aquisicao date,
  add column vida_util_meses int check (vida_util_meses > 0), add column valor_residual numeric not null default 0 check (valor_residual >= 0);
insert into ctb_contas (codigo, nome, tipo) values ('1.2.01', 'Máquinas e equipamentos', 'ativo'), ('1.2.09', '(-) Depreciação acumulada', 'ativo'), ('4.1.07', 'Depreciação de equipamentos', 'custo') on conflict do nothing;
insert into ctb_param (chave, descricao, conta) values ('depreciacao_custo', 'Depreciação de equipamento próprio (custo do mês)', '4.1.07'),
  ('depreciacao_acumulada', 'Depreciação acumulada (redutora do imobilizado)', '1.2.09') on conflict do nothing;

-- quota de cada mês por equipamento próprio, com a obra em que ele estava no fim do mês
create function equip_depreciacao(p_ini date, p_fim date) returns table (equipamento_id uuid, codigo text, descricao text, data date, obra_id uuid, quota numeric, acumulada numeric, saldo numeric)
language sql stable security definer set search_path = public as $$
  select e.id, e.codigo, e.descricao, x.fim, (select a.obra_id from equip_alocacoes a where a.equipamento_id = e.id and a.de <= x.fim and (a.ate is null or a.ate >= x.fim) order by a.de desc limit 1),
         x.quota, x.acum, e.valor_aquisicao - x.acum
  from equipamentos e
  cross join lateral (
    select (date_trunc('month', e.data_aquisicao) + make_interval(months => k) - interval '1 day')::date fim,
           case when k = e.vida_util_meses then (e.valor_aquisicao - e.valor_residual) - round((e.valor_aquisicao - e.valor_residual) / e.vida_util_meses, 2) * (k - 1)
                else round((e.valor_aquisicao - e.valor_residual) / e.vida_util_meses, 2) end quota,
           case when k = e.vida_util_meses then e.valor_aquisicao - e.valor_residual else round((e.valor_aquisicao - e.valor_residual) / e.vida_util_meses, 2) * k end acum
    from generate_series(1, e.vida_util_meses) k) x
  where e.propriedade = 'proprio' and e.valor_aquisicao > e.valor_residual and e.data_aquisicao is not null and e.vida_util_meses is not null
    and x.fim between p_ini and p_fim and x.fim <= (date_trunc('month', current_date) + interval '1 month - 1 day')::date
    and meu_perfil() in ('financeiro','diretor','controller')
$$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('ctb_lancamentos(date, date, uuid)', '    from fin_movimentos mv join fin_contas fc on fc.id = mv.conta_id
  )',
$t$    from fin_movimentos mv join fin_contas fc on fc.id = mv.conta_id
    union all
    -- 7. depreciação mensal de equipamento próprio
    select d.data, d.obra_id, 'Depreciação', d.codigo || ' · ' || d.descricao || ' · quota de ' || to_char(d.data, 'MM/YYYY'), ctb_p('depreciacao_custo'), ctb_p('depreciacao_acumulada'), d.quota, 'depreciacao', d.equipamento_id::text
    from equip_depreciacao(p_ini, p_fim) d
  )$t$);
revoke execute on function equip_depreciacao(date, date) from public, anon;
grant execute on function equip_depreciacao(date, date) to authenticated;
