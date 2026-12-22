#!/usr/bin/env bash
set -euo pipefail
umask 077

caddy=n8n-caddy-1
rest=compradata-uy-staging-postgrest-1
pg=compradata-uy-staging-postgres-1
ingress=compradata-uy-staging_proxy
database=compradata-uy-staging_database
caddyfile=/opt/n8n/Caddyfile
domain=compras-publicas-uy.duckdns.org
scripts=$(cd -- "$(dirname -- "$0")" && pwd -P)

fail() { printf '%s\n' "$*" >&2; exit 1; }

sites_check() {
  local wanted url actual
  while read -r wanted url; do
    actual=$(curl -sS --max-time 15 -o /dev/null -w '%{http_code}' "$url")
    [[ "$actual" == "$wanted" ]] || fail "$url: HTTP $actual, esperado $wanted"
    printf '%s %s\n' "$actual" "$url"
  done < "$backup/sites-before.txt"
}

network_members() {
  docker network inspect -f '{{range .Containers}}{{println .Name}}{{end}}' "$1" |
    sed '/^$/d' | LC_ALL=C sort
}

service_networks() {
  docker inspect -f '{{range $name, $value := .NetworkSettings.Networks}}{{println $name}}{{end}}' "$1" |
    sed '/^$/d' | LC_ALL=C sort
}

verify_topology() {
  local expected=$1 actual
  [[ $(docker network inspect -f '{{.Internal}}' "$database") == true ]]
  [[ $(network_members "$database") == "$(printf '%s\n' "$pg" "$rest" | LC_ALL=C sort)" ]]
  [[ $(service_networks "$pg") == "$database" ]]
  [[ $(service_networks "$rest") == "$(printf '%s\n' "$database" "$ingress" | LC_ALL=C sort)" ]]
  [[ $(docker inspect -f '{{len .HostConfig.PortBindings}}' "$pg") == 0 ]]
  [[ $(docker inspect -f '{{len .HostConfig.PortBindings}} {{len (index .HostConfig.PortBindings "3000/tcp")}} {{(index (index .HostConfig.PortBindings "3000/tcp") 0).HostIp}} {{(index (index .HostConfig.PortBindings "3000/tcp") 0).HostPort}}' "$rest") == '1 1 127.0.0.1 33000' ]]
  actual=$(docker inspect -f '{{range $name,$net := .NetworkSettings.Networks}}{{if eq $name "compradata-uy-staging_proxy"}}{{range $net.Aliases}}{{println .}}{{end}}{{end}}{{end}}' "$rest")
  grep -Fxq postgrest <<< "$actual"
  if [[ "$expected" == connected ]]; then
    [[ $(network_members "$ingress") == "$(printf '%s\n' "$caddy" "$rest" | LC_ALL=C sort)" ]]
    [[ $(service_networks "$caddy") == "$(printf '%s\n' n8n_frontend "$ingress" | LC_ALL=C sort)" ]]
  else
    [[ $(network_members "$ingress") == "$rest" ]]
    [[ $(service_networks "$caddy") == n8n_frontend ]]
  fi
}

check_project() {
  [[ $(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.service"}}' "$caddy") == 'n8n caddy' ]]
  [[ $(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/etc/caddy/Caddyfile"}}{{.Source}}{{end}}{{end}}' "$caddy") == "$caddyfile" ]]
  [[ $("${dc[@]}" ps -a -q caddy) == "$(docker inspect -f '{{.Id}}' "$caddy")" ]]
}

validate_caddy() (
  local candidate=$1 validated
  validated=$(docker exec "$caddy" mktemp /etc/caddy/.compradata-validate.XXXXXXXX)
  [[ "$validated" =~ ^/etc/caddy/\.compradata-validate\.[a-zA-Z0-9]+$ ]]
  trap 'docker exec "$caddy" rm -f -- "$validated"' EXIT
  docker cp "$candidate" "$caddy:$validated"
  docker exec "$caddy" caddy validate --config "$validated" --adapter caddyfile
)

verify_backup() {
  (cd -- "$backup" && sha256sum -c SHA256SUMS)
}

compare_live_original() {
  local i
  cmp -s "$caddyfile" "$backup/Caddyfile.original"
  for i in "${!manifests[@]}"; do
    cmp -s "${manifests[$i]}" "$backup/compose-$i.original"
  done
  if [[ -n "$env_file" ]]; then cmp -s "$env_file" "$backup/compose-env.original"; fi
  "${dc[@]}" config --format json | sha256sum | cmp -s "$backup/compose-model.sha256" -
}

retry_existing_sites() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if (sites_check); then return 0; fi
    sleep 2
  done
  return 1
}

restore() (
  set -euo pipefail
  verify_backup
  cat "$backup/compose.editable.original" > "$manifest"
  cat "$backup/Caddyfile.original" > "$caddyfile"
  "${dc[@]}" config --quiet
  "${dc[@]}" config --format json | sha256sum | cmp -s "$backup/compose-model.sha256" -
  "${dc[@]}" up -d --no-deps --force-recreate --pull never caddy
  docker exec "$caddy" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
  verify_topology disconnected
  retry_existing_sites
  printf 'Rollback de Caddy comprobado.\n'
)

mode=${1:-}
case "$mode" in
  prepare)
    [[ $# -ge 4 ]] || fail 'Uso: publish-https.sh prepare /ruta/compose.yaml https://origen https://sitio-existente [...]'
    manifest=$(realpath -- "$2")
    origin=$3
    [[ "$origin" =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?$ ]] || fail 'Origen HTTPS inválido'
    shift 3
    workdir=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$caddy")
    files=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$caddy")
    [[ -d "$workdir" && -n "$files" ]]
    IFS=, read -r -a manifests <<< "$files"
    dc=(docker compose --project-directory "$workdir" -p n8n)
    env_file=${N8N_COMPOSE_ENV_FILE:-}
    if [[ -n "$env_file" ]]; then
      env_file=$(realpath -- "$env_file")
      dc+=(--env-file "$env_file")
    elif [[ -f "$workdir/.env" ]]; then
      env_file=$workdir/.env
      dc+=(--env-file "$env_file")
    fi
    for file in "${manifests[@]}"; do dc+=(-f "$file"); done
    check_project
    verify_topology disconnected
    docker exec "$caddy" caddy version | grep -Eq '^v2\.11\.7([[:space:]]|$)'
    [[ -f "$manifest" && -w "$manifest" && -w "$caddyfile" ]]
    backup=$(mktemp -d "$HOME/compradata-https.XXXXXXXX")
    printf 'Respaldo privado: %s\n' "$backup"
    cp -aL "$caddyfile" "$backup/Caddyfile.original"
    cp -aL "$manifest" "$backup/compose.editable.original"
    for i in "${!manifests[@]}"; do cp -aL "${manifests[$i]}" "$backup/compose-$i.original"; done
    if [[ -n "$env_file" ]]; then cp -aL "$env_file" "$backup/compose-env.original"; fi
    docker inspect -f '{{range .Mounts}}{{println .Source .Destination .Type}}{{end}}' "$caddy" > "$backup/caddy-mounts.txt"
    mkdir "$backup/caddy-config"
    docker cp "$caddy:/etc/caddy/." "$backup/caddy-config/"
    # Las importaciones de archivo deben estar dentro del árbol respaldado.
    if find "$backup/caddy-config" -type l -print -quit | grep -q . ||
       grep -REn '^[[:space:]]*import[[:space:]]+["]?(/|\.\.|[^[:space:]]*(\.\./|\{\$|\{env\.))' "$backup/caddy-config"; then
      fail 'Revisar importaciones externas o enlaces antes de preparar la publicación'
    fi
    tar -C "$backup" -cf "$backup/caddy-config.tar" caddy-config
    for url in "$@"; do
      [[ "$url" =~ ^https?://[^[:space:]]+$ && "$url" != *"@"* ]] || fail 'URL existente inválida'
      code=$(curl -sS --max-time 15 -o /dev/null -w '%{http_code}' "$url")
      [[ "$code" =~ ^([23][0-9][0-9]|401|403)$ ]] || fail "Estado inicial inesperado de $url: $code"
      printf '%s %s\n' "$code" "$url" >> "$backup/sites-before.txt"
    done
    python3 "$scripts/prepare-caddy-compose.py" "$manifest" "$backup/compose.candidate.yaml" "${dc[@]}"
    "${dc[@]}" config --format json | sha256sum > "$backup/compose-model.sha256"
    {
      cat "$backup/Caddyfile.original"
      printf '\n'
      sed "s|__FRONTEND_ORIGIN__|$origin|g" "$scripts/Caddyfile.example"
    } > "$backup/Caddyfile.candidate"
    docker exec "$caddy" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
    docker exec "$caddy" wget -q -O /dev/null http://127.0.0.1:2019/config/
    validate_caddy "$backup/Caddyfile.candidate"
    declare -p backup manifest manifests dc origin env_file > "$backup/contexto.sh"
    (
      cd -- "$backup"
      sha256sum contexto.sh Caddyfile.original Caddyfile.candidate compose.editable.original \
        compose.candidate.yaml compose-*.original compose-model.sha256 caddy-config.tar caddy-mounts.txt sites-before.txt > SHA256SUMS
      sha256sum -c SHA256SUMS
    )
    ;;
  activate|verify|rollback)
    [[ $# -eq 2 ]] || fail "Uso: publish-https.sh $mode /ruta/al/respaldo"
    requested=$(cd -- "$2" && pwd -P)
    backup=$requested
    verify_backup
    # shellcheck disable=SC1091
    source "$backup/contexto.sh"
    [[ "$backup" == "$requested" ]] || fail 'El contexto pertenece a otro respaldo'
    if [[ "$mode" != rollback ]] || docker inspect "$caddy" >/dev/null 2>&1; then
      check_project
    fi
    case "$mode" in
      verify)
        verify_topology connected
        retry_existing_sites
        curl -fsS --retry 8 --retry-all-errors --retry-delay 3 --max-time 12 \
          --resolve "$domain:443:127.0.0.1" "https://$domain/rest/v1/rpc/obtener_resumen" \
          -H 'Content-Type: application/json' --data '{"p_anio":2025}'
        printf '\nHTTPS local comprobado. Ejecutar las pruebas externas.\n'
        ;;
      rollback) restore ;;
      activate)
        compare_live_original
        verify_topology disconnected
        sites_check
        validate_caddy "$backup/Caddyfile.candidate"
        cleanup() {
          local result=$?
          trap - EXIT INT TERM
          if (( result != 0 )); then
            printf 'Falló la activación. Restaurando Caddy.\n' >&2
            set +e
            restore
            if (( $? != 0 )); then printf 'Falló la reversión. Revisar el respaldo %s\n' "$backup" >&2; fi
            exit "$result"
          fi
        }
        trap cleanup EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        cat "$backup/compose.candidate.yaml" > "$manifest"
        "${dc[@]}" config --quiet
        # Primero incorporar la red usando el Caddyfile previo y verificar los sitios existentes.
        "${dc[@]}" up -d --no-deps --force-recreate --pull never caddy
        verify_topology connected
        docker exec "$caddy" wget -q -O /dev/null --post-data='{"p_anio":2025}' \
          --header='Content-Type: application/json' http://postgrest:3000/rpc/obtener_resumen
        retry_existing_sites
        cat "$backup/Caddyfile.candidate" > "$caddyfile"
        docker exec "$caddy" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
        docker exec "$caddy" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
        bash "$scripts/publish-https.sh" verify "$backup"
        trap - EXIT INT TERM
        ;;
    esac
    ;;
  *) fail 'Uso: publish-https.sh {prepare|activate|verify|rollback} ...' ;;
esac
