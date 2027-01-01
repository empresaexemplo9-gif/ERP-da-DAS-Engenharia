-- Permissões das tabelas do vínculo com a Microsoft exatamente como o desenho.
-- No Supabase, tabela nova nasce com todas as permissões para o usuário logado. As políticas de linha da 0156 já barravam
-- alterar e apagar o registro de envios; aqui a permissão também sai, junto com TRUNCATE, REFERENCES e TRIGGER, que
-- política de linha não cobre.
revoke all on microsoft_envios from anon, authenticated, public;
grant select, insert on microsoft_envios to authenticated;
revoke all on microsoft_contas from anon, authenticated, public;
grant select, insert, update, delete on microsoft_contas to authenticated;
