-- Revisão contra a especificação, seção 4 (planejamento).
-- Passo 3 e regra 4.2: o engenheiro informa o equipamento (quantidade, horas por dia, consumo em L/h) e o sistema calcula
-- os litros de diesel e o lubrificante. As linhas de diesel e lubrificante passam a ser filhas da linha do equipamento:
-- nascem, mudam e somem com ela, pelo preço do diesel e pelo % de lubrificante do plano.

alter table plan_recursos add column origem_id uuid references plan_recursos(id) on delete cascade;
alter table plan_recursos add column auto text check (auto in ('diesel', 'lubrificante'));
create index ix_plan_recursos_origem_id_fkey on plan_recursos (origem_id) where origem_id is not null;

create or replace function plan_diesel_sincronizar(p_plan uuid) returns integer
language plpgsql set search_path = public as $$
declare pl planejamentos; r record; v_preco numeric; v_lub numeric; n int := 0; k int; ind boolean; cc_d text; cc_l text; did uuid; lid uuid; d_d text; d_l text;
begin
  select * into pl from planejamentos where id = p_plan;
  if not found then raise exception 'Planejamento não encontrado.'; end if;
  if not acesso_obra(pl.obra_id) or meu_perfil() not in ('engenheiro', 'diretor') then raise exception 'Só o engenheiro ou o diretor calculam o planejamento.'; end if;
  if pl.status <> 'rascunho' then return 0; end if;
  v_preco := nullif(pl.parametros->>'preco_diesel', '')::numeric;
  v_lub := round(coalesce(v_preco, 0) * pl.lubrificante_pct / 100, 4);
  for r in select pr.*, s.servico from plan_recursos pr join plan_servicos s on s.id = pr.plan_servico_id
            where s.plan_id = p_plan and pr.tipo = 'equipamento' and pr.origem_id is null order by pr.id loop
    if r.base <> 'dia' or coalesce(r.consumo_lh, 0) <= 0 then
      -- equipamento sem consumo informado: as linhas calculadas dele deixam de existir
      delete from plan_recursos where origem_id = r.id; get diagnostics k = row_count; n := n + k;
      continue;
    end if;
    if coalesce(v_preco, 0) <= 0 then continue; end if;   -- sem preço do diesel no plano, nada é calculado
    ind := r.servico = 'C.INDIRETO';
    cc_d := case when ind then 'CC0005' else 'CC0035' end; cc_l := case when ind then 'CC0005' else 'CC0037' end;
    if not exists (select 1 from centros_custo where codigo = cc_d) then cc_d := r.cc; end if;
    if not exists (select 1 from centros_custo where codigo = cc_l) then cc_l := r.cc; end if;
    d_d := 'Diesel · ' || r.descricao;
    d_l := 'Lubrificante (' || rtrim(rtrim(to_char(pl.lubrificante_pct, 'FM999990.00'), '0'), '.') || '% do diesel) · ' || r.descricao;
    -- diesel: a linha já ligada; senão, a linha solta de mesmo nome (plano duplicado ou gerada antes); senão, nova
    select id into did from plan_recursos where origem_id = r.id and auto = 'diesel' limit 1;
    if did is null then
      select id into did from plan_recursos where plan_servico_id = r.plan_servico_id and origem_id is null and tipo = 'material' and descricao = d_d order by id limit 1;
    end if;
    if did is null then
      insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, origem_id, auto)
      values (r.plan_servico_id, cc_d, 'material', d_d, 'dia', r.quantidade, r.consumo_lh * r.coef, v_preco, 1, r.id, 'diesel');
      n := n + 1;
    else
      update plan_recursos set origem_id = r.id, auto = 'diesel', descricao = d_d, base = 'dia', quantidade = r.quantidade, coef = r.consumo_lh * r.coef, preco = v_preco
       where id = did and (origem_id is distinct from r.id or auto is distinct from 'diesel' or descricao <> d_d or base <> 'dia' or quantidade <> r.quantidade or coef <> r.consumo_lh * r.coef or preco <> v_preco);
      get diagnostics k = row_count; n := n + k;
    end if;
    select id into lid from plan_recursos where origem_id = r.id and auto = 'lubrificante' limit 1;
    if lid is null then
      select id into lid from plan_recursos where plan_servico_id = r.plan_servico_id and origem_id is null and tipo = 'material'
         and left(descricao, 12) = 'Lubrificante' and right(descricao, length(' · ' || r.descricao)) = ' · ' || r.descricao order by id limit 1;
    end if;
    if lid is null then
      insert into plan_recursos (plan_servico_id, cc, tipo, descricao, base, quantidade, coef, preco, meses, origem_id, auto)
      values (r.plan_servico_id, cc_l, 'material', d_l, 'dia', r.quantidade, r.consumo_lh * r.coef, v_lub, 1, r.id, 'lubrificante');
      n := n + 1;
    else
      update plan_recursos set origem_id = r.id, auto = 'lubrificante', descricao = d_l, base = 'dia', quantidade = r.quantidade, coef = r.consumo_lh * r.coef, preco = v_lub
       where id = lid and (origem_id is distinct from r.id or auto is distinct from 'lubrificante' or descricao <> d_l or base <> 'dia' or quantidade <> r.quantidade or coef <> r.consumo_lh * r.coef or preco <> v_lub);
      get diagnostics k = row_count; n := n + k;
    end if;
  end loop;
  return n;
end $$;
revoke all on function plan_diesel_sincronizar(uuid) from public, anon;
grant execute on function plan_diesel_sincronizar(uuid) to authenticated;

-- Parâmetro técnico do passo 1: teor de CAP por faixa de CBUQ (B e C), também entregue à ficha do apontador
CREATE OR REPLACE FUNCTION public.campo_parametros(p_obra uuid, p_data date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case when sou_apontador() and acesso_obra(p_obra) then
    coalesce((select jsonb_object_agg(k.key, k.value) from planejamentos p, jsonb_each(coalesce(p.parametros, '{}'::jsonb)) k
              where p.id = (select pp.id from planejamentos pp where pp.obra_id = p_obra and pp.ano = extract(year from p_data)::int and pp.status = 'aprovado' order by pp.versao desc limit 1)
                and k.key in ('densidade_cbuq', 'esp_cbuq_cm', 'tol_esp_cm', 'teor_cap_pct', 'teor_cap_b_pct', 'teor_cap_c_pct', 'taxa_imprimacao', 'taxa_brita_tsd', 'taxa_emulsao_tsd', 'densidade_micro', 'esp_micro_mm')), '{}'::jsonb)
    || coalesce((select jsonb_build_object('densidade_cbuq', v) from (select parametro_vigente(p_obra, 'densidade_cbuq', p_data) v) x where v is not null), '{}'::jsonb) end $function$;

notify pgrst, 'reload schema';
