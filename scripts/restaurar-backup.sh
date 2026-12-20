#!/usr/bin/env bash
# Restaura os DADOS de um backup do EAR num banco que já tem a estrutura (migrações aplicadas) e está vazio.
# Uso:  DATABASE_URL=postgres://... scripts/restaurar-backup.sh pasta-do-dia [esquemas]
#   pasta-do-dia: pasta com os arquivos .ndjson baixados de dados/AAAA-MM-DD/
#   esquemas: lista separada por vírgula (padrão: public). Para restaurar também os logins: public,auth
# Os gatilhos e as chaves estrangeiras ficam desligados durante a carga (session_replication_role = replica),
# por isso o usuário do banco precisa ser administrador (no Supabase: a conexão direta do usuário postgres).
# Tudo roda numa transação: se uma tabela falhar, nada é gravado.
set -euo pipefail
PASTA="${1:?informe a pasta com os arquivos .ndjson}"; ESQUEMAS="${2:-public}"
: "${DATABASE_URL:?defina DATABASE_URL}"
shopt -s nullglob
tabelas=$(ls "$PASTA"/*.ndjson | sed -E 's#.*/##; s#\.[0-9]{4}\.ndjson$##' | sort -u)
[ -n "$tabelas" ] || { echo "Nenhum arquivo .ndjson em $PASTA"; exit 1; }
{
  echo "\\set ON_ERROR_STOP 1"
  echo "begin; set local session_replication_role = replica; create temp table _l (n bigserial, l text) on commit drop;"
  for t in $tabelas; do
    esq="${t%%.*}"; tab="${t#*.}"
    case ",$ESQUEMAS," in *",$esq,"*) ;; *) continue;; esac
    echo "truncate _l;"
    for f in "$PASTA/$t".[0-9][0-9][0-9][0-9].ndjson; do echo "\\copy _l (l) from '$f' with (format csv, quote e'\\x01', delimiter e'\\x02')"; done
    # só as colunas que existem hoje e não são geradas
    cat <<SQL
do \$\$ declare cols text; n bigint; begin
  select string_agg(quote_ident(attname), ', ' order by attnum) into cols from pg_attribute
   where attrelid = '"$esq"."$tab"'::regclass and attnum > 0 and not attisdropped and attgenerated = '';
  if exists (select 1 from "$esq"."$tab" limit 1) then raise exception 'A tabela $esq.$tab não está vazia: a restauração é feita num banco vazio.'; end if;
  execute format('insert into "$esq"."$tab" (%s) overriding system value select %s from _l, jsonb_populate_record(null::"$esq"."$tab", l::jsonb) r order by _l.n', cols, 'r.' || replace(cols, ', ', ', r.'));
  get diagnostics n = row_count; raise notice '$esq.$tab: % linha(s)', n;
end \$\$;
SQL
  done
  # sequências voltam para depois do maior valor carregado
  cat <<'SQL'
do $$ declare r record; m bigint; begin
  for r in select s.oid::regclass seq, d.refobjid::regclass tab, a.attname col from pg_class s join pg_depend d on d.objid = s.oid and d.deptype in ('a','i') join pg_attribute a on a.attrelid = d.refobjid and a.attnum = d.refobjsubid where s.relkind = 'S' and s.relnamespace = 'public'::regnamespace loop
    execute format('select max(%I) from %s', r.col, r.tab) into m; if m is not null then perform setval(r.seq, m); end if;
  end loop; end $$;
commit;
SQL
} | psql "$DATABASE_URL" -q -v ON_ERROR_STOP=1 2>&1 | grep -v "^$"
echo "Restauração concluída."
