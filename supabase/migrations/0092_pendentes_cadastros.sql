-- Pendentes de cadastros e alçadas: DP marca a documentação da admissão como conferida, setor nas equipes,
-- ADM da obra lança alojamento, e o financeiro só lança título avulso de guia, reposição de caixa ou adiantamento.

alter table colaboradores add column dp_conferida_em timestamptz, add column dp_conferida_por text;
alter table equipes add column setor text;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
-- passo 4 da admissão: o DP confere a documentação e o cadastro fica "em registro" até a finalização
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)',
  'elsif p_acao = ''devolver'' and c.situacao = ''enviada_dp'' and p in (''dp'',''diretor'') then',
  'elsif p_acao = ''conferir'' and c.situacao = ''enviada_dp'' and p in (''dp'',''diretor'') then
    novo := ''enviada_dp'';
    update colaboradores set dp_conferida_em = now(), dp_conferida_por = meu_nome() where id = p_id;
    perform notificar(''adm'', null, c.obra_id, ''Documentação da admissão conferida pelo DP'', c.nome || '' · em registro no eSocial'', ''colaboradores'');
  elsif p_acao = ''devolver'' and c.situacao = ''enviada_dp'' and p in (''dp'',''diretor'') then');
select pg_temp._troca('colaborador_transicao(uuid, text, jsonb)',
  'update colaboradores set situacao = novo, motivo = p_dados->>''motivo'' where id = p_id;
  elsif p_acao = ''finalizar''',
  'update colaboradores set situacao = novo, motivo = p_dados->>''motivo'', dp_conferida_em = null, dp_conferida_por = null where id = p_id;
  elsif p_acao = ''finalizar''');

-- ADM da obra cadastra e ajusta os alojamentos
drop policy esc on alojamentos;
create policy esc on alojamentos for all to authenticated
  using (eh('diretor','engenheiro','controller','adm') and acesso_obra(obra_id)) with check (eh('diretor','engenheiro','controller','adm') and acesso_obra(obra_id));

-- o financeiro não lança despesa própria: avulso só de guia, reposição de caixa ou adiantamento; "outro" só pelo diretor
drop policy ins on fin_avulsos;
create policy ins on fin_avulsos for insert to authenticated with check (eh('diretor') or (eh('financeiro') and categoria in ('guia','reposicao_caixa','adiantamento')));
