#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ $# -ne 2 || ( "$1" != activate && "$1" != rollback ) ]]; then
  printf 'Uso: %s {activate|rollback} /ruta/al/respaldo\n' "$0" >&2
  exit 2
fi

mode=$1
backup_dir=$(cd -- "$2" && pwd -P)

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

# Comprobar el contexto y el inverso antes de usarlos.
(
  cd -- "$backup_dir"
  for file in contexto-staging.env rollback-permisos-staging.sql harden-staging.sql \
              postgrest.conf.original postgrest.conf.candidate; do
    awk -v file="$file" '$2 == file && length($1) == 64 { found = 1 } END { exit !found }' SHA256SUMS ||
      fail "Falta el checksum de $file"
    test -s "$file"
  done
  sha256sum -c SHA256SUMS
)
# shellcheck disable=SC1091
source "$backup_dir/contexto-staging.env"
[[ "$(cd -- "$backup" && pwd -P)" == "$backup_dir" ]] || fail 'El contexto corresponde a otro respaldo'
[[ "$project" == compradata-uy-staging &&
   "$pg" == compradata-uy-staging-postgres-1 &&
   "$rest" == compradata-uy-staging-postgrest-1 ]] || fail 'El contexto no corresponde a staging'
for container in "$pg" "$rest"; do
  [[ $(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$container") == "$project" ]] ||
    fail "Proyecto inesperado para $container"
done

active_conf=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/run/secrets/postgrest_conf"}}{{.Source}}{{end}}{{end}}' "$rest")
[[ "$active_conf" == "$conf" && -f "$conf" && -w "$conf" ]] || fail 'El montaje activo de PostgREST cambió'
[[ $(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$rest") == "$workdir" &&
   $(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$rest") == "$config_files" ]] ||
  fail 'Cambió el contexto de Compose de PostgREST'
for index in "${!manifests[@]}"; do
  cmp -s -- "${manifests[$index]}" "$backup/compose-$index.original" ||
    fail "El manifiesto de Compose cambió: ${manifests[$index]}"
done
"${dc[@]}" config --quiet
"${dc[@]}" config --format json | python3 -c '
import json
import os
import sys

config = json.load(sys.stdin)
service = config["services"]["postgrest"]
ports = service.get("ports", [])
overrides = {"PGRST_DB_SCHEMAS", "PGRST_DB_ANON_ROLE", "PGRST_DB_PRE_CONFIG",
             "PGRST_JWT_SECRET", "PGRST_JWT_SECRET_IS_BASE64"}
if (len(ports) != 1
    or (ports[0].get("host_ip"), str(ports[0].get("published")), str(ports[0].get("target")))
       != ("127.0.0.1", "33000", "3000")
    or service.get("network_mode")
    or overrides.intersection(service.get("environment", {}))
    or os.path.realpath(config["secrets"]["postgrest_conf"]["file"]) != os.path.realpath(sys.argv[1])):
    sys.exit("La configuración resuelta de PostgREST difiere del destino aprobado")
' "$conf"
[[ $("${dc[@]}" ps -a -q postgrest) == "$(docker inspect -f '{{.Id}}' "$rest")" ]] ||
  fail 'Compose no apunta al PostgREST previsto'
[[ $(docker inspect -f '{{len (index .HostConfig.PortBindings "3000/tcp")}}' "$rest") == 1 &&
   $(docker inspect -f '{{(index (index .HostConfig.PortBindings "3000/tcp") 0).HostIp}}' "$rest") == 127.0.0.1 &&
   $(docker inspect -f '{{(index (index .HostConfig.PortBindings "3000/tcp") 0).HostPort}}' "$rest") == 33000 ]] ||
  fail 'El puerto de PostgREST debe estar publicado únicamente en 127.0.0.1:33000'
[[ $("${psql_cmd[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()') == "$staging_id" ]] ||
  fail 'El identificador del clúster PostgreSQL difiere del respaldo'

check_http() {
  curl --fail-with-body --retry 5 --retry-connrefused --max-time 20 -sS \
    http://127.0.0.1:33000/rpc/obtener_resumen \
    -H 'Content-Type: application/json' --data '{"p_anio":2025}'
}

rollback_staging() (
  set -euo pipefail
  "${dc[@]}" stop postgrest
  (cd -- "$backup" && sha256sum -c SHA256SUMS)
  schema=$("${psql_cmd[@]}" -Atc "SELECT to_regnamespace('compradata_api') IS NOT NULL")
  case "$schema" in
    t)
      "${psql_cmd[@]}" < "$backup/rollback-permisos-staging.sql" |
        tee "$backup/rollback-ejecucion.txt"
      grep -Fxq COMMIT "$backup/rollback-ejecucion.txt"
      ;;
    f) ;;
    *) fail 'No se pudo determinar el estado del esquema compradata_api' ;;
  esac
  cat "$backup/postgrest.conf.original" > "$conf"
  "${dc[@]}" up -d --no-deps --force-recreate --pull never postgrest
  "${psql_cmd[@]}" < "$src/audit-anon.sql" > "$backup/anon-rollback.txt"
  "${psql_cmd[@]}" < "$src/audit-reader.sql" > "$backup/reader-rollback.txt"
  check_http
  printf '\nReversión completada en %s\n' "$project"
)

if [[ "$mode" == rollback ]]; then
  rollback_staging
  exit
fi

# Verificar el ensayo y la copia ya presente en el contenedor antes de detener la API.
grep -Fxq 'SQL inverso verificado' "$backup/ensayo-inverso.txt"
grep -Fxq ROLLBACK "$backup/ensayo-inverso.txt"
job=$(< "$backup/rollback-container-workdir.txt")
[[ "$job" =~ ^/tmp/compradata-activacion\.[a-zA-Z0-9]+$ ]] || fail 'Ruta del ensayo inverso inesperada'
docker exec -i "$pg" cmp -s "$job/rollback-verificado.sql" - \
  < "$backup/rollback-permisos-staging.sql" || fail 'El SQL inverso del contenedor difiere del respaldo'
[[ $("${psql_cmd[@]}" -Atc "SELECT to_regnamespace('compradata_api') IS NULL") == t ]] ||
  fail 'El esquema compradata_api ya existe. Revisar el estado antes de reintentar.'
cmp -s -- "$conf" "$backup/postgrest.conf.original" || fail 'Cambió la configuración desde el respaldo'
cmp -s -- "$backup/postgrest.conf.candidate" <(
  sed -E 's/^[[:space:]]*db-schemas[[:space:]]*=[[:space:]]*"public"[[:space:]]*$/db-schemas = "compradata_api"/' \
    "$backup/postgrest.conf.original"
) || fail 'La configuración candidata difiere del cambio aprobado'

for file in audit-anon.sql audit-reader.sql check-original-indicators.sql matriz-indicadores.csv; do
  [[ -s "$src/$file" ]] || fail "Falta $src/$file"
done
matriz=$(python3 - "$src/matriz-indicadores.csv" <<'PY'
import base64
import csv
import json
import sys

with open(sys.argv[1], encoding="utf-8-sig", newline="") as source:
    rows = [{"anio": int(row["anio"]), "fam": int(row["fam"]), "mod": row["mod"]}
            for row in csv.DictReader(source)]
print(base64.b64encode(json.dumps(rows, ensure_ascii=False).encode("utf-8")).decode("ascii"))
PY
)

recover_on_exit() {
  local activation_status=$? rollback_status
  trap - EXIT
  if (( activation_status == 0 )); then return; fi
  printf 'Falló la activación de staging. Iniciando reversión.\n' >&2
  set +e
  rollback_staging
  rollback_status=$?
  if (( rollback_status != 0 )); then
    printf 'La reversión falló. Revisar el respaldo y el estado de PostgREST antes de reintentar.\n' >&2
  fi
  exit "$activation_status"
}

trap recover_on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
"${dc[@]}" stop postgrest
docker exec -i -w "$job" "$pg" psql -X -v ON_ERROR_STOP=1 \
  -U compradata_bootstrap -d compradata -v staging_id="$staging_id" -v apply=true \
  < "$backup/harden-staging.sql" | tee "$backup/aplicacion.txt"
grep -Fxq COMMIT "$backup/aplicacion.txt"
cat "$backup/postgrest.conf.candidate" > "$conf"
"${dc[@]}" up -d --no-deps --force-recreate --pull never postgrest
"${dc[@]}" ps postgrest
"${psql_cmd[@]}" < "$src/audit-anon.sql" > "$backup/anon-despues.txt"
"${psql_cmd[@]}" < "$src/audit-reader.sql" > "$backup/reader-despues.txt"
check_http
"${psql_cmd[@]}" -v staging_id="$staging_id" -v matrix_b64="$matriz" -v rpc_schema=compradata_api \
  < "$src/check-original-indicators.sql" | tee "$backup/hashes-despues.txt"
trap - EXIT INT TERM
printf '\nActivación comprobada en %s. Informes en %s\n' "$project" "$backup"
