-- EAR · Tributos federais por regime tributário: a alíquota pode valer só para um regime (lucro presumido, real, Simples, consórcio);
-- a obra usa as linhas do seu regime e, se não houver nenhuma, as linhas sem regime (gerais)

alter table imp_federais add column regime text;

create function pg_temp._troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_de in d) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, left(p_de, 60); end if;
  execute replace(d, p_de, p_para);
end $$;
select pg_temp._troca(f, 'join obras o on o.tipo = f.tipo_obra',
  'join obras o on o.tipo = f.tipo_obra and (f.regime = o.regime or (f.regime is null and not exists (select 1 from imp_federais f2 where f2.tipo_obra = o.tipo and f2.regime = o.regime)))')
from (values ('imposto_pct(uuid, date)'::regprocedure), ('imp_apuracao(uuid, date)'::regprocedure)) x(f);
