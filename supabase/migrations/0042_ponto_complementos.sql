-- EAR · Ponto, complementos: quatro marcações (saída e volta do intervalo), carga por dia da semana, escala 12x36 (vigilância),
-- horário de produtividade da equipe e subtipo dos lançamentos complementares (reembolso, gratificação, desconto)

alter table ponto_dias add column int_saida time, add column int_volta time;
alter table ponto_config add column carga_dias numeric[] check (carga_dias is null or array_length(carga_dias, 1) = 7);   -- dom..sáb; vazio = cargas padrão
alter table equipes add column prod_ini time, add column prod_fim time,
  add column escala text not null default 'normal' check (escala in ('normal','12x36'));
alter table ponto_extras add column subtipo text;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('fn_ponto_calc()', 'lim numeric; tem_he boolean;', 'lim numeric; tem_he boolean; v_escala text;');
-- escala 12x36: jornada de 12 h em qualquer dia, descanso em qualquer dia, domingo e feriado já compensados (CLT, art. 59-A)
select pg_temp._troca('fn_ponto_calc()', '  if new.tipo = ''D'' and not folga and dow <> 6 then',
$t$  select e.escala into v_escala from equipes e where e.id = col.equipe_id; v_escala := coalesce(v_escala, 'normal');
  if v_escala = '12x36' then folga := false; end if;
  if new.tipo = 'D' and not folga and dow <> 6 and v_escala <> '12x36' then$t$);
select pg_temp._troca('fn_ponto_calc()', 'carga := case when folga then 0 when dow = 6 then cfg.carga_sabado else cfg.carga_util end;',
  'carga := case when v_escala = ''12x36'' then 12 when folga then 0 when dow = 6 then coalesce(cfg.carga_dias[7], cfg.carga_sabado) else coalesce(cfg.carga_dias[dow + 1], cfg.carga_util) end;');
-- quatro marcações: com a saída e a volta do intervalo, o intervalo é calculado
select pg_temp._troca('fn_ponto_calc()', '    if new.entrada is null or new.saida is null then raise exception',
$t$    if new.int_saida is not null and new.int_volta is not null then
      new.intervalo_min := (extract(epoch from (new.int_volta - new.int_saida)) / 60)::int + case when new.int_volta < new.int_saida then 1440 else 0 end;
    elsif new.int_saida is not null or new.int_volta is not null then
      raise exception 'Informe a saída e a volta do intervalo, ou deixe as duas em branco.';
    end if;
    if new.entrada is null or new.saida is null then raise exception$t$);
select pg_temp._troca('fn_ponto_calc()', '    new.entrada := null; new.saida := null;', '    new.entrada := null; new.saida := null; new.int_saida := null; new.int_volta := null;');
select pg_temp._troca('fn_ponto_calc()', 'cfg.limite_he_sabado, cfg.limite_he) else cfg.limite_he end, 0);', 'cfg.limite_he_sabado, cfg.limite_he) else cfg.limite_he end, 0);
      if v_escala = ''12x36'' then new.he50_acima := 0; end if;');
