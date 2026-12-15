-- EAR · Equipamentos (seção 6): apontamento com frente, operador, horas à disposição e lubrificante; conferência da
-- leitura do medidor; peça ou serviço comprado ligado ao equipamento; custo de diesel e de manutenção por equipamento

alter table equip_apontamentos
  add column frente text,
  add column operador_id uuid references colaboradores(id),
  add column horas_disposicao numeric not null default 0 check (horas_disposicao >= 0),
  add column lubrificante_l numeric not null default 0 check (lubrificante_l >= 0),
  add column medidor_obs text;                                   -- justificativa quando a leitura foge do normal
alter table obras
  add column consumo_desvio_pct numeric not null default 10 check (consumo_desvio_pct >= 0),   -- desvio de consumo que acende o alerta
  add column medidor_salto_h numeric not null default 24 check (medidor_salto_h > 0);        -- salto máximo do horímetro num dia
alter table insumos add column combustivel boolean not null default false;                   -- diesel e afins: dão o preço médio do litro
alter table ocorrencias add column mecanico_tipo text check (mecanico_tipo in ('proprio','terceiro'));
alter table compra_itens add column equipamento_id uuid references equipamentos(id), add column ocorrencia_id uuid references ocorrencias(id);

-- leitura menor que a anterior ou salto fora do normal só passam com justificativa
create function fn_apont_medidor() returns trigger language plpgsql security definer set search_path = public as $$
declare ant numeric; lim numeric; med text;
begin
  if new.medidor_ini is null or coalesce(trim(new.medidor_obs), '') <> '' then return new; end if;
  select a.medidor_fim into ant from equip_apontamentos a
  where a.equipamento_id = new.equipamento_id and a.medidor_fim is not null and a.data < new.data and a.id is distinct from new.id order by a.data desc limit 1;
  if ant is not null and new.medidor_ini < ant then
    raise exception 'Leitura inicial (%) menor que a última leitura do equipamento (%). Confira o medidor ou informe a justificativa na observação da leitura.', new.medidor_ini, ant; end if;
  select e.medidor into med from equipamentos e where e.id = new.equipamento_id;
  select o.medidor_salto_h into lim from obras o where o.id = new.obra_id;
  if med = 'horimetro' and new.medidor_fim is not null and new.medidor_fim - new.medidor_ini > lim then
    raise exception 'O horímetro avançou % h num só dia (o limite da obra é % h). Confira a leitura ou informe a justificativa na observação da leitura.', new.medidor_fim - new.medidor_ini, lim; end if;
  return new;
end $$;
create trigger trg_medidor before insert or update on equip_apontamentos for each row execute function fn_apont_medidor();
revoke execute on function fn_apont_medidor() from public, anon;

-- a compra grava o equipamento (e a ocorrência) a que o item se destina
do $$ declare d text := pg_get_functiondef('compra_gravar(uuid, uuid, jsonb, jsonb, jsonb)'::regprocedure);
begin
  if position('valor_unit, servico, cc, deposito_id)' in d) = 0 or position('nullif(x->>''deposito_id'', '''')::uuid from' in d) = 0 then raise exception 'Trecho não encontrado em compra_gravar.'; end if;
  execute replace(replace(d, 'valor_unit, servico, cc, deposito_id)', 'valor_unit, servico, cc, deposito_id, equipamento_id, ocorrencia_id)'),
    'nullif(x->>''deposito_id'', '''')::uuid from', 'nullif(x->>''deposito_id'', '''')::uuid, nullif(x->>''equipamento_id'', '''')::uuid, nullif(x->>''ocorrencia_id'', '''')::uuid from');
end $$;

-- horas, disponibilidade, diesel e manutenção por equipamento no período (gerencial: nada é lançado em dobro no custo)
create function equip_custos(p_obra uuid, p_ini date, p_fim date) returns table (
  equipamento_id uuid, horas numeric, paradas numeric, disposicao numeric, disponibilidade numeric, litros numeric, lubrificante numeric,
  preco_litro numeric, custo_diesel numeric, custo_manutencao numeric)
language sql stable security definer set search_path = public as $$
  with a as (select equipamento_id, sum(horas_trab) h, sum(horas_paradas) p, sum(horas_disposicao) d, sum(litros) l, sum(lubrificante_l) lub
             from equip_apontamentos where obra_id = p_obra and data between p_ini and p_fim group by 1),
       pr as (select sum(i.quantidade * i.valor_unit) / nullif(sum(i.quantidade), 0) v
              from compra_itens i join compras c on c.id = i.compra_id join insumos s on s.id = i.insumo_id
              where s.combustivel and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_fim - 90 and p_fim),
       m as (select i.equipamento_id, sum(i.valor_total) v from compra_itens i join compras c on c.id = i.compra_id
             where i.equipamento_id is not null and c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim group by 1)
  select coalesce(a.equipamento_id, m.equipamento_id), coalesce(a.h, 0), coalesce(a.p, 0), coalesce(a.d, 0),
         case when coalesce(a.h, 0) + coalesce(a.d, 0) + coalesce(a.p, 0) > 0 then round((a.h + a.d) / (a.h + a.d + a.p) * 100, 1) end,
         coalesce(a.l, 0), coalesce(a.lub, 0), round(pr.v, 4), round(coalesce(a.l, 0) * pr.v, 2), coalesce(m.v, 0)
  from a full join m on m.equipamento_id = a.equipamento_id cross join pr
  where meu_perfil() in ('diretor','engenheiro','controller','adm_equip') and acesso_obra(p_obra)
$$;
revoke execute on function equip_custos(uuid, date, date) from public, anon;
grant execute on function equip_custos(uuid, date, date) to authenticated;
