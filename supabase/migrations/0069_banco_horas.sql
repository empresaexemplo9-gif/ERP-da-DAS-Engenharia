-- EAR · Saldo do banco de horas por colaborador: crédito = horas acima do limite dos períodos tratados como banco de horas;
-- débito = folgas compensadas lançadas no ponto (tipo B, pela carga do dia)

create function banco_horas(p_obra uuid) returns table (colaborador_id uuid, chapa text, nome text, equipe text, credito numeric, debito numeric, saldo numeric, ultimo_credito date, ultima_folga date)
language sql stable security definer set search_path = public as $$
  with d as (
    select pd.colaborador_id, pd.data, pd.he50_acima + pd.he100_acima acima, pd.banco_h,
           exists (select 1 from ponto_acima pa where pa.obra_id = pd.obra_id and pa.competencia = ponto_competencia(pd.obra_id, pd.data) and pa.tratamento = 'banco') banco
    from ponto_dias pd where pd.obra_id = p_obra and (pd.he50_acima + pd.he100_acima > 0 or pd.banco_h <> 0))
  select c.id, c.chapa, c.nome, e.nome, coalesce(sum(d.acima) filter (where d.banco), 0), coalesce(-sum(d.banco_h) filter (where d.banco_h < 0), 0),
         coalesce(sum(d.acima) filter (where d.banco), 0) + coalesce(sum(d.banco_h), 0), max(d.data) filter (where d.banco and d.acima > 0), max(d.data) filter (where d.banco_h < 0)
  from d join colaboradores c on c.id = d.colaborador_id left join equipes e on e.id = c.equipe_id
  where acesso_pessoal(p_obra) or (meu_perfil() in ('engenheiro','controller') and acesso_obra(p_obra))
  group by c.id, e.nome having coalesce(sum(d.acima) filter (where d.banco), 0) <> 0 or coalesce(sum(d.banco_h), 0) <> 0
  order by 7 desc
$$;
revoke execute on function banco_horas(uuid) from public, anon;
grant execute on function banco_horas(uuid) to authenticated;
