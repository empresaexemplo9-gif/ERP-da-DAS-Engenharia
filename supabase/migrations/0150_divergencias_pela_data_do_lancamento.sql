-- Divergências "foto × lançado": o período filtra pela data do lançamento, não pelo dia em que a foto foi lida.
-- A lista já mostrava a data da ficha, do ticket, da nota ou do abastecimento, mas escolhia as leituras pelo dia da leitura.
-- Uma ficha de 30/12 fotografada em 02/01 ficava fora de dezembro (o mês que o controller está conferindo) e aparecia em janeiro.
do $m$
declare def text; velho text; novo text;
begin
  def := pg_get_functiondef('divergencias(uuid, date, date)'::regprocedure);
  velho := $v$and (l.em at time zone 'America/Sao_Paulo')::date between p_ini and p_fim)$v$;
  novo := $n$and coalesce(case l.ref_tabela
        when 'fichas' then (select f.data from fichas f where f.id = l.ref_id)
        when 'entradas_material' then (select e.data from entradas_material e where e.id = l.ref_id)
        when 'compras' then (select c.data_emissao from compras c where c.id = l.ref_id)
        when 'equip_apontamentos' then (select a.data from equip_apontamentos a where a.id = l.ref_id) end,
      (l.em at time zone 'America/Sao_Paulo')::date) between p_ini and p_fim)$n$;
  if position(velho in def) = 0 then raise exception 'divergencias(): trecho do filtro por data da leitura não encontrado'; end if;
  execute replace(def, velho, novo);
end $m$;

notify pgrst, 'reload schema';
