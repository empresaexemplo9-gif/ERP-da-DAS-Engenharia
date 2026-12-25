-- "Funcionalidades necessárias", planilha-modelo: lançamento com estaca fora dos limites da obra aparece nas divergências (revisar estacas).
CREATE OR REPLACE FUNCTION public.divergencias(p_obra uuid, p_ini date, p_fim date)
 RETURNS TABLE(chave text, grupo text, tipo text, data date, referencia text, campo text, lancado text, comparado text, comparado_com text, diferenca numeric, tela text, revisada boolean, revisao_nota text, revisao_por text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tol numeric; v_jor numeric; v_m numeric;
begin
  if not rel_pode(p_obra) then return; end if;
  if p_ini is null or p_fim is null or p_fim < p_ini then raise exception 'Informe o período: o fim não pode ser anterior ao início.'; end if;
  v_tol := regra_num('divergencia_tolerancia_pct', p_obra, 5);
  v_jor := regra_num('equip_jornada_h', p_obra, 0);
  select coalesce(nullif(estaca_m, 0), 20) into v_m from obras where id = p_obra;
  return query
  with li as (select l.* from leituras_ia l where l.obra_id = p_obra and l.situacao = 'aplicada' and l.ref_id is not null and (l.em at time zone 'America/Sao_Paulo')::date between p_ini and p_fim),
  d as (
    -- foto × lançamento: fichas (cabeçalho e linhas, na ordem do papel)
    select 'ia:' || li.id || ':c:' || x.campo ch, 'foto' gr, 'Ficha: foto × digitado' tp, f.data dt, coalesce(li.subtipo, f.tipo) || ' · ' || f.servico rf, coalesce(li.rotulos ->> x.campo, x.campo) cp,
           x.lancado la, x.foto co, x.quando cc, x.diferenca df, 'fichas' tl
      from li join fichas f on li.ref_tabela = 'fichas' and f.id = li.ref_id cross join lateral ia_difs(li.lido -> 'campos', f.cabecalho, li.aplicado -> 'campos') x
    union all
    select 'ia:' || li.id || ':l' || n.i || ':' || x.campo, 'foto', 'Ficha: foto × digitado', f.data, coalesce(li.subtipo, f.tipo) || ' · ' || f.servico, 'Linha ' || n.i || ' · ' || coalesce(li.rotulos ->> x.campo, x.campo),
           x.lancado, x.foto, x.quando, x.diferenca, 'fichas'
      from li join fichas f on li.ref_tabela = 'fichas' and f.id = li.ref_id
      cross join lateral jsonb_array_elements(case when jsonb_typeof(li.lido -> 'linhas') = 'array' then li.lido -> 'linhas' else '[]'::jsonb end) with ordinality n(v, i)
      cross join lateral ia_difs(n.v, (select fl.dados from ficha_linhas fl where fl.ficha_id = f.id order by fl.ordem offset (n.i - 1) limit 1), li.aplicado -> 'linhas' -> (n.i - 1)::int) x
    union all
    -- foto × lançamento: ticket de entrada, nota e abastecimento
    select 'ia:' || li.id || ':' || x.campo, 'foto', 'Ticket: foto × lançado', e.data, 'Ticket ' || coalesce(e.ticket, '—'), coalesce(li.rotulos ->> x.campo, x.campo), x.lancado, x.foto, x.quando, x.diferenca, 'estoque'
      from li join entradas_material e on li.ref_tabela = 'entradas_material' and e.id = li.ref_id cross join lateral ia_difs(ia_so_chaves(li.lido -> 'campos', to_jsonb(e)), to_jsonb(e), li.aplicado -> 'campos') x
    union all
    select 'ia:' || li.id || ':' || x.campo, 'foto', 'Nota: foto × lançado', c.data_emissao, coalesce(c.tipo_doc, 'Nota') || ' ' || coalesce(c.numero, '—'), coalesce(li.rotulos ->> x.campo, x.campo), x.lancado, x.foto, x.quando, x.diferenca, 'compras'
      from li join compras c on li.ref_tabela = 'compras' and c.id = li.ref_id
      cross join lateral ia_difs(((li.lido -> 'campos') - 'cnpj' - 'razao' - 'vencimento') || case when coalesce(regexp_replace(li.lido -> 'campos' ->> 'cnpj', '\D', '', 'g'), '') <> '' then jsonb_build_object('cnpj', regexp_replace(li.lido -> 'campos' ->> 'cnpj', '\D', '', 'g')) else '{}'::jsonb end,
        jsonb_build_object('numero', c.numero, 'serie', c.serie, 'data_emissao', c.data_emissao,
          'cnpj', (select regexp_replace(coalesce(fo.cnpj, ''), '\D', '', 'g') from fornecedores fo where fo.id = c.fornecedor_id),
          'valor_total', (select round(sum(ci.valor_total), 2) from compra_itens ci where ci.compra_id = c.id)), li.aplicado -> 'campos') x
    union all
    select 'ia:' || li.id || ':' || x.campo, 'foto', 'Abastecimento: foto × lançado', a.data, (select eq.codigo from equipamentos eq where eq.id = a.equipamento_id), coalesce(li.rotulos ->> x.campo, x.campo), x.lancado, x.foto, x.quando, x.diferenca, 'equipamentos'
      from li join equip_apontamentos a on li.ref_tabela = 'equip_apontamentos' and a.id = li.ref_id cross join lateral ia_difs(ia_so_chaves(li.lido -> 'campos', to_jsonb(a)), to_jsonb(a), li.aplicado -> 'campos') x
    union all
    -- lançamento × calculado: espessura da carga ou do trecho fora da tolerância do projeto
    select 'esp:' || s.producao_id || ':' || coalesce(nullif(s.ticket, ''), s.e1::text || '-' || coalesce(s.lado, '')), 'calculo', 'Espessura fora da tolerância', s.data,
           s.servico || ' · estacas ' || s.e1 || ' a ' || s.e2 || coalesce(' · ticket ' || nullif(s.ticket, ''), ''), 'Espessura (cm)', round(s.espessura * 100, 2)::text, round(s.esp_proj_cm, 2)::text, 'projeto',
           round(s.espessura * 100 - s.esp_proj_cm, 2), 'producao'
      from rel_segmentos_mat(p_obra, p_fim) s
      where s.data >= p_ini and s.area > 0 and s.espessura > 0 and s.esp_proj_cm > 0 and abs(s.espessura * 100 - s.esp_proj_cm) > coalesce(s.tol_cm, s.esp_proj_cm * 0.05)
    union all
    -- quantidade digitada × estacas, largura e espessura do próprio lançamento
    select 'qtd:' || p.id, 'calculo', 'Quantidade × dimensões do lançamento', p.data, p.servico || ' · estacas ' || p.estaca_ini || ' a ' || p.estaca_fim, 'Quantidade (' || p.unidade || ')', round(p.quantidade, 3)::text, round(g.calc, 3)::text,
           'estacas × largura' || case when un_norm(p.unidade) = 'm3' then ' × espessura' else '' end, round(p.quantidade - g.calc, 3), 'producao'
      from producao p cross join lateral (select abs(p.estaca_fim - p.estaca_ini) * v_m * p.largura * case when un_norm(p.unidade) = 'm3' then p.espessura else 1 end calc) g
      where p.obra_id = p_obra and p.data between p_ini and p_fim and p.ficha_id is null and p.estaca_ini is not null and p.estaca_fim is not null and p.largura > 0
        and (un_norm(p.unidade) = 'm2' or (un_norm(p.unidade) = 'm3' and p.espessura > 0)) and g.calc > 0 and abs(p.quantidade - g.calc) > g.calc * v_tol / 100
    union all
    -- horas trabalhadas × diferença do horímetro
    select 'hor:' || a.id, 'calculo', 'Horas × horímetro', a.data, e.codigo || ' · ' || e.descricao, 'Horas trabalhadas', round(a.horas_trab, 2)::text, round(a.medidor_fim - a.medidor_ini, 2)::text, 'horímetro final − inicial',
           round(a.horas_trab - (a.medidor_fim - a.medidor_ini), 2), 'equipamentos'
      from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id
      where a.obra_id = p_obra and a.data between p_ini and p_fim and e.medidor = 'horimetro' and a.medidor_ini is not null and a.medidor_fim is not null and a.horas_trab is not null
        and abs(a.horas_trab - (a.medidor_fim - a.medidor_ini)) > 0.5
    union all
    -- horas do dia do equipamento × jornada (regra "equip_jornada_h"; sem regra, só o que passa de 24 h)
    select 'jor:' || a.equipamento_id || ':' || a.data, 'calculo', 'Horas do dia × jornada', a.data, e.codigo || ' · ' || e.descricao, 'Trabalhadas + paradas + à disposição + manutenção', round(a.h, 2)::text,
           case when v_jor > 0 then round(v_jor, 2)::text else '24' end, case when v_jor > 0 then 'jornada da regra' else 'limite do dia' end, round(a.h - case when v_jor > 0 then v_jor else 24 end, 2), 'equipamentos'
      from (select x.equipamento_id, x.data, sum(coalesce(x.horas_trab, 0) + coalesce(x.horas_paradas, 0) + coalesce(x.horas_disposicao, 0) + coalesce(x.horas_manutencao, 0)) h
              from equip_apontamentos x where x.obra_id = p_obra and x.data between p_ini and p_fim group by 1, 2) a join equipamentos e on e.id = a.equipamento_id
      where a.h > 0 and case when v_jor > 0 then abs(a.h - v_jor) > 0.25 else a.h > 24 end
    union all
    -- litros lançados × encerrante da bomba
    select 'enc:' || a.id, 'calculo', 'Litros × encerrante', a.data, e.codigo || ' · ' || e.descricao, 'Litros', round(a.litros, 2)::text, round(a.encerrante_fim - a.encerrante_ini, 2)::text, 'encerrante final − inicial',
           round(a.litros - (a.encerrante_fim - a.encerrante_ini), 2), 'equipamentos'
      from equip_apontamentos a join equipamentos e on e.id = a.equipamento_id
      where a.obra_id = p_obra and a.data between p_ini and p_fim and a.litros > 0 and a.encerrante_ini is not null and a.encerrante_fim is not null and abs(a.litros - (a.encerrante_fim - a.encerrante_ini)) > 0.5
    union all
    -- peso aplicado na pista × pesagem do mesmo ticket na usina
    select 'tkt:' || u.data || ':' || u.tk, 'calculo', 'Aplicado × pesagem da usina', u.data, 'Ticket ' || u.tk, 'Peso aplicado (t)', round(a.peso, 3)::text, round(u.liq, 3)::text, 'pesagem da usina', round(a.peso - u.liq, 3), 'fichas'
      from (select f.data, trim(l.dados ->> 'ticket') tk, sum(coalesce(rel_num(l.dados ->> 'bruto'), 0) - coalesce(rel_num(l.dados ->> 'tara'), 0)) liq
              from fichas f join ficha_linhas l on l.ficha_id = f.id where f.obra_id = p_obra and f.tipo = 'usina' and f.data between p_ini and p_fim group by 1, 2) u
      join (select f.data, trim(l.dados ->> 'ticket') tk, sum(coalesce(rel_num(l.dados ->> 'peso'), 0)) peso
              from fichas f join ficha_linhas l on l.ficha_id = f.id where f.obra_id = p_obra and f.tipo = 'aplicacao' and f.data between p_ini and p_fim group by 1, 2) a on a.data = u.data and a.tk = u.tk
      where coalesce(u.tk, '') <> '' and abs(a.peso - u.liq) > 0.05
    union all
    -- quantidade da nota × soma dos tickets recebidos
    select 'nf:' || n.compra_id || ':' || n.insumo_id, 'calculo', 'Nota × tickets recebidos', n.data_emissao, n.documento || ' · ' || n.fornecedor, n.insumo || ' (' || n.unidade || ')', round(n.qtd_nota, 3)::text, round(n.qtd_tickets, 3)::text,
           n.tickets || ' ticket(s)', round(n.qtd_nota - n.qtd_tickets, 3), 'estoque'
      from entradas_nota_conferencia(p_obra) n where n.data_emissao between p_ini and p_fim and abs(n.qtd_nota - n.qtd_tickets) > greatest(0.005, abs(n.qtd_nota) * 0.0005)
    union all
    -- estaca lançada fora dos limites cadastrados da obra: entra na lista para revisar as estacas
    select 'est:' || p.id, 'calculo', 'Estacas fora dos limites da obra', p.data, p.servico || ' · estacas ' || p.estaca_ini || ' a ' || p.estaca_fim, 'Estacas',
           least(p.estaca_ini, p.estaca_fim)::text || ' a ' || greatest(p.estaca_ini, p.estaca_fim)::text, least(o.estaca_ini, o.estaca_fim)::text || ' a ' || greatest(o.estaca_ini, o.estaca_fim)::text, 'limites da obra',
           round(greatest(least(o.estaca_ini, o.estaca_fim) - least(p.estaca_ini, p.estaca_fim), greatest(p.estaca_ini, p.estaca_fim) - greatest(o.estaca_ini, o.estaca_fim))::numeric, 3), 'producao'
      from producao p join obras o on o.id = p.obra_id
      where p.obra_id = p_obra and p.data between p_ini and p_fim and p.estaca_ini is not null and p.estaca_fim is not null and o.estaca_ini is not null and o.estaca_fim is not null
        and (least(p.estaca_ini, p.estaca_fim) < least(o.estaca_ini, o.estaca_fim) or greatest(p.estaca_ini, p.estaca_fim) > greatest(o.estaca_ini, o.estaca_fim)))
  select d.ch, d.gr, d.tp, d.dt, d.rf, d.cp, d.la, d.co, d.cc, d.df, d.tl, r.chave is not null, r.nota, r.por
  from d left join divergencia_revisoes r on r.obra_id = p_obra and r.chave = d.ch
  order by (r.chave is not null), d.dt desc, d.tp, d.rf, d.cp;
end $function$;

notify pgrst, 'reload schema';
