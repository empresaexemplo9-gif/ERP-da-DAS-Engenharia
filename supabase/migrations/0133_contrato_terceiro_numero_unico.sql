-- 0133 · Uso real: dois contratos de terceiro em aberto com o mesmo número na mesma obra são quase sempre
-- o mesmo contrato cadastrado duas vezes (clique repetido ou cadastro refeito). O sistema passa a recusar e a
-- dizer o que fazer. Contrato encerrado não conta: o número pode ser reaproveitado no contrato que o substitui.
create or replace function fn_terc_numero_unico() returns trigger language plpgsql as $$
begin
  if coalesce(trim(new.numero), '') = '' or new.status = 'encerrado' then return new; end if;
  if exists (select 1 from terc_contratos c where c.obra_id = new.obra_id and c.id <> new.id and c.status <> 'encerrado'
             and lower(trim(c.numero)) = lower(trim(new.numero))) then
    raise exception 'Já existe contrato de terceiro em aberto com o número “%” nesta obra. Abra o contrato existente ou, se for um novo, use outro número.', trim(new.numero);
  end if;
  return new;
end $$;
drop trigger if exists trg_numero_unico on terc_contratos;
create trigger trg_numero_unico before insert or update of numero, status, obra_id on terc_contratos
  for each row execute function fn_terc_numero_unico();
