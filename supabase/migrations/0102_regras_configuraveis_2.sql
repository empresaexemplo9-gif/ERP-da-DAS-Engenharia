-- Regras configuráveis, segunda parte: impostos (alíquota própria da obra, ISS fixo ou pela média de 3 meses), nota depois do
-- fechamento, banco de horas por dia da semana, adicional noturno por equipe, "projetado" pelo plano ou pela projeção,
-- simulação de reequilíbrio, mais de um CNPJ, negociações de preço, cronograma do plano e pessoal visível ao controller.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- 1. impostos: alíquota total própria da obra (por tipo de cliente, por exemplo) e ISS pelo município (padrão), fixo ou pela média de 3 meses
create or replace function imposto_pct(p_obra uuid, p_data date) returns numeric language sql stable security definer set search_path = public as $$
  select case
    when jsonb_typeof(regra('imposto_pct_obra', p_obra)) = 'number' then (regra('imposto_pct_obra', p_obra) #>> '{}')::numeric
    when exists (select 1 from imp_municipios where obra_id = p_obra and vigencia_ini <= p_data) then
      case regra_t('iss_modo', 'municipio', p_obra)
        when 'fixo' then coalesce((regra('iss_pct_fixo', p_obra) #>> '{}')::numeric, 4)
        when 'media3' then coalesce((select round(sum(n.iss_ret) / nullif(sum(f.valor), 0) * 100, 4) from medicoes m join medicao_nf n on n.medicao_id = m.id join v_faturamento f on f.medicao_id = m.id
                                      where m.obra_id = p_obra and m.status = 'aprovada' and m.competencia >= (date_trunc('month', p_data) - interval '3 months')::date and m.competencia < date_trunc('month', p_data)::date),
                                    (regra('iss_pct_fixo', p_obra) #>> '{}')::numeric, 4)
        else coalesce((select sum(participacao_pct / 100 * iss_aliquota * (1 - deducao_materiais_pct / 100)) from imp_municipios
                        where obra_id = p_obra and vigencia_ini <= p_data and (vigencia_fim is null or vigencia_fim >= p_data)), 0) end
      + coalesce((select sum(f.aliquota) from imp_federais f join obras o on o.tipo = f.tipo_obra and (f.regime = o.regime or (f.regime is null and not exists (select 1 from imp_federais f2 where f2.tipo_obra = o.tipo and f2.regime = o.regime)))
                  where o.id = p_obra and f.vigencia_ini <= p_data and (f.vigencia_fim is null or f.vigencia_fim >= p_data)), 0)
    else coalesce((select imposto_pct from planejamentos where obra_id = p_obra and ano = extract(year from p_data) and status = 'aprovado'), 0) end
$$;

-- 2. nota que chega com o mês fechado: entra no mês aberto (padrão) ou só segue depois de o diretor reabrir o mês
create function fn_compra_pos_fechamento() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.status in ('aguardando_engenheiro','aguardando_diretor') and old.status in ('rascunho','devolvida')
     and regra_t('nf_pos_fechamento', 'mes_aberto', new.obra_id) = 'reabrir' and mes_fechado(new.obra_id, date_trunc('month', new.data_emissao)::date) then
    raise exception 'A nota é de %, mês já fechado. Pela regra da empresa, o diretor precisa reabrir o mês antes de a compra seguir.', to_char(new.data_emissao, 'MM/YYYY'); end if;
  return new;
end $$;
create trigger trg_pos_fechamento before update of status on compras for each row execute function fn_compra_pos_fechamento();

-- 3. banco de horas por dia da semana: as primeiras horas extras do dia vão para o banco em vez de serem pagas (em branco = não usa)
alter table ponto_config add column banco_dias numeric[] check (banco_dias is null or array_length(banco_dias, 1) = 7);
select pg_temp._troca('fn_ponto_calc()'::regprocedure, '    if not tem_he then he := 0; end if;', '    if not tem_he then he := 0; end if;
    if new.tipo = ''T'' and not folga and he > 0 and coalesce(cfg.banco_dias[dow + 1], 0) > 0 then   -- crédito no banco de horas pela regra do dia da semana
      new.banco_h := least(he, cfg.banco_dias[dow + 1]); he := he - new.banco_h;
    end if;');

-- 4. adicional noturno próprio por equipe (vigilância, por exemplo); em branco vale o percentual da obra
alter table equipes add column noturno_pct numeric check (noturno_pct >= 0);
select pg_temp._troca('folha_calcular(uuid, date)'::regprocedure, '* hora * k.noturno_pct / 100, 2) from ponto_cfg(',
  '* hora * coalesce((select e.noturno_pct from colaboradores cx join equipes e on e.id = cx.equipe_id where cx.id = r.id), k.noturno_pct) / 100, 2) from ponto_cfg(');

-- 5. RD do mês: "projetado" pelo planejamento aprovado (padrão) ou pela última projeção salva do ano
select pg_temp._troca('rd_mes(uuid, date)'::regprocedure, '    from v_plan_recursos r join sv on sv.id = r.plan_servico_id group by 1, 2',
  '    from v_plan_recursos r join sv on sv.id = r.plan_servico_id
    where not (regra_t(''rd_projetado'', ''plano'', p_obra) = ''projecao'' and exists (select 1 from projecoes pj, c where pj.obra_id = p_obra and pj.ano = extract(year from c.comp) and pj.status = ''salva'')) group by 1, 2
    union all
    select x.servico, x.cc, 0, sum(x.custo), sum(x.custo)
    from c, lateral projecao_custo_cc((select pj.id from projecoes pj where pj.obra_id = p_obra and pj.ano = extract(year from c.comp) and pj.status = ''salva'' order by pj.numero desc limit 1)) x
    where regra_t(''rd_projetado'', ''plano'', p_obra) = ''projecao'' and x.mes = extract(month from c.comp) group by 1, 2');

-- 6. simulação de reequilíbrio: saldo a medir de cada item pelo fator de reajuste de uma data escolhida, contra o preço atual
create function reequilibrio_simular(p_obra uuid, p_data date) returns table (item_id uuid, codigo text, descricao text, unidade text, grupo text, saldo numeric, preco numeric, fator_atual numeric, fator_novo numeric, valor_atual numeric, valor_novo numeric, diferenca numeric)
language sql stable security definer set search_path = public as $$
  select i.item_id, i.codigo, i.descricao, i.unidade, ci.grupo_reajuste, i.saldo_a_medir, i.preco_unit, fa.f, fn.f,
         round(i.saldo_a_medir * round(i.preco_unit * fa.f, 2), 2), round(i.saldo_a_medir * round(i.preco_unit * fn.f, 2), 2),
         round(i.saldo_a_medir * round(i.preco_unit * fn.f, 2), 2) - round(i.saldo_a_medir * round(i.preco_unit * fa.f, 2), 2)
  from v_saldo_itens i join contrato_itens ci on ci.id = i.item_id
  cross join lateral (select coalesce(reajuste_fator(p_obra, ci.grupo_reajuste, current_date), 1) f) fa
  cross join lateral (select coalesce(reajuste_fator(p_obra, ci.grupo_reajuste, p_data), 1) f) fn
  where i.obra_id = p_obra and i.saldo_a_medir > 0 and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  order by i.codigo
$$;

-- 7. mais de um CNPJ: empresas do grupo (filial, consórcio, SPE) e a empresa que fatura cada obra
create table empresas_cnpj (
  id uuid primary key default gen_random_uuid(),
  razao text not null, cnpj text not null unique, tipo text not null default 'filial' check (tipo in ('matriz','filial','consorcio','spe')),
  regime text, obs text, ativo boolean not null default true
);
alter table empresas_cnpj enable row level security;
revoke all on empresas_cnpj from anon, public; grant select, insert, update, delete on empresas_cnpj to authenticated;
create policy sel on empresas_cnpj for select to authenticated using (not eh('pendente'));
create policy esc on empresas_cnpj for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create trigger trg_audit after insert or update or delete on empresas_cnpj for each row execute function fn_audit();
alter table obras add column empresa_cnpj_id uuid references empresas_cnpj(id);

-- 8. negociações de preço com fornecedor ou subempreiteiro: histórico do antes e depois, com validade e onde se aplica
create table negociacoes_preco (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid references fornecedores(id),
  insumo_id uuid references insumos(id),
  descricao text not null check (length(trim(descricao)) > 0),
  unidade text, preco_anterior numeric check (preco_anterior >= 0), preco_negociado numeric not null check (preco_negociado >= 0),
  data date not null default current_date, validade date,
  aplica text not null default 'historico' check (aplica in ('historico','planejamento','projecao')),
  obs text, por text default meu_nome(), em timestamptz not null default now()
);
alter table negociacoes_preco enable row level security;
revoke all on negociacoes_preco from anon, public; grant select, insert, update, delete on negociacoes_preco to authenticated;
create policy sel on negociacoes_preco for select to authenticated using (eh('diretor','engenheiro','controller','adm') and acesso_obra(obra_id));
create policy esc on negociacoes_preco for all to authenticated using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create trigger trg_audit after insert or update or delete on negociacoes_preco for each row execute function fn_audit();
create trigger trg_excl_motivo before delete on negociacoes_preco for each row execute function fn_exclusao_motivo();

-- 9. cronograma do plano: data de início de cada serviço (o fim sai da quantidade ÷ produção por dia)
alter table plan_servicos add column inicio date;

-- 10. pessoal visível ao controller (sem salário), quando a empresa liberar
create policy sel_controller on colaboradores for select to authenticated using (eh('controller') and acesso_obra(obra_id) and regra_b('controller_ve_pessoal', false, obra_id));
create policy sel_controller on ponto_dias for select to authenticated using (eh('controller') and acesso_obra(obra_id) and regra_b('controller_ve_pessoal', false, obra_id));

revoke execute on function fn_compra_pos_fechamento(), reequilibrio_simular(uuid, date) from public, anon;
grant execute on function reequilibrio_simular(uuid, date) to authenticated;
