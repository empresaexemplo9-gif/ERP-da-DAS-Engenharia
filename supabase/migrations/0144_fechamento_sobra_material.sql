-- Especificação (fechamento do mês): a sobra de material (comprado diferente do aplicado) precisa estar justificada antes de fechar.
-- A justificativa já existia em Materiais e estoque → Comprado × aplicado; agora o fechamento do mês cobra a que estiver faltando.
-- Regra configurável "fechar_cobra_sobra_material" (padrão ligada): desligada, o fechamento não olha o estoque.
create function est_sem_justificativa(p_obra uuid, p_comp date) returns table (insumo_id uuid, codigo text, descricao text, comprado numeric, aplicado numeric)
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date d),
  m as (select v.insumo_id, coalesce(sum(v.quantidade) filter (where v.origem in ('compra', 'ticket')), 0) comp, coalesce(-sum(v.quantidade) filter (where v.origem = 'producao'), 0) apl
        from v_estoque_mov v, c where v.obra_id = p_obra and v.data >= c.d and v.data < c.d + interval '1 month' group by v.insumo_id)
  select m.insumo_id, i.codigo, i.descricao, m.comp, m.apl
  from m join insumos i on i.id = m.insumo_id, c
  where abs(m.comp - m.apl) > 0.00005
    and not exists (select 1 from est_justificativas j where j.obra_id = p_obra and j.competencia = c.d and j.insumo_id = m.insumo_id)
    and acesso_obra(p_obra) and meu_perfil() in ('engenheiro','diretor','controller')
  order by i.codigo
$$;
revoke execute on function est_sem_justificativa(uuid, date) from public, anon;
grant execute on function est_sem_justificativa(uuid, date) to authenticated;

create or replace function fechar_pendencias(p_obra uuid, p_comp date) returns text[]
language sql stable security definer set search_path = public as $$
  with c as (select date_trunc('month', p_comp)::date d)
  select array_remove(array[
    case when exists (select 1 from ponto_periodo(p_obra, c.d) pp join ponto_dias pd on pd.obra_id = p_obra and pd.data between pp.ini and pp.fim)
              and not exists (select 1 from ponto_periodos x where x.obra_id = p_obra and x.competencia = c.d and x.status = 'folha_fechada')
         then 'A folha de ' || to_char(c.d, 'MM/YYYY') || ' ainda não foi fechada: o custo de pessoal do mês pode estar incompleto.' end,
    case when exists (select 1 from producao p where p.obra_id = p_obra and p.data >= c.d and p.data < c.d + interval '1 month')
              and not exists (select 1 from medicoes m where m.obra_id = p_obra and m.competencia = c.d and m.status = 'aprovada')
         then 'Não há medição do cliente aprovada em ' || to_char(c.d, 'MM/YYYY') || ': o faturamento do mês fica zerado.' end,
    case when regra_b('fechar_cobra_sobra_material', true, p_obra) and exists (select 1 from est_sem_justificativa(p_obra, c.d))
         then (select 'Material comprado diferente do aplicado em ' || to_char(c.d, 'MM/YYYY') || ' sem justificativa (Materiais e estoque → Comprado × aplicado): '
                      || string_agg(s.codigo, ', ') || '.' from est_sem_justificativa(p_obra, c.d) s) end], null)
  from c where acesso_obra(p_obra) and meu_perfil() in ('engenheiro','diretor','controller')
$$;

-- a mensagem do fechamento passa a valer para qualquer pendência (antes só citava a folha e a medição)
do $m$
declare d text; a text;
begin
  d := pg_get_functiondef('fechar_mes'::regproc);
  a := 'Feche a folha e aprove a medição, ou feche com ressalva justificada.';
  if position(a in d) = 0 then raise exception 'fechar_mes: mensagem das pendências não encontrada'; end if;
  execute replace(d, a, 'Resolva o que falta ou feche com ressalva justificada.');
end $m$;
