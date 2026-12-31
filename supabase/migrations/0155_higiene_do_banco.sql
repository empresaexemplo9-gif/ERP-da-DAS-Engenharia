-- Ajustes apontados pelo diagnóstico de 31/12/2026 (verificador do serviço de banco). Nenhuma regra de negócio muda.

-- 1. Chaves estrangeiras sem índice: junções e filtros por cadastro, e a conferência feita ao excluir o registro apontado
create index if not exists producao_usina_id_idx on producao (usina_id);
create index if not exists terc_contratos_equipamento_id_idx on terc_contratos (equipamento_id);
create index if not exists obra_servicos_servico_idx on obra_servicos (servico);
create index if not exists servico_materiais_insumo_id_idx on servico_materiais (insumo_id);
create index if not exists fornecedor_materiais_fornecedor_id_idx on fornecedor_materiais (fornecedor_id);
create index if not exists fornecedor_materiais_insumo_id_idx on fornecedor_materiais (insumo_id);
create index if not exists entradas_material_deposito_id_idx on entradas_material (deposito_id);
create index if not exists entradas_material_fornecedor_id_idx on entradas_material (fornecedor_id);
create index if not exists entradas_material_insumo_id_idx on entradas_material (insumo_id);
create index if not exists entradas_material_servico_idx on entradas_material (servico);
create index if not exists entradas_material_transportador_id_idx on entradas_material (transportador_id);
create index if not exists entradas_material_veiculo_id_idx on entradas_material (veiculo_id);
create index if not exists producao_plano_dia_servico_idx on producao_plano_dia (servico);
create index if not exists ensaio_tipos_servico_idx on ensaio_tipos (servico);
create index if not exists ensaios_servico_idx on ensaios (servico);
create index if not exists ensaios_tipo_id_idx on ensaios (tipo_id);
create index if not exists integracao_chaves_obra_id_idx on integracao_chaves (obra_id);
create index if not exists integracao_recebidos_chave_id_idx on integracao_recebidos (chave_id);
create index if not exists super_reservas_usado_por_idx on super_reservas (usado_por);

-- 2. Funções que ainda não tinham o caminho de busca fixo (todas só usam o esquema public e funções nativas)
alter function fn_req_fech_trava() set search_path = public;
alter function fn_terc_numero_unico() set search_path = public;
alter function req_linha_locacao(requisicoes) set search_path = public;
alter function rel_num(text) set search_path = public;
alter function rel_fracao(numeric, numeric, numeric, numeric) set search_path = public;
alter function ia_igual(text, text) set search_path = public;
alter function ia_difs(jsonb, jsonb, jsonb) set search_path = public;
alter function ia_so_chaves(jsonb, jsonb) set search_path = public;
alter function int_txt(text) set search_path = public;
alter function int_norm(jsonb) set search_path = public;
alter function int_pega(jsonb, text[]) set search_path = public;
alter function int_num(text) set search_path = public;
alter function int_data(text) set search_path = public;
alter function int_hora(text) set search_path = public;
alter function integracao__normaliza(text, jsonb, jsonb) set search_path = public;

-- 3. Funções de gatilho: quem as dispara é o banco, ao gravar na tabela; ninguém precisa da permissão de executá-las
--    (o disparo não depende dela). Sai a permissão de visitante, de usuário e a pública.
do $$ declare f record; begin
  for f in select p.oid::regprocedure as assinatura from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prorettype = 'trigger'::regtype
  loop execute format('revoke all on function %s from public, anon, authenticated', f.assinatura); end loop;
end $$;
