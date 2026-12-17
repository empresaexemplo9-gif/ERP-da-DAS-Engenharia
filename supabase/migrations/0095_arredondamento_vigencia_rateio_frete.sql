-- Arredondamento padronizado na gravação, parâmetros com vigência, rateio da nota de alimentação pelos serviços
-- e frete esperado pela distância entre fornecedor e depósito.

-- 1. arredondamento: moeda com 2 casas, quantidades e preços unitários com até 4 (vale para o que for gravado daqui em diante)
create function fn_arredonda() returns trigger language plpgsql as $$
declare j jsonb := to_jsonb(new); k text; a jsonb := '{}';
begin
  foreach k in array string_to_array(tg_argv[0], ',') loop if j->>k is not null then a := a || jsonb_build_object(k, trim_scale(round((j->>k)::numeric, 2))); end if; end loop;
  foreach k in array string_to_array(coalesce(tg_argv[1], ''), ',') loop if k <> '' and j->>k is not null then a := a || jsonb_build_object(k, trim_scale(round((j->>k)::numeric, 4))); end if; end loop;
  return jsonb_populate_record(new, a);
end $$;
create trigger trg_0arredonda before insert or update on lancamentos_custo for each row execute function fn_arredonda('valor', 'quantidade,valor_unit');
create trigger trg_0arredonda before insert or update on producao for each row execute function fn_arredonda('', 'quantidade,material_qtd');
create trigger trg_0arredonda before insert or update on compra_itens for each row execute function fn_arredonda('', 'quantidade,valor_unit');
create trigger trg_0arredonda before insert or update on compra_parcelas for each row execute function fn_arredonda('valor', '');
create trigger trg_0arredonda before insert or update on fin_avulsos for each row execute function fn_arredonda('valor', '');
create trigger trg_0arredonda before insert or update on medicao_itens for each row execute function fn_arredonda('', 'quantidade');
create trigger trg_0arredonda before insert or update on producao_materiais for each row execute function fn_arredonda('', 'quantidade');
revoke execute on function fn_arredonda() from public, anon, authenticated;

-- 2. parâmetros com vigência (leis sociais, lubrificante, densidade do CBUQ): valem por data; sem cadastro, segue o planejamento do ano
create table parametros_vigencia (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid references obras(id) on delete cascade,          -- vazio = todas as obras
  chave text not null check (chave in ('leis_sociais_pct','lubrificante_pct','densidade_cbuq')),
  valor numeric not null check (valor >= 0),
  vigencia_ini date not null, vigencia_fim date,
  por text default meu_nome(), em timestamptz default now(),
  check (vigencia_fim is null or vigencia_fim >= vigencia_ini)
);
grant select, insert, update, delete on parametros_vigencia to authenticated;
alter table parametros_vigencia enable row level security;
create policy sel on parametros_vigencia for select to authenticated using (not eh('pendente'));
create policy esc on parametros_vigencia for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create trigger trg_audit after insert or update or delete on parametros_vigencia for each row execute function fn_audit();
create trigger trg_vigencia before insert or update or delete on parametros_vigencia for each row execute function fn_imp_vigencia_guard();
create function parametro_vigente(p_obra uuid, p_chave text, p_data date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select v.valor from parametros_vigencia v where v.chave = p_chave and (v.obra_id = p_obra or v.obra_id is null) and v.vigencia_ini <= p_data and (v.vigencia_fim is null or v.vigencia_fim >= p_data)
      order by (v.obra_id is null), v.vigencia_ini desc limit 1),
    (select case p_chave when 'leis_sociais_pct' then p.leis_sociais_pct when 'lubrificante_pct' then p.lubrificante_pct else nullif(p.parametros->>'densidade_cbuq', '')::numeric end
       from planejamentos p where p.obra_id = p_obra and p.ano = extract(year from p_data) and p.status = 'aprovado' order by p.versao desc limit 1))
$$;
revoke execute on function parametro_vigente(uuid, text, date) from public, anon;
grant execute on function parametro_vigente(uuid, text, date) to authenticated;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- a estimativa da folha usa as leis sociais vigentes no mês
select pg_temp._troca('folha_estimativa(uuid, date)',
  'ls as (select coalesce((select p.leis_sociais_pct from planejamentos p, c where p.obra_id = p_obra and p.ano = extract(year from c.comp) and p.status = ''aprovado'' order by p.versao desc limit 1), 0) pct),',
  'ls as (select coalesce(parametro_vigente(p_obra, ''leis_sociais_pct'', (select comp from c)), 0) pct),');

-- 3. nota de alimentação dividida entre os serviços pelas refeições do período (antes de a compra seguir para aprovação)
create function alim_ratear_nota(p_compra uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare c compras; nf alim_nf; tot numeric; v_cc text; r record; n int := 0; acum numeric := 0; v numeric; nr int;
begin
  select * into c from compras where id = p_compra for update;
  if not found or not acesso_obra(c.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller','adm') then raise exception 'Compra não encontrada.'; end if;
  if c.status not in ('rascunho','devolvida') then raise exception 'A nota já seguiu para aprovação: o rateio é aplicado antes do envio (ou depois de devolvida).'; end if;
  select * into nf from alim_nf where compra_id = p_compra;
  if not found then raise exception 'Vincule a nota ao período de refeições antes de ratear.'; end if;
  select coalesce(sum(valor_total), 0), min(cc) into tot, v_cc from compra_itens where compra_id = p_compra;
  if tot <= 0 then raise exception 'A nota não tem itens.'; end if;
  select count(*) into nr from alim_rateio(c.obra_id, nf.ini, nf.fim, c.fornecedor_id) x where x.pct > 0;
  if nr = 0 then raise exception 'Não há refeições marcadas no ponto deste período para este fornecedor.'; end if;
  perform set_config('app.rpc', '1', true);
  delete from compra_itens where compra_id = p_compra;
  for r in select x.servico, x.pct from alim_rateio(c.obra_id, nf.ini, nf.fim, c.fornecedor_id) x where x.pct > 0 order by x.pct loop
    n := n + 1;
    v := case when n = nr then tot - acum else round(tot * r.pct / 100, 2) end;   -- a última linha fecha o total da nota
    acum := acum + v;
    insert into compra_itens (compra_id, descricao, quantidade, unidade, valor_unit, servico, cc)
    values (p_compra, 'Alimentação de ' || to_char(nf.ini, 'DD/MM') || ' a ' || to_char(nf.fim, 'DD/MM') || ' · ' || round(r.pct, 1) || '% das refeições', 1, 'vb', v, r.servico, v_cc);
  end loop;
  perform set_config('app.rpc', '', true);
  return n;
end $$;
revoke execute on function alim_ratear_nota(uuid) from public, anon;
grant execute on function alim_ratear_nota(uuid) to authenticated;

-- 4. frete esperado pela distância: fornecedor → depósito × preço por km, com distância mínima (DT fixa)
create table frete_rotas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  fornecedor_id uuid not null references fornecedores(id),
  deposito_id uuid not null references depositos(id),
  distancia_km numeric not null check (distancia_km >= 0),
  dt_fixa_km numeric not null default 0 check (dt_fixa_km >= 0),
  preco_km numeric not null check (preco_km >= 0),               -- R$ por unidade de consumo do insumo × km
  unique (fornecedor_id, deposito_id)
);
grant select, insert, update, delete on frete_rotas to authenticated;
alter table frete_rotas enable row level security;
create policy sel on frete_rotas for select to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller','adm'));
create policy esc on frete_rotas for all to authenticated using (acesso_obra(obra_id) and eh('diretor','engenheiro','controller')) with check (acesso_obra(obra_id) and eh('diretor','engenheiro','controller'));
create trigger trg_audit after insert or update or delete on frete_rotas for each row execute function fn_audit();
create function frete_esperado(p_obra uuid, p_ini date, p_fim date) returns table (insumo_id uuid, quantidade numeric, frete numeric)
language sql stable security definer set search_path = public as $$
  select ci.insumo_id, sum(ci.quantidade * coalesce(i.fator_conversao, 1)), round(sum(ci.quantidade * coalesce(i.fator_conversao, 1) * greatest(fr.distancia_km, fr.dt_fixa_km) * fr.preco_km), 2)
  from compra_itens ci join compras c on c.id = ci.compra_id join insumos i on i.id = ci.insumo_id join frete_rotas fr on fr.fornecedor_id = c.fornecedor_id and fr.deposito_id = ci.deposito_id
  where c.obra_id = p_obra and c.status not in ('rascunho','cancelada') and c.data_emissao between p_ini and p_fim and ci.frete_insumo_id is null
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller')
  group by 1
$$;
revoke execute on function frete_esperado(uuid, date, date) from public, anon;
grant execute on function frete_esperado(uuid, date, date) to authenticated;
