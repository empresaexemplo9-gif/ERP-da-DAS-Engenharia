-- A migração 0015 revogou, junto com as demais funções, o acesso sem login à página de validação do checklist.
-- Devolve a permissão. Daqui em diante, toda migração que fizer "revoke ... from anon" em bloco deve repetir este grant.
grant execute on function chk_publico(uuid), chk_responder(uuid, boolean, text) to anon, authenticated;
