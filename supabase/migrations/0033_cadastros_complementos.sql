-- EAR · Cadastros que a especificação pede e ainda faltavam (seção 3) e ajustes de perfil (seção 2.2)

-- ---------------------------------------------------------------- empresa (3.1): uma linha só
create table empresa (
  id boolean primary key default true check (id),
  razao text not null default '',
  cnpj text,
  regime_padrao text,
  email_equipamentos text          -- responsável de equipamentos na sede: recebe o checklist de equipamento próprio
);
insert into empresa (razao) values ('');
alter table empresa enable row level security;
revoke all on empresa from anon;
grant select, update on empresa to authenticated;
create policy sel on empresa for select to authenticated using (not eh('pendente'));
create policy upd on empresa for update to authenticated using (eh('diretor','financeiro')) with check (eh('diretor','financeiro'));
create trigger trg_audit after update on empresa for each row execute function fn_audit();

-- ---------------------------------------------------------------- obra, contrato, insumo, fornecedor
alter table obras add column engenheiro_id uuid references perfis(user_id), add column processo text;
alter table contrato_itens add column dt_licitada numeric, add column taxa_licitada numeric;   -- distância de transporte e taxa de aplicação licitadas
alter table insumos add column grupo_reajuste text;
alter table fornecedores
  add column cubagem_m3 numeric check (cubagem_m3 > 0),
  add column preco_km numeric check (preco_km >= 0),
  add column preco_km_unidade text check (preco_km_unidade in ('t·km','m³·km'));

-- histórico de preços praticados por obra, tirado das compras aprovadas (nada é digitado)
create view v_insumo_precos with (security_invoker = true) as
  select c.obra_id, i.insumo_id, c.data_emissao data, i.valor_unit, i.quantidade, i.unidade, f.razao fornecedor, c.tipo_doc || ' ' || c.numero documento
  from compra_itens i join compras c on c.id = i.compra_id join fornecedores f on f.id = c.fornecedor_id
  where i.insumo_id is not null and c.status in ('aprovada','programada','paga');
grant select on v_insumo_precos to authenticated;

-- ---------------------------------------------------------------- equipamento (3.6)
alter table equipamentos
  add column modelo text,
  add column operador_id uuid references colaboradores(id),
  add column locador_id uuid references fornecedores(id),
  add column locacao_ini date, add column locacao_fim date,
  add constraint equipamentos_locacao_check check (locacao_fim is null or locacao_ini is null or locacao_fim >= locacao_ini);

-- histórico de obra e serviço do equipamento, mantido pelo banco
create table equip_alocacoes (
  id uuid primary key default gen_random_uuid(),
  equipamento_id uuid not null references equipamentos(id) on delete cascade,
  obra_id uuid references obras(id),
  servico text references servicos(codigo),
  de date not null default current_date,
  ate date,
  por text default meu_nome()
);
create index on equip_alocacoes (equipamento_id, de);
insert into equip_alocacoes (equipamento_id, obra_id, servico, por) select id, obra_id, servico, 'carga inicial' from equipamentos where obra_id is not null;
create function fn_equip_alocacao() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' or new.obra_id is distinct from old.obra_id or new.servico is distinct from old.servico then
    update equip_alocacoes set ate = current_date where equipamento_id = new.id and ate is null;
    if new.obra_id is not null then insert into equip_alocacoes (equipamento_id, obra_id, servico) values (new.id, new.obra_id, new.servico); end if;
  end if;
  return new;
end $$;
create trigger trg_alocacao after insert or update of obra_id, servico on equipamentos for each row execute function fn_equip_alocacao();
alter table equip_alocacoes enable row level security;
revoke all on equip_alocacoes from anon;
grant select on equip_alocacoes to authenticated;
create policy sel on equip_alocacoes for select to authenticated using (eh('diretor','engenheiro','controller','adm_equip'));
revoke execute on function fn_equip_alocacao() from public, anon;

-- ---------------------------------------------------------------- frente de serviço (3.1): a equipe ganha o serviço principal
alter table equipes add column servico text references servicos(codigo);
create policy sel_campo on equipes for select to authenticated using (eh('controller','adm_equip') and acesso_obra(obra_id));   -- para escolher a frente na produção

-- ---------------------------------------------------------------- perfis (2.2)
-- ADM lança o caixa da obra
create policy ins_adm_caixa on lancamentos_custo for insert to authenticated with check (eh('adm') and acesso_obra(obra_id) and origem = 'caixa');
create policy upd_adm_caixa on lancamentos_custo for update to authenticated
  using (eh('adm') and acesso_obra(obra_id) and origem = 'caixa') with check (eh('adm') and acesso_obra(obra_id) and origem = 'caixa');
-- ADM de equipamentos lança compra de peças
-- (só enxerga e altera as compras que ele mesmo lançou)
create policy sel_adm_equip on compras for select to authenticated using (eh('adm_equip') and acesso_obra(obra_id) and created_by = auth.uid());
create policy ins_adm_equip on compras for insert to authenticated with check (eh('adm_equip') and acesso_obra(obra_id));
create policy upd_adm_equip on compras for update to authenticated using (eh('adm_equip') and acesso_obra(obra_id) and created_by = auth.uid()) with check (eh('adm_equip') and acesso_obra(obra_id));
create policy esc_adm_equip on compra_itens for all to authenticated
  using (eh('adm_equip') and exists (select 1 from compras c where c.id = compra_id)) with check (eh('adm_equip') and exists (select 1 from compras c where c.id = compra_id));
create policy esc_adm_equip on compra_parcelas for all to authenticated
  using (eh('adm_equip') and exists (select 1 from compras c where c.id = compra_id)) with check (eh('adm_equip') and exists (select 1 from compras c where c.id = compra_id));
do $$ declare d text := pg_get_functiondef('compra_transicao(uuid, text, text)'::regprocedure);
begin
  if position('''controller'',''adm'',''engenheiro'',''diretor''' in d) = 0 then raise exception 'Trecho não encontrado em compra_transicao.'; end if;
  execute replace(d, '''controller'',''adm'',''engenheiro'',''diretor''', '''controller'',''adm'',''adm_equip'',''engenheiro'',''diretor''');
end $$;
-- controller consulta a projeção da sua obra
create policy sel_controller on projecoes for select to authenticated using (eh('controller') and acesso_obra(obra_id));
