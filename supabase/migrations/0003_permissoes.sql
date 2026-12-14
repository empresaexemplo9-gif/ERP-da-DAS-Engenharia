-- ERP DAS Engenharia · permissões por perfil e por obra (RLS)
-- Regra geral: usuário pendente não vê nada; cada perfil só vê o que a sua função usa,
-- e só nas obras a que tem acesso (diretor e financeiro veem todas).

do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table %I enable row level security', t);
  end loop;
end $$;

revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage on all sequences in schema public to authenticated;

-- usuários
create policy sel on perfis for select to authenticated using (user_id = auth.uid() or eh('diretor'));
create policy sel on usuario_obras for select to authenticated using (user_id = auth.uid() or eh('diretor'));
-- (alterações em perfis/usuario_obras só pela RPC usuario_definir)

-- obras
create policy sel on obras for select to authenticated using (not eh('pendente') and (acesso_obra(id) or eh('dp')));
create policy ins on obras for insert to authenticated with check (eh('diretor'));
create policy upd on obras for update to authenticated using (eh('diretor')) with check (eh('diretor'));

-- cadastros gerais: leitura para todos os perfis ativos
create policy sel on servicos for select to authenticated using (not eh('pendente'));
create policy sel on gcc for select to authenticated using (not eh('pendente'));
create policy sel on centros_custo for select to authenticated using (not eh('pendente'));
create policy sel on insumos for select to authenticated using (not eh('pendente'));
create policy sel on fornecedores for select to authenticated using (not eh('pendente'));
create policy esc on servicos for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create policy esc on gcc for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create policy esc on centros_custo for all to authenticated using (eh('diretor')) with check (eh('diretor'));
create policy esc on insumos for all to authenticated
  using (eh('diretor','engenheiro','controller','adm','adm_equip')) with check (eh('diretor','engenheiro','controller','adm','adm_equip'));
create policy esc on fornecedores for all to authenticated
  using (eh('diretor','engenheiro','controller','adm','adm_equip','financeiro')) with check (eh('diretor','engenheiro','controller','adm','adm_equip','financeiro'));

-- funções e salários de referência: dado pessoal/financeiro, só perfis autorizados
create policy sel on funcoes for select to authenticated using (eh('diretor','engenheiro','dp'));
create policy esc on funcoes for all to authenticated using (eh('diretor','dp')) with check (eh('diretor','dp'));

-- equipamentos
create policy sel on equipamentos for select to authenticated
  using (eh('diretor','engenheiro','controller','adm_equip') and (obra_id is null or acesso_obra(obra_id)));
create policy esc on equipamentos for all to authenticated
  using (eh('diretor','engenheiro','adm_equip') and (obra_id is null or acesso_obra(obra_id)))
  with check (eh('diretor','engenheiro','adm_equip') and (obra_id is null or acesso_obra(obra_id)));
create policy sel on equip_apontamentos for select to authenticated
  using (eh('diretor','engenheiro','controller','adm_equip') and acesso_obra(obra_id));
create policy esc on equip_apontamentos for all to authenticated
  using (eh('diretor','engenheiro','adm_equip') and acesso_obra(obra_id))
  with check (eh('diretor','engenheiro','adm_equip') and acesso_obra(obra_id));

-- contrato do cliente
create policy sel on contrato_itens for select to authenticated
  using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create policy esc on contrato_itens for all to authenticated
  using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create policy sel on contrato_revisoes for select to authenticated
  using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create policy esc on contrato_revisoes for all to authenticated
  using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create policy sel on contrato_qtd for select to authenticated
  using (exists (select 1 from contrato_revisoes r where r.id = revisao_id));
create policy esc on contrato_qtd for all to authenticated
  using (eh('diretor','engenheiro') and exists (select 1 from contrato_revisoes r where r.id = revisao_id))
  with check (eh('diretor','engenheiro') and exists (select 1 from contrato_revisoes r where r.id = revisao_id));

-- planejamento (engenheiro lança, diretor aprova; controller consulta)
create policy sel on planejamentos for select to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy esc on planejamentos for all to authenticated
  using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create policy sel on plan_servicos for select to authenticated
  using (exists (select 1 from planejamentos p where p.id = plan_id));
create policy esc on plan_servicos for all to authenticated
  using (eh('diretor','engenheiro') and exists (select 1 from planejamentos p where p.id = plan_id))
  with check (eh('diretor','engenheiro') and exists (select 1 from planejamentos p where p.id = plan_id));
create policy sel on plan_recursos for select to authenticated
  using (exists (select 1 from plan_servicos s where s.id = plan_servico_id));
create policy esc on plan_recursos for all to authenticated
  using (eh('diretor','engenheiro') and exists (select 1 from plan_servicos s where s.id = plan_servico_id))
  with check (eh('diretor','engenheiro') and exists (select 1 from plan_servicos s where s.id = plan_servico_id));
create policy sel on plan_dist for select to authenticated
  using (exists (select 1 from plan_servicos s where s.id = plan_servico_id));
create policy esc on plan_dist for all to authenticated
  using (eh('diretor','engenheiro') and exists (select 1 from plan_servicos s where s.id = plan_servico_id))
  with check (eh('diretor','engenheiro') and exists (select 1 from plan_servicos s where s.id = plan_servico_id));

-- produção
create policy sel on producao for select to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy esc on producao for all to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id))
  with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));

-- medição do cliente
create policy sel on medicoes for select to authenticated
  using (eh('diretor','engenheiro','controller','financeiro') and acesso_obra(obra_id));
create policy esc on medicoes for all to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id))
  with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy sel on medicao_itens for select to authenticated
  using (exists (select 1 from medicoes m where m.id = medicao_id));
create policy esc on medicao_itens for all to authenticated
  using (eh('diretor','engenheiro','controller') and exists (select 1 from medicoes m where m.id = medicao_id))
  with check (eh('diretor','engenheiro','controller') and exists (select 1 from medicoes m where m.id = medicao_id));

-- compras
create policy sel on compras for select to authenticated
  using (eh('diretor','engenheiro','controller','adm','financeiro') and acesso_obra(obra_id));
create policy ins on compras for insert to authenticated
  with check (eh('diretor','engenheiro','controller','adm') and acesso_obra(obra_id));
create policy upd on compras for update to authenticated
  using (eh('diretor','engenheiro','controller','adm') and acesso_obra(obra_id))
  with check (eh('diretor','engenheiro','controller','adm') and acesso_obra(obra_id));
create policy sel on compra_itens for select to authenticated using (exists (select 1 from compras c where c.id = compra_id));
create policy esc on compra_itens for all to authenticated
  using (eh('diretor','engenheiro','controller','adm') and exists (select 1 from compras c where c.id = compra_id))
  with check (eh('diretor','engenheiro','controller','adm') and exists (select 1 from compras c where c.id = compra_id));
create policy sel on compra_parcelas for select to authenticated using (exists (select 1 from compras c where c.id = compra_id));
create policy esc on compra_parcelas for all to authenticated
  using (eh('diretor','engenheiro','controller','adm') and exists (select 1 from compras c where c.id = compra_id))
  with check (eh('diretor','engenheiro','controller','adm') and exists (select 1 from compras c where c.id = compra_id));
create policy sel on compra_eventos for select to authenticated using (exists (select 1 from compras c where c.id = compra_id));

-- outros custos (folha, equipamento, terceiros): o ADM de obra não vê folha
create policy sel on lancamentos_custo for select to authenticated
  using (acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('adm','financeiro') and origem <> 'folha')));
create policy ins on lancamentos_custo for insert to authenticated
  with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id) and origem <> 'equipamento');
create policy upd on lancamentos_custo for update to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id))
  with check (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));

-- fechamento
create policy sel on fechamentos for select to authenticated
  using (not eh('pendente') and acesso_obra(obra_id));
create policy sel on justificativas for select to authenticated
  using (eh('diretor','engenheiro','controller') and acesso_obra(obra_id));
create policy ins on justificativas for insert to authenticated
  with check (eh('diretor','engenheiro') and acesso_obra(obra_id));

-- projeção
create policy sel on projecoes for select to authenticated using (eh('diretor','engenheiro') and acesso_obra(obra_id));
create policy upd on projecoes for update to authenticated
  using (eh('diretor','engenheiro') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro') and acesso_obra(obra_id));
create policy del on projecoes for delete to authenticated using (eh('diretor','engenheiro') and acesso_obra(obra_id));
create policy sel on projecao_meses for select to authenticated using (exists (select 1 from projecoes p where p.id = projecao_id));
create policy upd on projecao_meses for update to authenticated
  using (exists (select 1 from projecoes p where p.id = projecao_id))
  with check (exists (select 1 from projecoes p where p.id = projecao_id));

-- auditoria: só leitura; diretor vê tudo, engenheiro vê a sua obra
create policy sel on auditoria for select to authenticated
  using (eh('diretor') or (eh('engenheiro') and obra_id is not null and acesso_obra(obra_id)));

-- anexos (NF, comprovantes): bucket privado, pasta = id da obra
insert into storage.buckets (id, name, public) values ('anexos', 'anexos', false) on conflict do nothing;
create policy anexos_sel on storage.objects for select to authenticated
  using (bucket_id = 'anexos' and public.eh('diretor','engenheiro','controller','adm','financeiro')
         and public.acesso_obra(((storage.foldername(name))[1])::uuid));
create policy anexos_ins on storage.objects for insert to authenticated
  with check (bucket_id = 'anexos' and public.eh('diretor','engenheiro','controller','adm')
              and public.acesso_obra(((storage.foldername(name))[1])::uuid));
