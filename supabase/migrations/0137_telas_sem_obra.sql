-- Telas abertas mesmo sem obra: enquanto a pessoa não tem obra (nenhuma cadastrada, ou nenhuma liberada para ela), o aplicativo
-- abre as telas com uma obra em branco, para mostrar as abas e as ferramentas. As consultas passam e voltam vazias; todo pedido
-- de gravação nessa obra é recusado antes de sair do navegador. Para separar consulta de gravação nas funções do banco, o
-- aplicativo pede esta lista: as funções que só consultam (estáveis ou imutáveis, que o Postgres não deixa gravar).
create function funcoes_de_leitura() returns setof text
language sql stable set search_path to 'public', 'pg_catalog' as $$
  select p.proname::text from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
  group by p.proname having bool_and(p.provolatile in ('s', 'i')) order by 1
$$;
revoke all on function funcoes_de_leitura() from public, anon;
grant execute on function funcoes_de_leitura() to authenticated;

-- Período do ponto de uma obra sem configuração de ponto (a obra em branco, ou obra cuja configuração não existe): as duas
-- funções devolviam vazio e as telas de ponto, alimentação e folha montavam a data "null-01". Sem configuração vale o mês civil.
create or replace function ponto_competencia(p_obra uuid, p_data date) returns date
language sql stable security definer set search_path to 'public' as $$
  select case when d.dia_inicio > 1 and extract(day from p_data) >= d.dia_inicio
              then (date_trunc('month', p_data) + interval '1 month')::date
              else date_trunc('month', p_data)::date end
  from (select coalesce((select c.dia_inicio from ponto_config c where c.obra_id = p_obra), 1) as dia_inicio) d
$$;
create or replace function ponto_periodo(p_obra uuid, p_comp date, out ini date, out fim date) returns record
language sql stable security definer set search_path to 'public' as $$
  select case when d.dia_inicio = 1 then date_trunc('month', p_comp)::date
              else (date_trunc('month', p_comp) - interval '1 month')::date + (d.dia_inicio - 1) end,
         case when d.dia_inicio = 1 then (date_trunc('month', p_comp) + interval '1 month - 1 day')::date
              else date_trunc('month', p_comp)::date + (d.dia_inicio - 2) end
  from (select coalesce((select c.dia_inicio from ponto_config c where c.obra_id = p_obra), 1) as dia_inicio) d
$$;

notify pgrst, 'reload schema';
