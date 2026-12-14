-- ERP DAS Engenharia · PIX no arquivo de pagamento ao banco
-- Favorecido com chave PIX cadastrada é pago por PIX (forma 45, câmara 009), mesmo sem agência e conta.
-- Tipos de chave: telefone, e-mail, CPF/CNPJ (usa o documento do cadastro) e aleatória.

alter table fornecedores
  add column pix_tipo text check (pix_tipo in ('telefone','email','cpf_cnpj','aleatoria')),
  add column pix_chave text,
  add constraint fornecedores_pix_check check (pix_tipo is null or pix_tipo = 'cpf_cnpj' or coalesce(trim(pix_chave), '') <> '');
alter table colaborador_privado
  add column pix_tipo text check (pix_tipo in ('telefone','email','cpf_cnpj','aleatoria')),
  add column pix_chave text,
  add constraint colaborador_privado_pix_check check (pix_tipo is null or pix_tipo = 'cpf_cnpj' or coalesce(trim(pix_chave), '') <> '');

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'fo.conta_dv, t.valor, t.documento ref', 'fo.conta_dv, fo.pix_tipo, fo.pix_chave, t.valor, t.documento ref');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'pv.conta_dv, t.valor, t.descricao', 'pv.conta_dv, pv.pix_tipo, pv.pix_chave, t.valor, t.descricao');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'pv.conta_dv, t.valor, ''DGP''', 'pv.conta_dv, pv.pix_tipo, pv.pix_chave, t.valor, ''DGP''');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'pv.conta_dv, fi.liquido,', 'pv.conta_dv, pv.pix_tipo, pv.pix_chave, fi.liquido,');
select pg_temp._troca('fin_remessa_gerar(uuid, date)',
  'd.banco_codigo is not null and coalesce(d.agencia, '''') <> '''' and coalesce(d.conta, '''') <> '''' and length(',
  '((d.banco_codigo is not null and coalesce(d.agencia, '''') <> '''' and coalesce(d.conta, '''') <> '''') or d.pix_tipo is not null) and length(');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', '''conta_dv'', conta_dv, ''valor'', valor', '''conta_dv'', conta_dv, ''pix_tipo'', pix_tipo, ''pix_chave'', trim(pix_chave), ''valor'', valor');
select pg_temp._troca('fin_remessa_gerar(uuid, date)', 'Favorecido sem banco, agência, conta ou CPF/CNPJ no cadastro', 'Favorecido sem conta bancária nem chave PIX, ou sem CPF/CNPJ, no cadastro');
