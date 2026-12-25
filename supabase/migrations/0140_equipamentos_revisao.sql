-- Revisão contra a especificação, seção 6 (equipamentos e diesel).

-- 6.7 "Se o dono não responder no prazo configurado, o status fica 'Validado por falta de resposta'. O sistema guarda o envio":
-- o prazo só corre depois de um envio registrado ao dono (link copiado, e-mail aberto ou e-mail automático). Checklist
-- finalizado e nunca enviado continua aguardando, em vez de virar "validado por falta de resposta".
create or replace function chk_situacao(c chk, prazo integer) returns text language sql stable set search_path = public as $$
  select case when c.validacao = 'pendente' and c.link_enviado_em is not null and c.enviado_em < now() - make_interval(days => prazo) then 'sem_resposta' else c.validacao end
$$;

-- 6.3 e 6.6 Consumo real: litros ÷ horas, ou km ÷ litros para veículo por odômetro, na mesma unidade do consumo padrão do cadastro
-- (L/h ou km/L). O relatório dividia litros por km e comparava com um padrão em km/L.
CREATE OR REPLACE FUNCTION public.rel_equipamentos(p_obra uuid, p_ini date, p_fim date, p_servico text DEFAULT NULL::text)
 RETURNS TABLE(equipamento_id uuid, codigo text, descricao text, tipo text, propriedade text, dias integer, horas_trab numeric, horas_disp numeric, horas_paradas numeric, parada_mecanica numeric, disponibilidade numeric, utilizacao numeric, litros numeric, km numeric, consumo numeric, consumo_padrao numeric, medidor text, producao numeric, prod_unidade text, prod_hora numeric, tarifa numeric, tarifa_unidade text, custo_operacao numeric, custo_hora numeric, servicos text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with a as (select x.equipamento_id, count(distinct x.data)::int dias, sum(x.horas_trab) ht, sum(x.horas_disposicao) hd,
                    sum(x.horas_paradas) filter (where coalesce(x.motivo_parada, '') not ilike 'manuten%') hp,
                    sum(x.horas_manutencao) + coalesce(sum(x.horas_paradas) filter (where x.motivo_parada ilike 'manuten%'), 0) hm,
                    sum(x.litros) l, sum(x.km) km, string_agg(distinct x.servico, ', ' order by x.servico) sv
             from equip_apontamentos x where x.obra_id = p_obra and x.data between p_ini and p_fim and (p_servico is null or x.servico = p_servico) group by 1),
  pr as (select p.equipamento_id, sum(p.quantidade) q, min(p.unidade) un, count(distinct un_norm(p.unidade)) nun
         from producao p where p.obra_id = p_obra and p.data between p_ini and p_fim and p.equipamento_id is not null and (p_servico is null or p.servico = p_servico) group by 1),
  c as (select * from equip_custos(p_obra, p_ini, p_fim))
  select e.id, e.codigo, e.descricao, e.tipo, e.propriedade, a.dias, coalesce(a.ht, 0), coalesce(a.hd, 0), coalesce(a.hp, 0), coalesce(a.hm, 0),
         round((coalesce(a.ht, 0) + coalesce(a.hd, 0) + coalesce(a.hp, 0)) / nullif(coalesce(a.ht, 0) + coalesce(a.hd, 0) + coalesce(a.hp, 0) + coalesce(a.hm, 0), 0) * 100, 1),
         round(coalesce(a.ht, 0) / nullif(coalesce(a.ht, 0) + coalesce(a.hd, 0) + coalesce(a.hp, 0), 0) * 100, 1),
         coalesce(a.l, 0), coalesce(a.km, 0),
         case when e.medidor = 'odometro' then round(nullif(a.km, 0) / nullif(a.l, 0), 2) else round(coalesce(a.l, 0) / nullif(a.ht, 0), 2) end, e.consumo_padrao, e.medidor,
         case when pr.nun = 1 then pr.q end, case when pr.nun = 1 then pr.un end, case when pr.nun = 1 then round(pr.q / nullif(a.ht, 0), 2) end,
         e.valor, e.valor_unidade,
         case when p_servico is null then coalesce(c.custo_diesel, 0) + coalesce(c.custo_manutencao, 0) + coalesce(c.custo_lubrificante, 0) end,
         case when p_servico is null then round((coalesce(c.custo_diesel, 0) + coalesce(c.custo_manutencao, 0) + coalesce(c.custo_lubrificante, 0)) / nullif(a.ht, 0), 2) end,
         a.sv
  from a join equipamentos e on e.id = a.equipamento_id left join pr on pr.equipamento_id = e.id left join c on c.equipamento_id = e.id
  where rel_pode(p_obra)
  order by e.codigo
$function$;

-- pendência "equipamentos com consumo fora do padrão": gasta mais que o padrão quem faz MENOS km por litro ou MAIS litros por hora
CREATE OR REPLACE FUNCTION public.rel_painel(p_obra uuid, p_ini date, p_fim date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare j jsonb; o obras; v_dias jsonb; v_frota jsonb; v_cargas jsonb; v_ens jsonb; v_folga jsonb; v_pend jsonb; v_cons int;
begin
  if not rel_pode(p_obra) then return null; end if;
  if p_ini is null or p_fim is null or p_fim < p_ini then raise exception 'Informe o período: o fim não pode ser anterior ao início.'; end if;
  select * into o from obras where id = p_obra;
  select jsonb_build_object('corridos', p_fim - p_ini + 1, 'com_diario', count(*), 'programados', count(*) filter (where d.programado),
           'trabalhados', count(*) filter (where d.condicao = 'trabalhado'), 'parciais', count(*) filter (where d.condicao = 'parcial'),
           'impraticaveis', count(*) filter (where d.condicao = 'impraticavel'), 'folgas', count(*) filter (where d.condicao = 'folga'), 'chuva_mm', coalesce(sum(d.chuva_mm), 0))
    into v_dias from obra_diario d where d.obra_id = p_obra and d.data between p_ini and p_fim;
  select jsonb_build_object('equipamentos', count(*), 'horas_trab', coalesce(sum(e.horas_trab), 0), 'parada_mecanica', coalesce(sum(e.parada_mecanica), 0), 'litros', coalesce(sum(e.litros), 0),
           'disponibilidade', round(sum(e.horas_trab + e.horas_disp + e.horas_paradas) / nullif(sum(e.horas_trab + e.horas_disp + e.horas_paradas + e.parada_mecanica), 0) * 100, 1),
           'utilizacao', round(sum(e.horas_trab) / nullif(sum(e.horas_trab + e.horas_disp + e.horas_paradas), 0) * 100, 1)),
         (count(*) filter (where e.consumo_padrao > 0 and case when e.medidor = 'odometro' then e.consumo < e.consumo_padrao * (1 - coalesce(o.consumo_desvio_pct, 10) / 100)
                                                           else e.consumo > e.consumo_padrao * (1 + coalesce(o.consumo_desvio_pct, 10) / 100) end))::int
    into v_frota, v_cons from rel_equipamentos(p_obra, p_ini, p_fim) e;
  select jsonb_build_object('total', count(*), 'ok', count(*) filter (where abs(s.espessura * 100 - s.esp_proj_cm) <= coalesce(s.tol_cm, s.esp_proj_cm * 0.05)))
    into v_cargas from rel_segmentos_mat(p_obra, p_fim) s where s.data >= p_ini and s.area > 0 and s.espessura > 0 and s.esp_proj_cm > 0;
  select jsonb_build_object('total', count(*), 'ok', count(*) filter (where e.situacao = 'ok')) into v_ens from ensaios e where e.obra_id = p_obra and e.data between p_ini and p_fim;
  select jsonb_build_object('ini', f.ini, 'fim', f.fim, 'descricao', f.descricao, 'dias', f.ini - hoje_br()) into v_folga
    from obra_folgas f where f.obra_id = p_obra and f.fim >= hoje_br() order by f.ini limit 1;
  v_pend := jsonb_build_object(
    'cargas_fora', (v_cargas->>'total')::int - (v_cargas->>'ok')::int,
    'ensaios_fora', (v_ens->>'total')::int - (v_ens->>'ok')::int,
    'consumo_acima', coalesce(v_cons, 0),
    'fichas_abertas', (select count(*) from fichas f where f.obra_id = p_obra and f.data between p_ini and p_fim and not f.conferida),
    'producao_sem_conferir', (select count(*) from producao p where p.obra_id = p_obra and p.data between p_ini and p_fim and not coalesce(p.conferido, false)),
    'estoque_negativo', (select count(*) from v_estoque_saldo s where s.obra_id = p_obra and s.saldo < 0),
    'dias_sem_diario', greatest(0, (least(p_fim, hoje_br()) - p_ini + 1) - (select count(*) from obra_diario d where d.obra_id = p_obra and d.data between p_ini and least(p_fim, hoje_br()))));
  return jsonb_build_object('dias', v_dias, 'frota', v_frota, 'cargas', v_cargas, 'ensaios', v_ens, 'folga', v_folga, 'pendencias', v_pend);
end $function$;

CREATE OR REPLACE FUNCTION public.equip_medicao_transicao(p_id uuid, p_acao text, p_motivo text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m equip_medicoes; e equipamentos; p perfil_t := meu_perfil(); novo text; fim date; v_serv text; v_cc text; v_adj numeric; cs chk; v_sit text;
begin
  select * into m from equip_medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) then raise exception 'Medição não encontrada.'; end if;
  select * into e from equipamentos where id = m.equipamento_id;
  fim := (m.competencia + interval '1 month - 1 day')::date;
  if p_acao = 'enviar' and m.status in ('rascunho','devolvida') then perform req_sincronizar_locacao(p_id); end if;
  if p_acao in ('devolver','cancelar') and coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  -- última medição do equipamento na obra: o checklist de saída vai ao dono para validação antes de fechar (6.7)
  if m.chk_saida is not null and p_acao in ('enviar','aprovar') then
    select * into cs from chk where id = m.chk_saida;
    v_sit := chk_situacao(cs, (select o.chk_prazo_dias from obras o where o.id = m.obra_id));
    if p_acao = 'enviar' and cs.validacao = 'pendente' and cs.link_enviado_em is null then
      raise exception 'Esta é a última medição do equipamento na obra: envie antes o checklist de saída ao dono para validação (Checklist → abrir o de saída → copiar o link ou enviar o e-mail).'; end if;
    if p_acao = 'aprovar' and m.status = 'aguardando_diretor' and v_sit = 'contestado' and coalesce(trim(p_motivo), '') = '' then
      raise exception 'O dono contestou o checklist de saída deste equipamento. Para aprovar a última medição, informe como a contestação foi tratada.'; end if;
  end if;
  if p_acao = 'enviar' and m.status in ('rascunho','devolvida') and p in ('adm_equip','engenheiro','diretor') then
    if m.anexo_path is null or coalesce(trim(m.documento), '') = '' then raise exception 'Informe o número e anexe a fatura ou medição do locador antes de enviar.'; end if;
    novo := 'aguardando_engenheiro';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := 'aguardando_diretor';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_diretor' and p = 'diretor' then
    if mes_fechado(m.obra_id, fim) then raise exception 'O mês desta medição já está fechado; reabra o mês para aprovar.'; end if;
    novo := 'aprovada';
  elsif p_acao = 'devolver' and ((m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor')) or (m.status = 'aguardando_diretor' and p = 'diretor')) then novo := 'devolvida';
  elsif p_acao = 'cancelar' and m.status in ('rascunho','devolvida') and p in ('adm_equip','engenheiro','diretor') then novo := 'cancelada';
  else raise exception 'Ação "%" não permitida para o seu perfil nesta situação (%).', p_acao, m.status; end if;
  perform set_config('app.rpc', '1', true);
  update equip_medicoes set status = novo, motivo = case when p_acao in ('devolver','cancelar') then p_motivo when novo = 'aprovada' and v_sit = 'contestado' then 'Checklist de saída contestado: ' || trim(p_motivo) else motivo end,
    aprovado_por = case when novo = 'aprovada' then meu_nome() else aprovado_por end, aprovado_em = case when novo = 'aprovada' then now() else aprovado_em end where id = p_id;
  v_adj := m.valor_final - m.bruto + coalesce((select sum(q.valor) from requisicoes q where q.equip_medicao_id = p_id and q.efeito = 'desconta' and q.status in ('aprovada','atendida')), 0);
  if novo = 'aprovada' and v_adj <> 0 then   -- os descontos reduzem o custo e a conta a pagar do mês
    select l.servico, l.cc into v_serv, v_cc from lancamentos_custo l
      where l.obra_id = m.obra_id and l.origem = 'equipamento' and not l.cancelado and l.data = fim and l.ref = 'MED-EQ ' || to_char(m.competencia, 'MM/YYYY') and split_part(l.descricao, ' · ', 1) = e.codigo
      order by l.valor desc limit 1;
    v_serv := coalesce(v_serv, e.servico); v_cc := coalesce(v_cc, e.cc);   -- sem custo fechado no mês, vale o serviço do cadastro do equipamento
    insert into lancamentos_custo (obra_id, data, servico, cc, origem, descricao, valor, ref)
    values (m.obra_id, fim, v_serv, v_cc, 'equipamento', e.codigo || ' · ' || e.descricao || ' (descontos e créditos da medição de locação)', v_adj, 'MED-EQ ' || to_char(m.competencia, 'MM/YYYY'));
  end if;
  perform set_config('app.rpc', '', true);
  return novo;
end $function$;


notify pgrst, 'reload schema';
