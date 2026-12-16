-- EAR · Classificação das horas acima do limite por obra e período: pagas como hora extra (padrão) ou levadas ao banco de horas
-- (não entram na folha do mês; ficam registradas para compensação)

create table ponto_acima (
  obra_id uuid not null references obras(id) on delete cascade,
  competencia date not null check (extract(day from competencia) = 1),
  tratamento text not null check (tratamento in ('pagar','banco')),
  motivo text not null check (length(trim(motivo)) > 0),
  por text default meu_nome(), em timestamptz not null default now(),
  primary key (obra_id, competencia)
);
alter table ponto_acima enable row level security;
revoke all on ponto_acima from anon; grant select on ponto_acima to authenticated;
create policy sel on ponto_acima for select to authenticated using (acesso_pessoal(obra_id) or (eh('engenheiro','controller') and acesso_obra(obra_id)));
create trigger trg_audit after insert or update or delete on ponto_acima for each row execute function fn_audit();
alter table folha_itens add column acima_banco_h numeric not null default 0;

create function ponto_acima_definir(p_obra uuid, p_comp date, p_tratamento text, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare c date := date_trunc('month', p_comp)::date;
begin
  if meu_perfil() not in ('dp','diretor') or not acesso_pessoal(p_obra) then raise exception 'Só o DP ou o diretor definem o tratamento das horas acima do limite.'; end if;
  if p_tratamento not in ('pagar','banco') then raise exception 'Tratamento inválido.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo (acordo de banco de horas, convenção, decisão da diretoria).'; end if;
  if exists (select 1 from ponto_periodos where obra_id = p_obra and competencia = c and status = 'folha_fechada') then raise exception 'A folha deste período já está fechada.'; end if;
  insert into ponto_acima (obra_id, competencia, tratamento, motivo) values (p_obra, c, p_tratamento, trim(p_motivo))
  on conflict (obra_id, competencia) do update set tratamento = excluded.tratamento, motivo = excluded.motivo, por = meu_nome(), em = now();
end $$;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca('folha_calcular(uuid, date)', 'n int := 0; dias numeric; i folha_itens;', 'n int := 0; dias numeric; i folha_itens; v_banco boolean;');
select pg_temp._troca('folha_calcular(uuid, date)', 'coalesce(sum(pd.he50_acima + pd.he100_acima), 0) acima,', 'coalesce(sum(pd.he50_acima + pd.he100_acima), 0) acima, coalesce(sum(pd.he50_acima), 0) a50, coalesce(sum(pd.he100_acima), 0) a100,');
select pg_temp._troca('folha_calcular(uuid, date)', '    i.he50_h := r.he50 + coalesce(', '    v_banco := coalesce((select pa.tratamento = ''banco'' from ponto_acima pa where pa.obra_id = p_obra and pa.competencia = c), false);
    i.acima_banco_h := case when v_banco then r.acima else 0 end;
    i.he50_h := r.he50 - case when v_banco then r.a50 else 0 end + coalesce(');
select pg_temp._troca('folha_calcular(uuid, date)', '    i.he100_h := r.he100 + coalesce(', '    i.he100_h := r.he100 - case when v_banco then r.a100 else 0 end + coalesce(');
revoke execute on function ponto_acima_definir(uuid, date, text, text) from public, anon;
grant execute on function ponto_acima_definir(uuid, date, text, text) to authenticated;
