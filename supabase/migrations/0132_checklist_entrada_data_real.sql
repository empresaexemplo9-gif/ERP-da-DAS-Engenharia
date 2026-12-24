-- 0132 · Uso real: equipamento que já estava na obra antes do primeiro checklist.
-- O apontamento só é aceito a partir da data do checklist de entrada. Na implantação a frota já está na obra,
-- então a diretoria ou a engenharia informam a data real da entrada no rascunho do checklist. Fica na auditoria.
create or replace function chk_data_real(p_id uuid, p_data date, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare c chk%rowtype;
begin
  select * into c from chk where id = p_id;
  if not found then raise exception 'Checklist não encontrado.'; end if;
  if not (eh('diretor', 'engenheiro') and acesso_obra(c.obra_id)) then
    raise exception 'A data real de entrada é informada pela diretoria ou pela engenharia da obra.'; end if;
  if c.tipo <> 'entrada' or c.status <> 'rascunho' then
    raise exception 'A data real só pode ser informada no checklist de entrada ainda em rascunho.'; end if;
  if p_data is null or p_data > hoje_br() then raise exception 'Informe uma data de hoje para trás.'; end if;
  if length(trim(coalesce(p_motivo, ''))) < 5 then raise exception 'Explique por que a entrada está sendo registrada depois (ex.: equipamento já estava na obra na implantação).'; end if;
  if exists (select 1 from chk s where s.equipamento_id = c.equipamento_id and s.status = 'finalizado' and dia_br(s.data_hora) >= p_data and s.id <> c.id) then
    raise exception 'Já existe checklist finalizado deste equipamento nessa data ou depois dela.'; end if;
  perform set_config('app.rpc', '1', true);
  update chk set data_hora = (p_data::text || ' 07:00:00 America/Sao_Paulo')::timestamptz,
                 obs = trim(coalesce(obs || ' · ', '') || 'Entrada real em ' || to_char(p_data, 'DD/MM/YYYY') || ': ' || trim(p_motivo))
   where id = p_id;
  perform set_config('app.rpc', '', true);
end $$;
revoke all on function chk_data_real(uuid, date, text) from public, anon;
grant execute on function chk_data_real(uuid, date, text) to authenticated;
