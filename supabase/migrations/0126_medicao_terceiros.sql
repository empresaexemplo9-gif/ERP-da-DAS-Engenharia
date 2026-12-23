-- Funcionalidades necessárias, seção 9: medição de terceiros.
-- Geração por contrato, equipamento e período de fechamento; reunião automática de apontamentos, produção, transportes, abastecimentos, manutenções,
-- requisições, créditos e descontos; documento com resumo e memória de cálculo; assinatura eletrônica do terceiro por link e aprovações da empresa;
-- crédito de requisição na medição de locação (pendência do lote 8). Modelo: aba "Medição" da planilha de apontamentos e indicadores.

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'trecho não encontrado em %: %', p_fn, p_de; end if;
  execute replace(d, p_de, p_para);
end $$;

-- ───────────── 9.1 período da medição e campos da assinatura ─────────────
alter table terc_medicoes
  add column ini date, add column fim date,
  add column token uuid not null default gen_random_uuid(),
  add column link_em timestamptz, add column link_por text, add column visto_em timestamptz, add column memoria jsonb, add column memoria_hash text,
  add column aceite_nome text, add column aceite_doc text, add column aceite_em timestamptz, add column aceite_ip text, add column aceite_hash text,
  add column contestado_em timestamptz, add column contestacao text,
  add column enviado_por text, add column enviado_em timestamptz, add column eng_por text, add column eng_em timestamptz;
alter table terc_medicoes disable trigger user;
update terc_medicoes set ini = competencia, fim = (competencia + interval '1 month - 1 day')::date;
alter table terc_medicoes enable trigger user;
alter table terc_medicoes alter column ini set not null, alter column fim set not null,
  add constraint terc_medicoes_periodo check (ini <= fim and fim - ini <= 92);
create unique index terc_medicoes_token on terc_medicoes (token);
create index ix_terc_medicoes_periodo on terc_medicoes (contrato_id, ini, fim);

create function fn_terc_medicao_periodo() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.ini is null and new.fim is null and new.competencia is not null then new.ini := new.competencia; new.fim := (new.competencia + interval '1 month - 1 day')::date; end if;
    if auth.uid() is not null and not em_rpc() then   -- link e assinatura nunca vêm de fora
      new.token := gen_random_uuid(); new.link_em := null; new.link_por := null; new.visto_em := null; new.memoria := null; new.memoria_hash := null;
      new.aceite_nome := null; new.aceite_doc := null; new.aceite_em := null; new.aceite_ip := null; new.aceite_hash := null; new.contestado_em := null; new.contestacao := null;
      new.enviado_por := null; new.enviado_em := null; new.eng_por := null; new.eng_em := null;
    end if;
  elsif auth.uid() is not null and not em_rpc() and (new.token, new.link_em, new.link_por, new.visto_em, new.memoria, new.memoria_hash, new.aceite_nome, new.aceite_doc, new.aceite_em, new.aceite_ip, new.aceite_hash,
        new.contestado_em, new.contestacao, new.enviado_por, new.enviado_em, new.eng_por, new.eng_em)
      is distinct from (old.token, old.link_em, old.link_por, old.visto_em, old.memoria, old.memoria_hash, old.aceite_nome, old.aceite_doc, old.aceite_em, old.aceite_ip, old.aceite_hash,
        old.contestado_em, old.contestacao, old.enviado_por, old.enviado_em, old.eng_por, old.eng_em) then
    raise exception 'O link e as assinaturas da medição são controlados pelo sistema.';
  end if;
  if new.ini is null or new.fim is null then raise exception 'Informe o início e o fim do período da medição.'; end if;
  if new.fim < new.ini then raise exception 'O fim do período não pode ser antes do início.'; end if;
  if new.fim - new.ini > 92 then raise exception 'O período da medição não pode passar de três meses.'; end if;
  if new.competencia is null then new.competencia := date_trunc('month', new.fim)::date; end if;
  if new.competencia < date_trunc('month', new.ini)::date or new.competencia > date_trunc('month', new.fim)::date then
    raise exception 'A competência (mês em que o custo entra) precisa ser um dos meses do período da medição.'; end if;
  return new;
end $$;
create trigger trg_0periodo before insert or update on terc_medicoes for each row execute function fn_terc_medicao_periodo();

-- impressão digital do que o terceiro assina: período, quantidades, preços, acertos e retenções
create function terc_medicao_hash(p_id uuid) returns text language sql stable security definer set search_path = public as $$
  select encode(sha256(convert_to(concat_ws('|', m.id, m.contrato_id, m.ini, m.fim, m.competencia,
      coalesce((select string_agg(mi.item_id || ':' || trim_scale(mi.quantidade) || ':' || trim_scale(i.preco), ';' order by mi.item_id)
                from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = m.id), '-'),
      coalesce((select string_agg(a.tipo || ':' || trim_scale(a.valor) || ':' || a.descricao, ';' order by a.tipo, a.valor, a.descricao, a.id) from terc_medicao_ajustes a where a.medicao_id = m.id), '-'),
      trim_scale(c.ret_iss_pct), trim_scale(c.ret_inss_pct), trim_scale(c.caucao_pct)), 'UTF8')), 'hex')
  from terc_medicoes m join terc_contratos c on c.id = m.contrato_id where m.id = p_id $$;
revoke all on function terc_medicao_hash(uuid) from public, anon, authenticated;

create function doc_valido(p text) returns boolean language plpgsql immutable set search_path = public as $$
declare d text := regexp_replace(coalesce(p, ''), '\D', '', 'g'); s int; i int; r int; pesos int[];
begin
  if length(d) = 11 then
    if d ~ '^(\d)\1{10}$' then return false; end if;
    s := 0; for i in 1..9 loop s := s + substr(d, i, 1)::int * (11 - i); end loop; r := (s * 10) % 11; if r = 10 then r := 0; end if;
    if r <> substr(d, 10, 1)::int then return false; end if;
    s := 0; for i in 1..10 loop s := s + substr(d, i, 1)::int * (12 - i); end loop; r := (s * 10) % 11; if r = 10 then r := 0; end if;
    return r = substr(d, 11, 1)::int;
  elsif length(d) = 14 then
    if d ~ '^(\d)\1{13}$' then return false; end if;
    pesos := array[5,4,3,2,9,8,7,6,5,4,3,2];
    s := 0; for i in 1..12 loop s := s + substr(d, i, 1)::int * pesos[i]; end loop; r := s % 11; r := case when r < 2 then 0 else 11 - r end;
    if r <> substr(d, 13, 1)::int then return false; end if;
    pesos := array[6,5,4,3,2,9,8,7,6,5,4,3,2];
    s := 0; for i in 1..13 loop s := s + substr(d, i, 1)::int * pesos[i]; end loop; r := s % 11; r := case when r < 2 then 0 else 11 - r end;
    return r = substr(d, 14, 1)::int;
  end if;
  return false;
end $$;
create function doc_mascara(p text) returns text language sql immutable set search_path = public as $$
  select case length(d) when 11 then '***.' || substr(d, 4, 3) || '.' || substr(d, 7, 3) || '-**' when 14 then substr(d, 1, 2) || '.***.***/' || substr(d, 9, 4) || '-**' else null end
  from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') d) x $$;

-- ───────────── 9.2 reunião automática: quantidades sugeridas pelo período da medição ─────────────
create or replace function terc_sugestao(p_medicao uuid) returns table (item_id uuid, quantidade numeric, origem text)
language sql stable security definer set search_path = public as $$
  with m as (select tm.id, tm.obra_id, tm.contrato_id, tm.competencia, tm.ini, tm.fim, c.fornecedor_id, c.inicio c_ini, c.fim c_fim, c.equipamento_id eq,
                    (select e.codigo from equipamentos e where e.id = c.equipamento_id) eq_cod, coalesce(o.estaca_m, 20) est_m,
                    greatest(c.inicio, tm.ini) v_ini, least(coalesce(c.fim, 'infinity'::date), tm.fim) v_fim
             from terc_medicoes tm join terc_contratos c on c.id = tm.contrato_id join obras o on o.id = tm.obra_id where tm.id = p_medicao),
  car as (select coalesce(sum(r.viagens), 0) viagens, coalesce(sum(r.momento), 0) momento, coalesce(sum(r.volume), 0) volume, coalesce(sum(r.dias), 0) dias, coalesce(sum(r.horas), 0) horas
          from m, carreteiros_resumo(m.obra_id, m.ini, m.fim) r where r.fornecedor_id = m.fornecedor_id),
  -- apontamentos do equipamento do contrato: horas pagas = trabalhadas + à disposição da obra; diárias = dias com hora paga
  ap as (select coalesce(sum(a.horas_trab + case when coalesce(a.disposicao, 'obra') = 'obra' then a.horas_disposicao else 0 end), 0) horas,
                count(distinct a.data) filter (where a.horas_trab + case when coalesce(a.disposicao, 'obra') = 'obra' then a.horas_disposicao else 0 end > 0) dias
         from m left join equip_apontamentos a on a.obra_id = m.obra_id and a.equipamento_id = m.eq and a.data between m.ini and m.fim),
  -- entradas por ticket transportadas por este terceiro, contratadas pela obra
  tk as (select count(e.id) n, coalesce(sum(e.quantidade * e.distancia_km), 0) mom
         from m left join entradas_material e on e.obra_id = m.obra_id and e.transporte = 'obra' and e.transportador_id = m.fornecedor_id and e.data between m.ini and m.fim),
  -- produção do período; com equipamento no contrato, só os lançamentos dele ou, sem equipamento no lançamento, os dos dias em que ele foi apontado no serviço
  pr as (select p.servico, p.unidade, p.quantidade,
                coalesce((select sum(abs(t.estaca_fim - t.estaca_ini) * m.est_m * t.largura * t.espessura) from producao_trechos t where t.producao_id = p.id),
                         abs(p.estaca_fim - p.estaca_ini) * m.est_m * p.largura * p.espessura, case when un_norm(p.unidade) = 'm3' then p.quantidade end, 0) vol
         from m join producao p on p.obra_id = m.obra_id and p.data between m.ini and m.fim
         where m.eq is null or p.equipamento_id = m.eq
            or (p.equipamento_id is null and exists (select 1 from equip_apontamentos a where a.equipamento_id = m.eq and a.data = p.data and a.servico = p.servico and a.horas_trab > 0)))
  select i.id,
         round(case i.base when 'viagens' then car.viagens when 'momento' then car.momento when 'volume' then car.volume
               when 'diarias' then case when m.eq is not null and ap.dias > 0 then ap.dias else car.dias end
               when 'horas' then case when m.eq is not null and ap.horas > 0 then ap.horas else car.horas end
               when 'ticket_momento' then tk.mom when 'ticket_viagens' then tk.n
               -- mensal: dentro de um mês, dias de vigência ÷ dias do mês; período que atravessa meses, meses cheios + dias restantes ÷ 30
               when 'mensal' then case when m.v_fim < m.v_ini then 0
                    when date_trunc('month', m.v_ini) = date_trunc('month', m.v_fim) then (m.v_fim - m.v_ini + 1)::numeric / extract(day from (date_trunc('month', m.v_ini) + interval '1 month - 1 day'))
                    else extract(year from age(m.v_fim + 1, m.v_ini)) * 12 + extract(month from age(m.v_fim + 1, m.v_ini)) + extract(day from age(m.v_fim + 1, m.v_ini)) / 30.0 end
               when 'producao_volume' then (select coalesce(sum(pr.vol), 0) from pr where pr.servico = i.servico)
               else (select coalesce(sum(pr.quantidade), 0) from pr where pr.servico = i.servico and lower(coalesce(pr.unidade, '')) = lower(coalesce(i.unidade, ''))) end, 4),
         case when i.base = 'producao' then 'produção do período no serviço ' || i.servico || coalesce(' · equipamento ' || m.eq_cod, '')
              when i.base = 'producao_volume' then 'largura × espessura × extensão da produção do período no serviço ' || i.servico || coalesce(' · equipamento ' || m.eq_cod, '')
              when i.base = 'mensal' then 'dias de vigência do contrato no período'
              when i.base in ('ticket_momento','ticket_viagens') then 'entradas por ticket do período transportadas por este terceiro'
              when i.base = 'horas' and m.eq is not null and ap.horas > 0 then 'horas trabalhadas e à disposição da obra nos apontamentos de ' || m.eq_cod
              when i.base = 'diarias' and m.eq is not null and ap.dias > 0 then 'dias com hora paga nos apontamentos de ' || m.eq_cod
              else 'fichas de viagens conferidas do período' end
  from m join terc_itens i on i.contrato_id = m.contrato_id cross join car cross join tk cross join ap
  where i.base is not null and acesso_obra(m.obra_id) and meu_perfil() in ('diretor','engenheiro','controller')
$$;

-- memória de cálculo: tudo o que a obra registrou para este terceiro no período, num documento só
create function terc_medicao_memoria(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m terc_medicoes; c terc_contratos; f fornecedores; o obras; e equipamentos; j jsonb; v_hash text;
        v_bruto numeric; v_ret numeric; v_cred numeric; v_adi numeric; v_desc numeric;
        j_itens jsonb; j_aj jsonb; j_ap jsonb := '[]'; j_ind jsonb; j_vi jsonb; j_tk jsonb; j_pr jsonb := '[]'; j_ab jsonb := '[]'; j_ma jsonb := '[]'; j_rq jsonb; j_sob jsonb;
begin
  select * into m from terc_medicoes where id = p_id;
  if not found or not acesso_obra(m.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller','financeiro') then raise exception 'Medição não encontrada.'; end if;
  select * into c from terc_contratos where id = m.contrato_id;
  select * into f from fornecedores where id = c.fornecedor_id;
  select * into o from obras where id = m.obra_id;
  if c.equipamento_id is not null then select * into e from equipamentos where id = c.equipamento_id; end if;
  v_hash := terc_medicao_hash(p_id);

  select coalesce(jsonb_agg(jsonb_build_object('descricao', i.descricao, 'unidade', i.unidade, 'preco', i.preco, 'quantidade', mi.quantidade, 'valor', round(mi.quantidade * i.preco, 2),
           'base', i.base, 'servico', i.servico) order by i.descricao, i.id), '[]'), coalesce(sum(round(mi.quantidade * i.preco, 2)), 0)
    into j_itens, v_bruto from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = p_id;
  v_ret := round(v_bruto * (c.ret_iss_pct + c.ret_inss_pct + c.caucao_pct) / 100, 2);
  select coalesce(jsonb_agg(jsonb_build_object('tipo', a.tipo, 'descricao', a.descricao, 'valor', a.valor, 'data', a.data, 'origem', a.origem) order by a.tipo, a.data nulls last, a.em), '[]'),
         coalesce(sum(a.valor) filter (where a.tipo = 'credito'), 0), coalesce(sum(a.valor) filter (where a.tipo = 'adiantamento'), 0), coalesce(sum(a.valor) filter (where a.tipo = 'desconto'), 0)
    into j_aj, v_cred, v_adi, v_desc from terc_medicao_ajustes a where a.medicao_id = p_id;

  if c.equipamento_id is not null then
    select coalesce(jsonb_agg(jsonb_build_object('data', a.data, 'servico', a.servico, 'medidor_ini', a.medidor_ini, 'medidor_fim', a.medidor_fim, 'horas_trab', a.horas_trab,
             'horas_paradas', a.horas_paradas, 'motivo_parada', a.motivo_parada,
             'disp_obra', case when coalesce(a.disposicao, 'obra') = 'obra' then a.horas_disposicao else 0 end, 'disp_prop', case when a.disposicao = 'proprietario' then a.horas_disposicao else 0 end,
             'litros', a.litros, 'obs', a.obs) order by a.data, a.id), '[]')
      into j_ap from equip_apontamentos a where a.obra_id = m.obra_id and a.equipamento_id = c.equipamento_id and a.data between m.ini and m.fim;
    select jsonb_build_object('dias', count(distinct a.data), 'horas_trab', coalesce(sum(a.horas_trab), 0), 'horas_paradas', coalesce(sum(a.horas_paradas), 0),
             'disp_obra', coalesce(sum(a.horas_disposicao) filter (where coalesce(a.disposicao, 'obra') = 'obra'), 0), 'disp_prop', coalesce(sum(a.horas_disposicao) filter (where a.disposicao = 'proprietario'), 0),
             'litros', coalesce(sum(a.litros), 0),
             -- disponibilidade mecânica = horas sem parada ÷ horas totais; utilização = horas trabalhadas ÷ horas disponíveis
             'disponibilidade', round((sum(a.horas_trab + a.horas_disposicao) / nullif(sum(a.horas_trab + a.horas_disposicao + a.horas_paradas), 0)) * 100, 1),
             'utilizacao', round((sum(a.horas_trab) / nullif(sum(a.horas_trab + a.horas_disposicao), 0)) * 100, 1))
      into j_ind from equip_apontamentos a where a.obra_id = m.obra_id and a.equipamento_id = c.equipamento_id and a.data between m.ini and m.fim;
    select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'data', x.data, 'litros', x.litros, 'origem', x.abast_origem, 'preco', x.preco, 'valor', round(x.litros * x.preco, 2),
             'incluido', x.aqui, 'outra', x.outra) order by x.data, x.id), '[]')
      into j_ab from (select a.id, a.data, a.litros, a.abast_origem, comb_preco(m.obra_id, a.comb_insumo_id, a.data) preco,
                             exists (select 1 from terc_medicao_ajustes z where z.medicao_id = p_id and z.origem = 'abastecimento' and z.ref_id = a.id) aqui,
                             exists (select 1 from terc_medicao_ajustes z join terc_medicoes mm on mm.id = z.medicao_id where z.origem = 'abastecimento' and z.ref_id = a.id and mm.id <> p_id and mm.status <> 'cancelada') outra
                      from equip_apontamentos a where a.obra_id = m.obra_id and a.equipamento_id = c.equipamento_id and a.data between m.ini and m.fim and coalesce(a.litros, 0) > 0) x;
    select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'data', a.data, 'horas', a.horas_manutencao, 'descricao', a.manut_descricao,
             'incluido', exists (select 1 from terc_medicao_ajustes z where z.medicao_id = p_id and z.origem = 'manutencao' and z.ref_id = a.id),
             'outra', exists (select 1 from terc_medicao_ajustes z join terc_medicoes mm on mm.id = z.medicao_id where z.origem = 'manutencao' and z.ref_id = a.id and mm.id <> p_id and mm.status <> 'cancelada')) order by a.data, a.id), '[]')
      into j_ma from equip_apontamentos a where a.obra_id = m.obra_id and a.equipamento_id = c.equipamento_id and a.data between m.ini and m.fim and coalesce(a.horas_manutencao, 0) > 0;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('data', d.data, 'placa', r.placa, 'viagens', r.viagens, 'volume', r.volume, 'momento', r.momento, 'horas', r.horas, 'unidade', r.unidade) order by d.data, r.placa), '[]')
    into j_vi from (select distinct x.data from fichas x where x.obra_id = m.obra_id and x.tipo in ('viagens','usina') and x.conferida and x.data between m.ini and m.fim) d,
         lateral carreteiros_resumo(m.obra_id, d.data, d.data) r where r.fornecedor_id = c.fornecedor_id;
  select coalesce(jsonb_agg(jsonb_build_object('data', t.data, 'ticket', t.ticket, 'placa', t.placa, 'insumo', s.descricao, 'unidade', s.unidade, 'quantidade', t.quantidade, 'distancia_km', t.distancia_km,
           'momento', round(t.quantidade * coalesce(t.distancia_km, 0), 2)) order by t.data, t.ticket), '[]')
    into j_tk from entradas_material t left join insumos s on s.id = t.insumo_id
    where t.obra_id = m.obra_id and t.transporte = 'obra' and t.transportador_id = c.fornecedor_id and t.data between m.ini and m.fim;
  if exists (select 1 from terc_itens i where i.contrato_id = c.id and i.base in ('producao','producao_volume')) then
    select coalesce(jsonb_agg(jsonb_build_object('data', x.data, 'servico', x.servico, 'unidade', x.unidade, 'quantidade', x.qtd, 'volume', x.vol) order by x.data, x.servico), '[]')
      into j_pr from (
        select p.data, p.servico, p.unidade, sum(p.quantidade) qtd,
               round(sum(coalesce((select sum(abs(t.estaca_fim - t.estaca_ini) * coalesce(o.estaca_m, 20) * t.largura * t.espessura) from producao_trechos t where t.producao_id = p.id),
                        abs(p.estaca_fim - p.estaca_ini) * coalesce(o.estaca_m, 20) * p.largura * p.espessura, case when un_norm(p.unidade) = 'm3' then p.quantidade end, 0)), 3) vol
        from producao p where p.obra_id = m.obra_id and p.data between m.ini and m.fim
          and p.servico in (select i.servico from terc_itens i where i.contrato_id = c.id and i.base in ('producao','producao_volume'))
          and (c.equipamento_id is null or p.equipamento_id = c.equipamento_id
               or (p.equipamento_id is null and exists (select 1 from equip_apontamentos a where a.equipamento_id = c.equipamento_id and a.data = p.data and a.servico = p.servico and a.horas_trab > 0)))
        group by p.data, p.servico, p.unidade) x;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('numero', q.numero, 'data', q.data, 'tipo', q.tipo, 'descricao', q.descricao, 'valor', q.valor, 'efeito', q.efeito, 'status', q.status,
           'incluida', q.medicao_id = p_id) order by q.data, q.numero), '[]')
    into j_rq from requisicoes q
    where q.obra_id = m.obra_id and q.status in ('aprovada','atendida')
      and (q.contrato_id = c.id or (q.contrato_id is null and q.terceiro_id = c.fornecedor_id) or (c.equipamento_id is not null and q.equipamento_id = c.equipamento_id and q.contrato_id is null))
      and (q.medicao_id = p_id or (q.data between m.ini and m.fim and q.efeito = 'nenhum'));
  select coalesce(jsonb_agg(jsonb_build_object('ini', x.ini, 'fim', x.fim, 'status', x.status) order by x.ini), '[]') into j_sob
    from terc_medicoes x where x.contrato_id = m.contrato_id and x.id <> p_id and x.status <> 'cancelada' and x.ini <= m.fim and x.fim >= m.ini;

  j := jsonb_build_object(
    'cab', jsonb_build_object('id', m.id, 'obra', o.codigo || ' · ' || o.nome, 'empresa', (select x.razao from empresa x limit 1), 'empresa_cnpj', (select x.cnpj from empresa x limit 1),
      'contrato', c.numero, 'objeto', c.objeto, 'forma_pagamento', c.forma_pagamento, 'fornecedor', f.razao, 'cnpj', f.cnpj,
      'equipamento', case when c.equipamento_id is not null then concat_ws(' · ', e.codigo, e.descricao, e.placa) end,
      'ini', m.ini, 'fim', m.fim, 'competencia', m.competencia, 'documento', m.documento, 'vencimento', m.vencimento, 'status', m.status, 'criado_por', m.criado_por, 'criado_em', m.criado_em),
    'itens', j_itens, 'ajustes', j_aj,
    'totais', jsonb_build_object('bruto', v_bruto, 'iss_pct', c.ret_iss_pct, 'inss_pct', c.ret_inss_pct, 'caucao_pct', c.caucao_pct, 'retencoes', v_ret,
      'creditos', v_cred, 'adiantamentos', v_adi, 'descontos', v_desc, 'liquido', v_bruto - v_ret + v_cred - v_adi - v_desc),
    'apontamentos', j_ap, 'indicadores', j_ind, 'viagens', j_vi, 'tickets', j_tk, 'producao', j_pr, 'abastecimentos', j_ab, 'manutencoes', j_ma, 'requisicoes', j_rq, 'sobrepostas', j_sob,
    'anexos', (select count(*) from anexos_doc x where x.tipo = 'terc_medicao' and x.ref_id = p_id) + case when m.anexo_path is not null then 1 else 0 end,
    'hash', v_hash, 'codigo', upper(left(v_hash, 12)),
    'assin', jsonb_build_object('link_em', m.link_em, 'link_por', m.link_por, 'visto_em', m.visto_em,
      'situacao', case when m.link_em is null then 'sem_link' when m.contestado_em is not null then 'contestada' when m.aceite_em is not null and m.aceite_hash = v_hash then 'aceita'
                       when m.aceite_em is not null or m.memoria_hash is distinct from v_hash then 'desatualizada' else 'aguardando' end,
      'aceite_nome', m.aceite_nome, 'aceite_doc', doc_mascara(m.aceite_doc), 'aceite_em', m.aceite_em, 'aceite_ip', m.aceite_ip, 'contestado_em', m.contestado_em, 'contestacao', m.contestacao,
      'enviado_por', m.enviado_por, 'enviado_em', m.enviado_em, 'eng_por', m.eng_por, 'eng_em', m.eng_em, 'aprovado_por', m.aprovado_por, 'aprovado_em', m.aprovado_em));
  return j;
end $$;
revoke all on function terc_medicao_memoria(uuid) from public, anon;
grant execute on function terc_medicao_memoria(uuid) to authenticated;

-- desconto vindo de abastecimento ou manutenção apontados no equipamento do contrato: entra uma vez só
create function terc_medicao_descontar(p_medicao uuid, p_origem text, p_ref uuid, p_valor numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; c terc_contratos; a equip_apontamentos; v_rpc text := current_setting('app.rpc', true); v_preco numeric; v_valor numeric; v_desc text; v_id uuid;
begin
  select * into m from terc_medicoes where id = p_medicao for update;
  if not found or not acesso_obra(m.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Medição não encontrada.'; end if;
  if m.status not in ('rascunho','devolvida') then raise exception 'Medição enviada não pode ser alterada.'; end if;
  if p_origem not in ('abastecimento','manutencao') then raise exception 'Origem inválida.'; end if;
  select * into c from terc_contratos where id = m.contrato_id;
  select * into a from equip_apontamentos where id = p_ref and obra_id = m.obra_id and equipamento_id = c.equipamento_id and data <= m.fim;
  if not found then raise exception 'Apontamento não encontrado no equipamento deste contrato.'; end if;
  if exists (select 1 from terc_medicao_ajustes z join terc_medicoes mm on mm.id = z.medicao_id where z.origem = p_origem and z.ref_id = p_ref and mm.status <> 'cancelada') then
    raise exception 'Este lançamento já foi descontado numa medição.'; end if;
  if p_origem = 'abastecimento' then
    if coalesce(a.litros, 0) <= 0 then raise exception 'Este apontamento não tem abastecimento.'; end if;
    v_preco := comb_preco(m.obra_id, a.comb_insumo_id, a.data);
    v_valor := coalesce(p_valor, round(a.litros * v_preco, 2));
    if v_valor is null then raise exception 'Não há compra de combustível nos 90 dias anteriores para dar o preço do litro. Informe o valor do desconto.'; end if;
    v_desc := 'Diesel fornecido pela obra em ' || to_char(a.data, 'DD/MM') || ': ' || trim_scale(a.litros) || ' L'
              || case when p_valor is null then ' × R$ ' || translate(to_char(v_preco, 'FM999,990.0000'), ',.', '.,') else '' end;
  else
    if coalesce(a.horas_manutencao, 0) <= 0 then raise exception 'Este apontamento não tem manutenção.'; end if;
    v_valor := p_valor;
    v_desc := 'Manutenção feita pela obra em ' || to_char(a.data, 'DD/MM') || coalesce(': ' || nullif(trim(a.manut_descricao), ''), '') || ' (' || trim_scale(a.horas_manutencao) || ' h)';
  end if;
  if v_valor is null or v_valor <= 0 then raise exception 'Informe um valor maior que zero.'; end if;
  perform set_config('app.rpc', '1', true);
  insert into terc_medicao_ajustes (medicao_id, tipo, descricao, valor, data, origem, ref_id) values (p_medicao, 'desconto', v_desc, round(v_valor, 2), a.data, p_origem, p_ref) returning id into v_id;
  perform set_config('app.rpc', coalesce(v_rpc, ''), true);
  return v_id;
end $$;
revoke all on function terc_medicao_descontar(uuid, text, uuid, numeric) from public, anon;
grant execute on function terc_medicao_descontar(uuid, text, uuid, numeric) to authenticated;

-- reúne de novo: requisições aprovadas e, se a regra da obra mandar, o diesel fornecido ao equipamento do contrato
create function terc_medicao_reunir(p_medicao uuid) returns int language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; c terc_contratos; n int := 0; r record;
begin
  select * into m from terc_medicoes where id = p_medicao;
  if not found or not acesso_obra(m.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Medição não encontrada.'; end if;
  if m.status not in ('rascunho','devolvida') then return 0; end if;
  n := coalesce(req_sincronizar_medicao(p_medicao), 0);
  select * into c from terc_contratos where id = m.contrato_id;
  if c.equipamento_id is not null and regra_b('medicao_diesel_desconta', false, m.obra_id) then
    for r in select a.id from equip_apontamentos a
             where a.obra_id = m.obra_id and a.equipamento_id = c.equipamento_id and a.data between m.ini and m.fim and coalesce(a.litros, 0) > 0
               and comb_preco(m.obra_id, a.comb_insumo_id, a.data) is not null
               and not exists (select 1 from terc_medicao_ajustes z join terc_medicoes mm on mm.id = z.medicao_id where z.origem = 'abastecimento' and z.ref_id = a.id and mm.status <> 'cancelada')
             order by a.data, a.id
    loop perform terc_medicao_descontar(p_medicao, 'abastecimento', r.id, null); n := n + 1; end loop;
  end if;
  return n;
end $$;
revoke all on function terc_medicao_reunir(uuid) from public, anon;
grant execute on function terc_medicao_reunir(uuid) to authenticated;

-- nova medição por contrato ou por equipamento, com período livre; já nasce com as quantidades reunidas
create function terc_medicao_nova(p_obra uuid, p_contrato uuid, p_equipamento uuid, p_ini date, p_fim date, p_competencia date default null, p_documento text default null, p_vencimento date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare c terc_contratos; v_id uuid; n int;
begin
  if not acesso_obra(p_obra) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Seu perfil não cria medição de terceiro.'; end if;
  if p_ini is null or p_fim is null then raise exception 'Informe o início e o fim do período da medição.'; end if;
  if p_contrato is not null then
    select * into c from terc_contratos where id = p_contrato and obra_id = p_obra;
    if not found then raise exception 'Contrato não encontrado nesta obra.'; end if;
  elsif p_equipamento is not null then
    select count(*) into n from terc_contratos x where x.obra_id = p_obra and x.equipamento_id = p_equipamento and x.status = 'aprovado' and x.inicio <= p_fim and (x.fim is null or x.fim >= p_ini);
    if n = 0 then raise exception 'Este equipamento não tem contrato de terceiro aprovado nesta obra no período. Equipamento alugado sem contrato de terceiro é medido em Equipamentos, na medição de locação.'; end if;
    if n > 1 then raise exception 'Há mais de um contrato aprovado para este equipamento no período. Escolha o contrato.'; end if;
    select * into c from terc_contratos x where x.obra_id = p_obra and x.equipamento_id = p_equipamento and x.status = 'aprovado' and x.inicio <= p_fim and (x.fim is null or x.fim >= p_ini);
  else raise exception 'Escolha o contrato ou o equipamento.'; end if;
  if c.status <> 'aprovado' then raise exception 'O contrato precisa estar aprovado pelo diretor (e não encerrado).'; end if;
  if p_fim < c.inicio or (c.fim is not null and p_ini > c.fim) then raise exception 'O período está fora da vigência do contrato.'; end if;
  if regra_b('medicao_bloqueia_sobreposicao', false, p_obra)
     and exists (select 1 from terc_medicoes x where x.contrato_id = c.id and x.status <> 'cancelada' and x.ini <= p_fim and x.fim >= p_ini) then
    raise exception 'Já existe medição deste contrato com dias dentro deste período. Ajuste as datas ou cancele a outra medição.'; end if;
  insert into terc_medicoes (contrato_id, obra_id, competencia, ini, fim, documento, vencimento)
  values (c.id, p_obra, coalesce(date_trunc('month', p_competencia)::date, date_trunc('month', p_fim)::date), p_ini, p_fim, nullif(trim(p_documento), ''), p_vencimento) returning id into v_id;
  if regra_b('medicao_preenche_sozinha', true, p_obra) then
    insert into terc_medicao_itens (medicao_id, item_id, quantidade) select v_id, s.item_id, s.quantidade from terc_sugestao(v_id) s where s.quantidade > 0;
  end if;
  perform terc_medicao_reunir(v_id);
  return v_id;
end $$;
revoke all on function terc_medicao_nova(uuid, uuid, uuid, date, date, date, text, date) from public, anon;
grant execute on function terc_medicao_nova(uuid, uuid, uuid, date, date, date, text, date) to authenticated;

-- ───────────── 9.4 assinatura eletrônica do terceiro por link ─────────────
create function terc_medicao_link(p_id uuid, p_acao text default 'gerar') returns jsonb language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; j jsonb; v_rpc text := current_setting('app.rpc', true);
begin
  select * into m from terc_medicoes where id = p_id for update;
  if not found or not acesso_obra(m.obra_id) or meu_perfil() not in ('diretor','engenheiro','controller') then raise exception 'Medição não encontrada.'; end if;
  if m.status not in ('rascunho','devolvida') then raise exception 'O link de assinatura só pode ser gerado ou cancelado antes de enviar a medição para aprovação.'; end if;
  if p_acao = 'cancelar' then
    perform set_config('app.rpc', '1', true);
    update terc_medicoes set token = gen_random_uuid(), link_em = null, link_por = null, visto_em = null, memoria = null, memoria_hash = null,
      aceite_nome = null, aceite_doc = null, aceite_em = null, aceite_ip = null, aceite_hash = null, contestado_em = null, contestacao = null where id = p_id;
    perform set_config('app.rpc', coalesce(v_rpc, ''), true);
    return jsonb_build_object('token', null);
  elsif p_acao <> 'gerar' then raise exception 'Ação inválida.'; end if;
  j := terc_medicao_memoria(p_id);
  if (j #>> '{totais,bruto}')::numeric <= 0 then raise exception 'Salve a quantidade de ao menos um item antes de gerar o link para o terceiro.'; end if;
  if (j #>> '{totais,liquido}')::numeric < 0 then raise exception 'Os adiantamentos e descontos passam do valor a pagar. Deixe a diferença para a próxima medição antes de enviar ao terceiro.'; end if;
  perform set_config('app.rpc', '1', true);
  update terc_medicoes set memoria = j - 'assin', memoria_hash = j ->> 'hash', link_em = now(), link_por = meu_nome(), visto_em = null,
    aceite_nome = null, aceite_doc = null, aceite_em = null, aceite_ip = null, aceite_hash = null, contestado_em = null, contestacao = null where id = p_id;
  perform set_config('app.rpc', coalesce(v_rpc, ''), true);
  return jsonb_build_object('token', m.token);
end $$;
revoke all on function terc_medicao_link(uuid, text) from public, anon;
grant execute on function terc_medicao_link(uuid, text) to authenticated;

-- página pública do terceiro: só quem tem o link vê, e vê a versão que a obra enviou
create function terc_medicao_publica(p_token uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; v_atual boolean;
begin
  select * into m from terc_medicoes where token = p_token and link_em is not null and memoria is not null and status <> 'cancelada';
  if not found then return null; end if;
  if m.visto_em is null then perform set_config('app.rpc', '1', true); update terc_medicoes set visto_em = now() where id = m.id; perform set_config('app.rpc', '', true); end if;
  v_atual := m.memoria_hash = terc_medicao_hash(m.id);
  return m.memoria || jsonb_build_object('assin', jsonb_build_object(
    'situacao', case when m.contestado_em is not null then 'contestada' when m.aceite_em is not null and m.aceite_hash = m.memoria_hash and v_atual then 'aceita' when not v_atual then 'desatualizada' else 'aguardando' end,
    'link_em', m.link_em, 'aceite_nome', m.aceite_nome, 'aceite_doc', doc_mascara(m.aceite_doc), 'aceite_em', m.aceite_em, 'contestado_em', m.contestado_em, 'contestacao', m.contestacao,
    'andamento', case m.status when 'aprovada' then 'aprovada' when 'aguardando_engenheiro' then 'em_aprovacao' when 'aguardando_diretor' then 'em_aprovacao' else 'aberta' end,
    'eng_por', m.eng_por, 'eng_em', m.eng_em, 'aprovado_por', m.aprovado_por, 'aprovado_em', m.aprovado_em));
end $$;

create function terc_medicao_assinar(p_token uuid, p_aceito boolean, p_nome text, p_doc text, p_comentario text default null) returns text
language plpgsql security definer set search_path = public as $$
declare m terc_medicoes; v_ip text; v_doc text := regexp_replace(coalesce(p_doc, ''), '\D', '', 'g'); v_forn text;
begin
  select * into m from terc_medicoes where token = p_token and link_em is not null and memoria is not null and status <> 'cancelada' for update;
  if not found then raise exception 'Link inválido. Peça um novo link à obra.'; end if;
  if m.status = 'aprovada' then raise exception 'Esta medição já foi aprovada e encerrada.'; end if;
  if m.aceite_em is not null or m.contestado_em is not null then raise exception 'Esta medição já foi respondida. Para mudar a resposta, peça um novo envio à obra.'; end if;
  if m.memoria_hash is distinct from terc_medicao_hash(m.id) then raise exception 'A obra alterou esta medição depois do envio. Aguarde o novo aviso para conferir a versão atual.'; end if;
  if length(trim(coalesce(p_nome, ''))) < 5 or position(' ' in trim(p_nome)) = 0 then raise exception 'Informe o nome completo de quem assina.'; end if;
  if not doc_valido(v_doc) then raise exception 'Informe um CPF ou CNPJ válido.'; end if;
  if not coalesce(p_aceito, false) and length(trim(coalesce(p_comentario, ''))) < 5 then raise exception 'Explique o que está em desacordo.'; end if;
  begin v_ip := nullif(trim(split_part(nullif(current_setting('request.headers', true), '')::json ->> 'x-forwarded-for', ',', 1)), ''); exception when others then v_ip := null; end;
  select f.razao into v_forn from terc_contratos c join fornecedores f on f.id = c.fornecedor_id where c.id = m.contrato_id;
  perform set_config('app.rpc', '1', true);
  if p_aceito then
    update terc_medicoes set aceite_nome = trim(p_nome), aceite_doc = v_doc, aceite_em = now(), aceite_ip = v_ip, aceite_hash = m.memoria_hash where id = m.id;
    perform notificar('controller', null, m.obra_id, 'Medição assinada pelo terceiro', v_forn || ' assinou a medição de ' || to_char(m.ini, 'DD/MM') || ' a ' || to_char(m.fim, 'DD/MM/YYYY') || '. Já pode seguir para aprovação.', 'terceiros');
  else
    update terc_medicoes set contestado_em = now(), contestacao = trim(p_nome) || ' (' || doc_mascara(v_doc) || '): ' || trim(p_comentario), aceite_ip = v_ip where id = m.id;
    perform notificar('controller', null, m.obra_id, 'Medição contestada pelo terceiro', v_forn || ' contestou a medição de ' || to_char(m.ini, 'DD/MM') || ' a ' || to_char(m.fim, 'DD/MM/YYYY') || ': ' || trim(p_comentario), 'terceiros');
    perform notificar('engenheiro', null, m.obra_id, 'Medição contestada pelo terceiro', v_forn || ' contestou a medição de ' || to_char(m.ini, 'DD/MM') || ' a ' || to_char(m.fim, 'DD/MM/YYYY') || ': ' || trim(p_comentario), 'terceiros');
  end if;
  perform set_config('app.rpc', '', true);
  return case when p_aceito then 'aceita' else 'contestada' end;
end $$;
revoke all on function terc_medicao_publica(uuid), terc_medicao_assinar(uuid, boolean, text, text, text) from public;
grant execute on function terc_medicao_publica(uuid), terc_medicao_assinar(uuid, boolean, text, text, text) to anon, authenticated;   -- o terceiro não tem login

-- envio para aprovação: a assinatura digital vale como documento do terceiro; contestação e assinatura vencida travam
select pg_temp._troca('terc_medicao_transicao(uuid, text, text)'::regprocedure,
  $a$    if m.anexo_path is null then raise exception 'Anexe o documento do terceiro (medição assinada, NF ou recibo) antes de enviar.'; end if;$a$,
  $b$    if m.contestado_em is not null then raise exception 'O terceiro contestou esta medição pelo link. Revise e gere o link de novo, ou cancele o link, antes de enviar.'; end if;
    if m.aceite_em is not null and m.aceite_hash is distinct from terc_medicao_hash(p_id) then
      raise exception 'A medição mudou depois da assinatura do terceiro. Gere o link de novo para ele assinar a versão atual, ou cancele o link.'; end if;
    if regra_b('medicao_exige_assinatura', false, m.obra_id) and m.aceite_em is null then
      raise exception 'Esta obra exige a assinatura digital do terceiro: gere o link e aguarde a assinatura antes de enviar para aprovação.'; end if;
    if m.anexo_path is null and m.aceite_em is null then raise exception 'Anexe o documento do terceiro (medição assinada, NF ou recibo) ou colha a assinatura digital dele pelo link antes de enviar.'; end if;
    if regra_b('medicao_bloqueia_sobreposicao', false, m.obra_id)
       and exists (select 1 from terc_medicoes o2 where o2.contrato_id = m.contrato_id and o2.id <> p_id and o2.status <> 'cancelada' and o2.ini <= m.fim and o2.fim >= m.ini) then
      raise exception 'Há outra medição deste contrato com dias dentro deste período. Ajuste as datas ou cancele a outra medição.'; end if;$b$);
select pg_temp._troca('terc_medicao_transicao(uuid, text, text)'::regprocedure,
  $a$  elsif p_acao = 'aprovar' and m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := 'aguardando_diretor';$a$,
  $b$  elsif p_acao = 'aprovar' and m.contestado_em is not null then raise exception 'O terceiro contestou esta medição pelo link. Devolva para revisão.';
  elsif p_acao = 'aprovar' and m.status = 'aguardando_engenheiro' and p in ('engenheiro','diretor') then novo := 'aguardando_diretor';$b$);
select pg_temp._troca('terc_medicao_transicao(uuid, text, text)'::regprocedure,
  $a$    aprovado_por = case when novo = 'aprovada' then meu_nome() else aprovado_por end,$a$,
  $b$    enviado_por = case when novo = 'aguardando_engenheiro' then meu_nome() else enviado_por end, enviado_em = case when novo = 'aguardando_engenheiro' then now() else enviado_em end,
    eng_por = case when novo = 'aguardando_diretor' then meu_nome() else eng_por end, eng_em = case when novo = 'aguardando_diretor' then now() else eng_em end,
    aprovado_por = case when novo = 'aprovada' then meu_nome() else aprovado_por end,$b$);

-- ───────────── pendência do lote 8: crédito de requisição na medição de locação ─────────────
alter table equip_medicoes add column creditos numeric not null default 0 check (creditos >= 0);
alter table equip_medicoes drop column valor_final;
alter table equip_medicoes add column valor_final numeric generated always as (bruto - desc_proporcional - desc_paradas - desc_outros + creditos) stored;

create or replace function fn_equip_med_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or em_rpc() then return new; end if;
  if old.status not in ('rascunho','devolvida') then raise exception 'Medição de locação enviada não pode ser alterada.'; end if;
  if new.status is distinct from old.status or new.bruto <> old.bruto or new.desc_proporcional <> old.desc_proporcional or new.dias_obra <> old.dias_obra
     or new.equipamento_id <> old.equipamento_id or new.competencia <> old.competencia or new.obra_id <> old.obra_id or new.creditos <> old.creditos then
    raise exception 'Só os descontos, a observação e o documento do locador podem ser alterados; o restante vem dos apontamentos e das requisições.'; end if;
  if new.desc_paradas + new.desc_outros > 0 and coalesce(trim(new.obs), '') = '' then raise exception 'Explique o desconto na observação.'; end if;
  if new.bruto - new.desc_proporcional - new.desc_paradas - new.desc_outros + new.creditos < 0 then raise exception 'Os descontos passam do valor da medição.'; end if;
  return new;
end $$;

create or replace function req_sincronizar_locacao(p_medicao uuid) returns int language plpgsql security definer set search_path = public as $$
declare m equip_medicoes; n int := 0; r requisicoes; v_rpc text := current_setting('app.rpc', true); v_livre numeric;
begin
  select * into m from equip_medicoes where id = p_medicao for update;
  if not found or m.status not in ('rascunho','devolvida') then return 0; end if;
  v_livre := m.bruto - m.desc_proporcional - m.desc_paradas - m.desc_outros + m.creditos;
  perform set_config('app.rpc', '1', true);
  for r in select q.* from requisicoes q
           where q.obra_id = m.obra_id and q.equipamento_id = m.equipamento_id and q.contrato_id is null and q.status in ('aprovada','atendida') and q.efeito in ('desconta','soma')
             and q.medicao_id is null and q.data <= m.fim
             and (q.equip_medicao_id is null or exists (select 1 from equip_medicoes x where x.id = q.equip_medicao_id and x.status = 'cancelada'))
           order by (q.efeito = 'soma') desc, q.data, q.numero for update   -- créditos primeiro: abrem espaço para os descontos
  loop
    if r.efeito = 'soma' then
      update equip_medicoes set creditos = creditos + r.valor, obs = concat_ws(E'\n', nullif(trim(obs), ''), req_linha_locacao(r)) where id = p_medicao;
      v_livre := v_livre + r.valor;
    else
      continue when r.valor > v_livre;   -- não cabe no valor desta medição: fica para a seguinte
      update equip_medicoes set desc_outros = desc_outros + r.valor, obs = concat_ws(E'\n', nullif(trim(obs), ''), req_linha_locacao(r)) where id = p_medicao;
      v_livre := v_livre - r.valor;
    end if;
    update requisicoes set equip_medicao_id = p_medicao where id = r.id;
    n := n + 1;
  end loop;
  perform set_config('app.rpc', coalesce(v_rpc, ''), true);
  return n;
end $$;
revoke all on function req_sincronizar_locacao(uuid) from public, anon, authenticated;

select pg_temp._troca('requisicao_transicao(uuid, text, text, jsonb)'::regprocedure,
  $a$update equip_medicoes set desc_outros = greatest(desc_outros - r.valor, 0), obs =$a$,
  $b$if r.efeito = 'soma' and exists (select 1 from equip_medicoes x where x.id = r.equip_medicao_id and x.valor_final - r.valor < 0) then
          raise exception 'Sem este crédito os descontos passam do valor da medição de locação. Reduza antes os descontos da medição.'; end if;
        update equip_medicoes set desc_outros = case when r.efeito = 'soma' then desc_outros else greatest(desc_outros - r.valor, 0) end,
          creditos = case when r.efeito = 'soma' then greatest(creditos - r.valor, 0) else creditos end, obs =$b$);

-- requisições acompanham o período da medição (antes, o mês da competência): com período livre, a requisição feita depois do fim fica para a medição seguinte
select pg_temp._troca('req_sincronizar_medicao(uuid)'::regprocedure, $a$fim := (m.competencia + interval '1 month - 1 day')::date;$a$, $b$fim := m.fim;$b$);
select pg_temp._troca('fn_ajuste_req()'::regprocedure, $a$(select (m.competencia + interval '1 month - 1 day')::date from terc_medicoes m where m.id = old.medicao_id)$a$, $b$(select m.fim from terc_medicoes m where m.id = old.medicao_id)$b$);
select pg_temp._troca('requisicao_transicao(uuid, text, text, jsonb)'::regprocedure,
  $a$(m.competencia + interval '1 month - 1 day')::date >= r.data order by m.competencia limit 1;$a$, $b$m.fim >= r.data order by m.fim limit 1;$b$);
-- crédito aprovado com medição de locação em aberto entra na hora, como o desconto
select pg_temp._troca('requisicao_transicao(uuid, text, text, jsonb)'::regprocedure,
  $a$if mm is null and v_ef = 'desconta' and r.contrato_id is null and r.equipamento_id is not null then$a$, $b$if mm is null and r.contrato_id is null and r.equipamento_id is not null then$b$);

-- custo da locação: desconto manual reduz o custo, crédito soma; adiantamento de requisição abate só o valor a pagar (a compra não é custo da obra)
select pg_temp._troca('equip_medicao_transicao(uuid, text, text)'::regprocedure, $a$v_serv text; v_cc text;$a$, $b$v_serv text; v_cc text; v_adj numeric;$b$);
select pg_temp._troca('equip_medicao_transicao(uuid, text, text)'::regprocedure,
  $a$  if novo = 'aprovada' and m.valor_final <> m.bruto then$a$,
  $b$  v_adj := m.valor_final - m.bruto + coalesce((select sum(q.valor) from requisicoes q where q.equip_medicao_id = p_id and q.efeito = 'desconta' and q.status in ('aprovada','atendida')), 0);
  if novo = 'aprovada' and v_adj <> 0 then$b$);
select pg_temp._troca('equip_medicao_transicao(uuid, text, text)'::regprocedure,
  $a$e.codigo || ' · ' || e.descricao || ' (descontos da medição de locação)', m.valor_final - m.bruto,$a$,
  $b$e.codigo || ' · ' || e.descricao || ' (descontos e créditos da medição de locação)', v_adj,$b$);
select pg_temp._troca('equip_medicao_transicao(uuid, text, text)'::regprocedure,
  $a$      order by l.valor desc limit 1;$a$,
  $b$      order by l.valor desc limit 1;
    v_serv := coalesce(v_serv, e.servico); v_cc := coalesce(v_cc, e.cc);   -- sem custo fechado no mês, vale o serviço do cadastro do equipamento$b$);

-- conta a pagar da locação = custo lançado − adiantamentos de requisição já pagos ao fornecedor (fecha com o valor final da medição)
select pg_temp._troca('fin_titulos(uuid)'::regprocedure,
  $a$group by l.obra_id, l.data, e.codigo, e.descricao, f.razao, e.locador$a$, $b$group by l.obra_id, l.data, e.id, e.codigo, e.descricao, f.razao, e.locador$b$);
select pg_temp._troca('fin_titulos(uuid)'::regprocedure,
  $a$max(l.ref), l.data + coalesce(max(f.prazo_dias), 30), sum(l.valor), 'aberto', null$a$,
  $b$max(l.ref), l.data + coalesce(max(f.prazo_dias), 30),
           sum(l.valor) - coalesce((select sum(q.valor) from requisicoes q join equip_medicoes em on em.id = q.equip_medicao_id
                                    where em.obra_id = l.obra_id and em.equipamento_id = e.id and em.competencia = date_trunc('month', l.data)::date and em.status = 'aprovada'
                                      and q.efeito = 'desconta' and q.status in ('aprovada','atendida')), 0), 'aberto', null$b$);

-- ───────────── lista única das medições do período: terceiros e locação ─────────────
create function terc_medicoes_lista(p_obra uuid, p_ini date, p_fim date)
returns table (tipo text, id uuid, contrato_id uuid, contrato text, fornecedor text, equipamento text, ini date, fim date, competencia date, documento text,
               bruto numeric, retencoes numeric, creditos numeric, abatimentos numeric, liquido numeric, status text, assinatura text, aceite_nome text, aceite_em timestamptz,
               sobreposta boolean, anexos int, token uuid, horas numeric, horas_paradas numeric)
language sql stable security definer set search_path = public as $$
  with t as (
    select m.*, c.numero, c.objeto, c.fornecedor_id, c.equipamento_id eq, c.ret_iss_pct + c.ret_inss_pct + c.caucao_pct ret_pct, terc_medicao_hash(m.id) h,
           coalesce((select sum(round(mi.quantidade * i.preco, 2)) from terc_medicao_itens mi join terc_itens i on i.id = mi.item_id where mi.medicao_id = m.id), 0) vb,
           coalesce((select sum(a.valor) filter (where a.tipo = 'credito') from terc_medicao_ajustes a where a.medicao_id = m.id), 0) vc,
           coalesce((select sum(a.valor) filter (where a.tipo <> 'credito') from terc_medicao_ajustes a where a.medicao_id = m.id), 0) va
    from terc_medicoes m join terc_contratos c on c.id = m.contrato_id
    where m.obra_id = p_obra and m.status <> 'cancelada' and m.ini <= p_fim and m.fim >= p_ini)
  select 'terceiro', t.id, t.contrato_id, concat_ws(' · ', t.numero, t.objeto), f.razao, (select e.codigo || ' · ' || e.descricao from equipamentos e where e.id = t.eq),
         t.ini, t.fim, t.competencia, t.documento, t.vb, round(t.vb * t.ret_pct / 100, 2), t.vc, t.va, t.vb - round(t.vb * t.ret_pct / 100, 2) + t.vc - t.va, t.status,
         case when t.link_em is null then 'sem_link' when t.contestado_em is not null then 'contestada' when t.aceite_em is not null and t.aceite_hash = t.h then 'aceita'
              when t.aceite_em is not null or t.memoria_hash is distinct from t.h then 'desatualizada' else 'aguardando' end,
         t.aceite_nome, t.aceite_em,
         exists (select 1 from terc_medicoes x where x.contrato_id = t.contrato_id and x.id <> t.id and x.status <> 'cancelada' and x.ini <= t.fim and x.fim >= t.ini),
         (select count(*)::int from anexos_doc x where x.tipo = 'terc_medicao' and x.ref_id = t.id) + case when t.anexo_path is not null then 1 else 0 end,
         case when meu_perfil() in ('diretor','engenheiro','controller') and t.link_em is not null then t.token end,
         (select sum(a.horas_trab) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = t.eq and a.data between t.ini and t.fim),
         (select sum(a.horas_paradas) from equip_apontamentos a where a.obra_id = p_obra and a.equipamento_id = t.eq and a.data between t.ini and t.fim)
  from t join fornecedores f on f.id = t.fornecedor_id
  where acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  union all
  select 'locacao', m.id, null, 'Locação' || coalesce(' · contrato ' || e.contrato_numero, ''), coalesce((select f.razao from fornecedores f where f.id = e.locador_id), e.locador), e.codigo || ' · ' || e.descricao,
         m.ini, m.fim, m.competencia, m.documento, m.bruto, 0, m.creditos, m.desc_proporcional + m.desc_paradas + m.desc_outros, m.valor_final, m.status,
         'nao_se_aplica', null, null, false, case when m.anexo_path is not null then 1 else 0 end, null, m.horas, m.horas_paradas
  from equip_medicoes m join equipamentos e on e.id = m.equipamento_id
  where m.obra_id = p_obra and m.status <> 'cancelada' and m.ini <= p_fim and m.fim >= p_ini
    and acesso_obra(p_obra) and meu_perfil() in ('diretor','engenheiro','controller','financeiro')
  order by 7, 5, 6
$$;
revoke all on function terc_medicoes_lista(uuid, date, date) from public, anon;
grant execute on function terc_medicoes_lista(uuid, date, date) to authenticated;

-- ───────────── notas, boletins e fotos da medição: vários anexos ─────────────
alter table anexos_doc drop constraint anexos_doc_tipo_check;
alter table anexos_doc add constraint anexos_doc_tipo_check check (tipo in ('medicao','planejamento','projecao','producao','terc_contrato','equip_contrato','obra_contrato','entrada_ticket','abastecimento','requisicao','terc_medicao'));
drop policy ins on anexos_doc;
create policy ins on anexos_doc for insert to authenticated with check (
  acesso_obra(obra_id) and (eh('diretor','engenheiro','controller') or (eh('financeiro') and tipo = 'medicao') or (eh('adm_equip') and tipo in ('equip_contrato','abastecimento')) or (eh('adm','adm_equip') and tipo in ('entrada_ticket','requisicao'))) and
  case tipo when 'medicao' then exists (select 1 from medicoes m where m.id = ref_id and m.obra_id = anexos_doc.obra_id)
            when 'projecao' then exists (select 1 from projecoes p where p.id = ref_id and p.obra_id = anexos_doc.obra_id)
            when 'producao' then ref_id = obra_id
            when 'obra_contrato' then ref_id = obra_id
            when 'terc_contrato' then exists (select 1 from terc_contratos c where c.id = ref_id and c.obra_id = anexos_doc.obra_id)
            when 'equip_contrato' then exists (select 1 from equipamentos e where e.id = ref_id and e.obra_id = anexos_doc.obra_id)
            when 'entrada_ticket' then exists (select 1 from entradas_material t where t.id = ref_id and t.obra_id = anexos_doc.obra_id)
            when 'abastecimento' then exists (select 1 from equip_apontamentos a where a.id = ref_id and a.obra_id = anexos_doc.obra_id)
            when 'requisicao' then exists (select 1 from requisicoes r where r.id = ref_id and r.obra_id = anexos_doc.obra_id)
            when 'terc_medicao' then exists (select 1 from terc_medicoes t where t.id = ref_id and t.obra_id = anexos_doc.obra_id)
            else exists (select 1 from planejamentos p where p.id = ref_id and p.obra_id = anexos_doc.obra_id) end);
