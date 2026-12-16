-- EAR · DGP pago na próxima folha (em vez de pagamento avulso) e folha de ponto em papel fotografada e conferida

alter table dgp add column forma text not null default 'avulso' check (forma in ('avulso','proxima_folha')), add column folha_competencia date;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('dgp_transicao(uuid, text, text)', 'col colaboradores; fim date; enc numeric := 0;', 'col colaboradores; fim date; enc numeric := 0; v_comp date; k int;');
-- na próxima folha: o valor entra como lançamento complementar do primeiro período de ponto ainda aberto; o custo e os encargos
-- seguem com essa folha (não há título avulso nem lançamento no mês do erro)
select pg_temp._troca('dgp_transicao(uuid, text, text)', '  elsif p_acao = ''programar'' and d.status = ''aguardando_dp'' and p in (''dp'',''diretor'') then',
$t$  elsif p_acao = 'programar' and d.status = 'aguardando_dp' and p in ('dp','diretor') and d.forma = 'proxima_folha' then
    select salario into sal from colaborador_privado where colaborador_id = d.colaborador_id;
    v := round(case d.tipo when 'he50' then d.quantidade * sal / 220 * 1.5 when 'he100' then d.quantidade * sal / 220 * 2 when 'valor' then d.valor else -d.valor end, 2);
    v_comp := ponto_competencia(d.obra_id, current_date);
    for k in 1..6 loop
      exit when not exists (select 1 from ponto_periodos pp where pp.obra_id = d.obra_id and pp.competencia = v_comp and pp.status <> 'aberto');
      v_comp := (v_comp + interval '1 month')::date;
    end loop;
    insert into ponto_extras (obra_id, colaborador_id, competencia, tipo, subtipo, valor, memoria)
    values (d.obra_id, d.colaborador_id, v_comp, case when v < 0 then 'desconto' else 'gratificacao' end, 'DGP', abs(v),
            'DGP ' || left(d.id::text, 8) || ' · ajuste referente a ' || to_char(d.competencia_ref, 'MM/YYYY') || ' · ' || d.motivo);
    novo := 'programado'; update dgp set status = novo, valor_calculado = v, encargos_calculado = 0, folha_competencia = v_comp, programado_por = meu_nome() where id = p_id;
  elsif p_acao = 'programar' and d.status = 'aguardando_dp' and p in ('dp','diretor') then$t$);
select pg_temp._troca('fin_titulos(uuid)', 'where d.status in (''programado'',''pago'') and d.valor_calculado > 0', 'where d.status in (''programado'',''pago'') and d.valor_calculado > 0 and d.folha_competencia is null');

-- folha de ponto em papel: a foto do dia (por equipe) fica guardada; DP ou engenheiro conferem com o que foi digitado
create table ponto_folhas (
  id uuid primary key default gen_random_uuid(),
  obra_id uuid not null references obras(id) on delete cascade,
  data date not null, equipe_id uuid references equipes(id),
  path text not null, enviado_por text default meu_nome(), enviado_em timestamptz not null default now(),
  conferido_por text, conferido_em timestamptz, divergencia text
);
create index on ponto_folhas (obra_id, data);
alter table ponto_folhas enable row level security;
revoke all on ponto_folhas from anon; grant select, insert, delete on ponto_folhas to authenticated;
create policy sel on ponto_folhas for select to authenticated using (acesso_pessoal(obra_id) or (eh('engenheiro') and acesso_obra(obra_id)));
create policy ins on ponto_folhas for insert to authenticated with check (eh('adm','dp','diretor','engenheiro') and acesso_pessoal(obra_id));
create policy del on ponto_folhas for delete to authenticated using (eh('adm','dp','diretor') and acesso_pessoal(obra_id) and conferido_em is null);
create trigger trg_audit after insert or update or delete on ponto_folhas for each row execute function fn_audit();

create function ponto_folha_conferir(p_id uuid, p_divergencia text default null) returns void
language plpgsql security definer set search_path = public as $$
declare f ponto_folhas;
begin
  select * into f from ponto_folhas where id = p_id for update;
  if not found or meu_perfil() not in ('dp','engenheiro','diretor') or not (acesso_pessoal(f.obra_id) or acesso_obra(f.obra_id)) then raise exception 'Só o DP, o engenheiro ou o diretor conferem a folha de ponto.'; end if;
  update ponto_folhas set conferido_por = meu_nome(), conferido_em = now(), divergencia = nullif(trim(p_divergencia), '') where id = p_id;
  if nullif(trim(p_divergencia), '') is not null then
    perform notificar('adm', null, f.obra_id, 'Divergência na folha de ponto de ' || to_char(f.data, 'DD/MM/YYYY'), trim(p_divergencia), 'ponto');
  end if;
end $$;
revoke execute on function ponto_folha_conferir(uuid, text) from public, anon;
grant execute on function ponto_folha_conferir(uuid, text) to authenticated;
