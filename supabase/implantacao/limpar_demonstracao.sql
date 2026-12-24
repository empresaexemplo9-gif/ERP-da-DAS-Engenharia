-- Início do uso real: remove tudo o que é de demonstração e deixa a plataforma vazia, pronta para ser alimentada
-- pelos usuários da empresa. Roda uma vez, no banco de produção, depois de um backup. Pode rodar de novo sem efeito.
--
-- Sai:  a obra DEMO-001 com todos os lançamentos, os cadastros fictícios (fornecedor, material, equipamento, funções de
--       exemplo, colaboradores A/B/C), as contas @demo.ear e o histórico de auditoria dos dados de demonstração.
-- Fica: o que é estrutura da empresa ou tabela legal: serviços, centros de custo, plano de contas e de-para,
--       rubricas e tabelas de INSS/IRRF, tributos federais, feriados nacionais, modelos de checklist, regras da empresa,
--       contas de pessoas reais e a configuração de backup.
--
-- Não é migração de propósito: as migrações continuam criando a obra de demonstração, que os testes de aceite usam.
begin;

do $$
declare v_obra uuid; r record; v_passo int := 0; v_falta int; v_n bigint; v_havia boolean;
begin
  -- as travas de negócio (mês fechado, planejamento aprovado, medição aprovada, exclusão com motivo) protegem dados reais;
  -- aqui elas são desligadas só durante esta limpeza e religadas no fim. As ligações entre tabelas continuam valendo.
  if exists (select 1 from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
             where n.nspname = 'public' and not t.tgisinternal and t.tgenabled = 'D') then
    raise exception 'Há gatilho desligado no banco: confira antes de limpar.'; end if;
  for r in select c.oid::regclass as tab from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r' and exists (select 1 from pg_trigger t where t.tgrelid = c.oid and not t.tgisinternal) loop
    execute format('alter table %s disable trigger user', r.tab);
  end loop;

  select id into v_obra from obras where codigo = 'DEMO-001';
  v_havia := v_obra is not null or exists (select 1 from auth.users where email like '%@demo.ear');
  if v_obra is not null then
    -- apaga o que é da obra em todas as tabelas ligadas a ela, em passadas: algumas só saem depois de outras
    -- (equipamento e colaborador, por exemplo, só depois dos apontamentos e do ponto)
    loop
      v_passo := v_passo + 1; v_falta := 0;
      for r in select c.conrelid::regclass as tab, a.attname as col from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
               where c.contype = 'f' and c.confrelid = 'obras'::regclass and c.conrelid <> 'obras'::regclass loop
        begin
          execute format('delete from %s where %I = $1', r.tab, r.col) using v_obra;
        exception when foreign_key_violation then v_falta := v_falta + 1;
        end;
      end loop;
      exit when v_falta = 0 or v_passo >= 8;
    end loop;
    if v_falta > 0 then raise exception 'Não foi possível apagar todos os registros ligados à obra de demonstração.'; end if;
    delete from obras where id = v_obra;
  end if;

  -- cadastros fictícios que não pertencem a uma obra
  delete from colaboradores where nome ~ '^Colaborador [A-Z]$';
  delete from fornecedores where razao ilike '%fictíci%';
  delete from insumos where codigo ilike '%DEMO%' or descricao ilike '%demonstrativ%';
  delete from equipamentos where codigo ilike '%DEMO%';
  delete from funcoes where nome ilike '%(exemplo)%';
  delete from equipes where nome ilike '%demonstrativ%';
  delete from depositos where nome ilike '%demonstrativ%';

  -- contas de demonstração (o perfil e os vínculos saem junto)
  delete from auth.users where email like '%@demo.ear';

  -- o histórico de auditoria até aqui só registra dados de demonstração
  if v_havia then
    delete from notificacoes;   -- avisos gerados pelos dados e pelas contas de demonstração
    select count(*) into v_n from auditoria;
    delete from auditoria;
  end if;

  for r in select c.oid::regclass as tab from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r' and exists (select 1 from pg_trigger t where t.tgrelid = c.oid and not t.tgisinternal) loop
    execute format('alter table %s enable trigger user', r.tab);
  end loop;
  if v_havia then
    insert into auditoria (tabela, acao, usuario_nome, motivo, depois)
    values ('obras', 'DELETE', 'Implantação', 'Início do uso real: dados e contas de demonstração removidos.', jsonb_build_object('registros_de_auditoria_da_demonstracao', v_n));
  end if;
end $$;

commit;

-- conferência: o que sobrou com linhas (só deve aparecer estrutura da empresa, tabelas legais, contas reais e backup)
select c.relname as tabela, (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from %I', c.relname), false, true, '')))[1]::text::bigint as linhas
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r'
  and (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from %I', c.relname), false, true, '')))[1]::text::bigint > 0
order by 1;
