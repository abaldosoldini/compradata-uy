#!/usr/bin/env bash
set -euo pipefail

network=compradata-periodos-interna-test
name=compradata-periodos-http-test
role=compradata_periodos_http_test
target=$(docker container inspect --format '{{if and .State.Running (eq .Name "/compradata-restore-test")}}{{.Id}}{{end}}' compradata-restore-test)
[[ $target =~ ^[a-f0-9]{64}$ ]]
[[ $(docker inspect --format '{{.HostConfig.NetworkMode}}' "$target") == none ]]
[[ $(docker inspect --format '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{end}}' "$target") == none ]]
[[ -z $(docker port "$target") ]]

image=$(docker container inspect --format '{{.Image}}' compradata-uy-staging-postgrest-1)
[[ $image =~ ^sha256:[a-f0-9]{64}$ ]]
docker image inspect "$image" >/dev/null

psql=(docker exec -i "$target" env -u PGOPTIONS -u PGSERVICE -u PGHOSTADDR
      psql -X -w -h /var/run/postgresql -p 5432 -U compradata_bootstrap -d compradata -v ON_ERROR_STOP=1)
[[ $("${psql[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()') == 7722103885687611431 ]]
"${psql[@]}" -Atc 'SELECT compradata_api.obtener_periodos_habilitados()' >/dev/null
if curl --noproxy '*' --silent --output /dev/null --max-time 1 http://127.0.0.1:33001/; then
  printf 'Ya hay un servicio HTTP en 127.0.0.1:33001.\n' >&2
  exit 1
fi

network_created=false
detached=false
attached=false
role_created=false
api_id=''
cleanup() {
  local status=$? failed=0
  trap - EXIT
  if [[ -n $api_id ]]; then docker stop "$api_id" >/dev/null || failed=1; fi
  if $role_created; then
    "${psql[@]}" -c "REVOKE CONNECT ON DATABASE compradata FROM $role; DROP ROLE $role;" >/dev/null || failed=1
  fi
  if $attached; then docker network disconnect "$network" "$target" || failed=1; fi
  if $detached; then docker network connect none "$target" || failed=1; fi
  if $network_created; then docker network rm "$network" >/dev/null || failed=1; fi
  if (( failed )); then
    printf 'La limpieza quedó incompleta. Revisá el contenedor y la red de prueba.\n' >&2
    exit 1
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

docker network create --driver bridge --internal "$network" >/dev/null
network_created=true
if ! docker network disconnect none "$target"; then
  printf 'Docker no permitió separar el contenedor existente de none. Se cancela la prueba.\n' >&2
  exit 1
fi
detached=true
docker network connect "$network" "$target"
attached=true

pg_ip=$(docker inspect --format '{{(index .NetworkSettings.Networks "compradata-periodos-interna-test").IPAddress}}' "$target")
[[ $pg_ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
[[ -z $(docker port "$target") ]]

# Use a temporary, unprivileged login rather than copying staging credentials.
password=$(od -An -N32 -tx1 /dev/urandom | tr -d '[:space:]')
[[ $password =~ ^[a-f0-9]{64}$ ]]
{
  printf 'BEGIN;\nCREATE ROLE %s LOGIN NOINHERIT PASSWORD '\''%s'\'';\n' "$role" "$password"
  printf 'GRANT CONNECT ON DATABASE compradata TO %s;\n' "$role"
  printf 'GRANT anon TO %s WITH INHERIT FALSE, SET TRUE;\nCOMMIT;\n' "$role"
} | "${psql[@]}" >/dev/null
role_created=true

# Host networking lets the HTTP listener bind directly to the VPS loopback.
# The private address above is used only for the connection to the test database.
api_id=$(PGRST_DB_URI="postgresql://$role:$password@$pg_ip:5432/compradata" \
  docker run --pull=never --rm -d --name "$name" --network host \
    -e PGRST_DB_URI -e PGRST_DB_SCHEMAS=compradata_api -e PGRST_DB_ANON_ROLE=anon \
    -e PGRST_SERVER_HOST=127.0.0.1 -e PGRST_SERVER_PORT=33001 "$image")
unset password

curl --noproxy '*' --fail --silent --show-error --retry 5 --retry-connrefused --retry-delay 1 \
  --max-time 5 -H 'Content-Type: application/json' -d '{}' \
  http://127.0.0.1:33001/rpc/obtener_periodos_habilitados
printf '\nPrueba activa en 127.0.0.1:33001. Presioná Enter para cerrarla.\n'
read -r
