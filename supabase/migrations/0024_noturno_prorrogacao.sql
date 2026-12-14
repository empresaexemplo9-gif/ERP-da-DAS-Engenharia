-- ERP DAS Engenharia · Ponto: prorrogação do horário noturno
-- CLT, art. 73, § 5º e Súmula 60, II, do TST: quem cumpre a jornada no período noturno e continua trabalhando depois
-- do fim dele recebe o adicional noturno também sobre as horas prorrogadas.
--   'integral' (padrão): vale para quem trabalhou a janela noturna inteira (entrou até o início dela e passou do fim);
--   'mista': vale para qualquer turno com hora noturna que passe do fim da janela (jornada mista; confirme com o jurídico);
--   'nao': a obra não paga adicional sobre a prorrogação.

alter table ponto_config add column noturno_prorroga text not null default 'integral' check (noturno_prorroga in ('nao','integral','mista'));
alter table ponto_dias add column h_not_prorr numeric not null default 0;   -- parte de h_noturnas que é prorrogação (informativo)

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;

select pg_temp._troca('fn_ponto_calc()', 'new.banco_h := 0; new.h_noturnas := 0;', 'new.banco_h := 0; new.h_noturnas := 0; new.h_not_prorr := 0;');
select pg_temp._troca('fn_ponto_calc()', '            from generate_series(-1, 1) k) n);
    if not tem_he then he := 0; end if;',
$t$            from generate_series(-1, 1) k) n);
    if cfg.noturno_prorroga <> 'nao' and new.h_noturnas > 0 then   -- horas depois do fim da janela, para quem veio trabalhando dentro dela
      new.h_not_prorr := (select round((coalesce(sum(t.b - n.b), 0) / 60)::numeric, 2)
        from (select extract(epoch from new.entrada) / 60 a, extract(epoch from new.saida) / 60 + case when new.saida < new.entrada then 1440 else 0 end b) t,
             (select extract(epoch from cfg.noturno_ini) / 60 + k * 1440 a,
                     extract(epoch from cfg.noturno_ini) / 60 + k * 1440 + mod((extract(epoch from cfg.noturno_fim - cfg.noturno_ini) / 60)::int + 1440, 1440) b
              from generate_series(-1, 1) k) n
        where t.a < n.b and t.b > n.b and (cfg.noturno_prorroga = 'mista' or t.a <= n.a));
      new.h_not_prorr := greatest(least(new.h_not_prorr, new.horas_trab - new.h_noturnas), 0);
      new.h_noturnas := new.h_noturnas + new.h_not_prorr;
    end if;
    if not tem_he then he := 0; end if;$t$);

-- dias já lançados que tocam a janela noturna: recalcula
update ponto_dias set tipo = tipo where tipo in ('T','DT') and h_noturnas > 0;
