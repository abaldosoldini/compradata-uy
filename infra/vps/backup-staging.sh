#!/usr/bin/env bash
# Cargar con source para conservar las variables de la activación en Bash.

set -euo pipefail
umask 077
cd "$HOME/compradata-ensayo"
src=$PWD
project=compradata-uy-staging
pg=compradata-uy-staging-postgres-1
rest=compradata-uy-staging-postgrest-1
for c in "$pg" "$rest"; do
  test "$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$c")" = "$project"
done
workdir=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$rest")
config_files=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$rest")
conf=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/run/secrets/postgrest_conf"}}{{.Source}}{{end}}{{end}}' "$rest")
test -n "$workdir"
test -n "$config_files"
test -f "$conf"
test -w "$conf"

IFS=, read -r -a manifests <<< "$config_files"
dc=(docker compose --project-directory "$workdir" -p "$project")
for manifest in "${manifests[@]}"; do dc+=(-f "$manifest"); done
# Usar la misma opción --env-file del arranque original si se especificó.
if [[ -n "${STAGING_COMPOSE_ENV_FILE:-}" ]]; then
  test -f "$STAGING_COMPOSE_ENV_FILE"
  dc+=(--env-file "$STAGING_COMPOSE_ENV_FILE")
fi
"${dc[@]}" config --quiet
test "$("${dc[@]}" ps -q postgrest)" = "$(docker inspect -f '{{.Id}}' "$rest")"
test "$(docker inspect -f '{{(index (index .HostConfig.PortBindings "3000/tcp") 0).HostIp}}' "$rest")" = 127.0.0.1
test "$(docker inspect -f '{{(index (index .HostConfig.PortBindings "3000/tcp") 0).HostPort}}' "$rest")" = 33000
test "$(docker inspect -f '{{len (index .HostConfig.PortBindings "3000/tcp")}}' "$rest")" = 1

# Si aparecen las claves de gestión de esquema o rol, detenerse y revisar el override.
overrides=$(docker inspect -f '{{range .Config.Env}}{{println (index (split . "=") 0)}}{{end}}' "$rest" |
  sed -nE '/^PGRST_(DB_SCHEMAS|DB_ANON_ROLE|DB_PRE_CONFIG|JWT_SECRET|JWT_SECRET_IS_BASE64)$/p')
test -z "$overrides"
test "$(grep -Ec '^[[:space:]]*db-schemas[[:space:]]*=' "$conf")" = 1
test "$(grep -Ec '^[[:space:]]*db-schemas[[:space:]]*=[[:space:]]*"public"[[:space:]]*$' "$conf")" = 1
test "$(grep -Ec '^[[:space:]]*db-anon-role[[:space:]]*=[[:space:]]*"anon"[[:space:]]*$' "$conf")" = 1
test "$(grep -Ec '^[[:space:]]*(db-pre-config|jwt-secret)[[:space:]]*=' "$conf" || true)" = 0

psql_cmd=(docker exec -i "$pg" psql -X -v ON_ERROR_STOP=1 -U compradata_bootstrap -d compradata)
db_overrides=$("${psql_cmd[@]}" -Atc "SELECT count(*) FROM pg_db_role_setting s CROSS JOIN LATERAL unnest(s.setconfig) AS a(setting) WHERE s.setdatabase IN (0,(SELECT oid FROM pg_database WHERE datname=current_database())) AND s.setrole IN (0,'compradata_authenticator'::regrole::oid) AND split_part(a.setting,'=',1) IN ('pgrst.db_schemas','pgrst.db_anon_role','pgrst.db_pre_config','pgrst.jwt_secret')")
test "$db_overrides" = 0

backup=$(mktemp -d "$HOME/compradata-activacion.XXXXXXXX")
cp -aL "$conf" "$backup/postgrest.conf.original"
cp -a "$src/harden-staging.sql" "$backup/harden-staging.sql"
for indice in "${!manifests[@]}"; do cp -aL "${manifests[$indice]}" "$backup/compose-$indice.original"; done
if [[ -n "${STAGING_COMPOSE_ENV_FILE:-}" ]]; then
  cp -aL "$STAGING_COMPOSE_ENV_FILE" "$backup/compose-env.original"
fi
printf '%s\n' "$conf" > "$backup/postgrest-conf.path"
printf '%q ' "${dc[@]}" > "$backup/compose-invocacion.txt"
printf '\n' >> "$backup/compose-invocacion.txt"
staging_id=$("${psql_cmd[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()')
printf '%s\n' "$staging_id" > "$backup/staging-id.txt"
test -n "$staging_id"

"${psql_cmd[@]}" < "$src/audit-anon.sql" > "$backup/anon-antes.txt"
"${psql_cmd[@]}" < "$src/audit-reader.sql" > "$backup/reader-antes.txt"
docker exec "$pg" pg_dump -U compradata_bootstrap -d compradata --schema-only > "$backup/esquema-antes.sql"
docker exec "$pg" pg_dumpall -U compradata_bootstrap --roles-only --no-role-passwords > "$backup/roles-antes.sql"
df -h -- "$backup"
"${psql_cmd[@]}" -Atc 'SELECT pg_size_pretty(pg_database_size(current_database())) AS tamano_base'
docker exec "$pg" pg_dump -U compradata_bootstrap -d compradata -Fc > "$backup/compradata-antes.dump"
docker exec -i "$pg" pg_restore --list < "$backup/compradata-antes.dump" > "$backup/contenido-dump.txt"
sed -E 's/^[[:space:]]*db-schemas[[:space:]]*=[[:space:]]*"public"[[:space:]]*$/db-schemas = "compradata_api"/' \
  "$backup/postgrest.conf.original" > "$backup/postgrest.conf.candidate"
test "$(grep -Fx -c 'db-schemas = "compradata_api"' "$backup/postgrest.conf.candidate")" = 1
declare -p src project pg rest workdir config_files conf manifests dc psql_cmd backup staging_id \
  > "$backup/contexto-staging.env"
(
  cd "$backup"
  sha256sum esquema-antes.sql roles-antes.sql compradata-antes.dump contenido-dump.txt \
    postgrest.conf.original postgrest.conf.candidate compose-*.original harden-staging.sql \
    anon-antes.txt reader-antes.txt contexto-staging.env postgrest-conf.path \
    compose-invocacion.txt staging-id.txt > SHA256SUMS
  sha256sum -c SHA256SUMS
)
printf 'Respaldo privado: %s\n' "$backup"
printf 'Para recuperar el contexto en Bash: source %q\n' "$backup/contexto-staging.env"
