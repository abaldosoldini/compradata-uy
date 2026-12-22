# Publicación de períodos dinámicos en producción

Procedimiento preparado para una ejecución posterior autorizada. Los nombres Docker de producción conservan el sufijo `staging`. El entorno validado fue `compradata-restore-test`, con identificador `7722103885687611431`. Esta guía no cambia ese entorno ni aplica operaciones externas.

## 1. Preparación del paquete y cierre de pruebas

Registrá el SHA-256 del snapshot exacto validado, el origen público del frontend, la rama de producción de Pages y el identificador del último despliegue sano. Confirmá que GitHub y Pages apuntan al repositorio previsto. Un push puede disparar un build automáticamente. Reservá el push y el merge para después de habilitar la API. [Integración con Git en Pages](https://developers.cloudflare.com/pages/configuration/git-integration/)

Desde PowerShell, cuando se autorice preparar la rama de entrega, usá un worktree separado. `main` local y `origin/main` divergen. Revisá si el cambio previo a `VITE_API_URL` ya está incorporado en el remoto y trasladá solo los cambios necesarios. Conservá los demás cambios del árbol actual. Stagá archivos nuevos por ruta y cambios mixtos con `git add -p`. Incluí las migraciones, pruebas y el ETL con sus módulos importados si todavía no están versionados. Excluí snapshots, dumps, informes privados y credenciales.

```powershell
git fetch origin
git worktree add -b release/periodos-dinamicos ..\compradata-release-periodos origin/main
# Integrar y revisar los cambios de la entrega en ese worktree.
git -C ..\compradata-release-periodos diff --cached --check
git -C ..\compradata-release-periodos diff --cached --name-status
```

En el worktree aprobado, ejecutá `npm ci` y `npm run build` desde `frontend`, `node --test frontend/tests/periods.test.mjs scripts/check-periods-sql.test.mjs` desde la raíz y las pruebas existentes del importador con `python -m unittest discover -s scripts -p test_update.py`. Armá un paquete de entrega con la estructura del repositorio para el VPS. Incluí `scripts/update.py`, sus módulos `complete_archives.py`, `prepare_2025.py` y `prepare_2026.py`, `sql/etl_runs.sql`, `sql/refresh_indicadores.sql`, `sql/migrations/001_periodos_historicos.*.sql` y `sql/tests/periodos*.sql`. Generá `SHA256SUMS` sobre esos archivos. Verificá en el VPS el hash del snapshot por separado, sobre el archivo comprimido original. El paquete no necesita el frontend para operar la base.

En el VPS, confirmá que el servicio temporal se cerró. Si algo permanece, revisá primero el cierre del [script de prueba](../infra/vps/start-periods-test-api.sh).

```bash
test -z "$(docker ps -aq --filter 'name=^/compradata-periodos-http-test$')"
test -z "$(docker network ls -q --filter 'name=^compradata-periodos-interna-test$')"
test -z "$(ss -H -ltn 'sport = :33001')"
test "$(docker inspect -f '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{end}}' compradata-restore-test)" = none
test -z "$(docker port compradata-restore-test)"
docker exec compradata-restore-test psql -XwAt -U compradata_bootstrap -d compradata \
  -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM pg_roles WHERE rolname='compradata_periodos_http_test'" |
  grep -Fx 0
```

## 2. Respaldo y línea base de producción

En una sesión Bash exclusiva en el VPS, pausá otras importaciones durante la ventana. Dejando lógicas las consultas públicas, programá la reconstrucción y el primer refresco en un horario de baja demanda. Los refrescos del importador pueden bloquear lecturas de materializaciones. Identificá el clúster de producción con un valor aprobado independientemente, por ejemplo, el `staging-id.txt` de su respaldo de activación. El identificador de prueba se rechaza expresamente.

```bash
set -euo pipefail
umask 077
read -r -p 'Ruta absoluta del paquete aprobado: ' release
release=$(cd -- "$release" && pwd -P)
(cd "$release" && sha256sum -c SHA256SUMS)

pg_name=compradata-uy-staging-postgres-1
rest=compradata-uy-staging-postgrest-1
caddy=n8n-caddy-1
pg_id=$(docker inspect -f '{{if and .State.Running (eq .Name "/compradata-uy-staging-postgres-1")}}{{.Id}}{{end}}' "$pg_name")
[[ $pg_id =~ ^[a-f0-9]{64}$ ]]
[[ -z $(docker port "$pg_id") ]]
[[ $(docker port "$rest" 3000/tcp) == 127.0.0.1:33000 ]]
for container in "$pg_id" "$rest"; do
  [[ $(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$container") == compradata-uy-staging ]]
done
pg=(docker exec -i "$pg_id" env -u PGOPTIONS -u PGSERVICE -u PGHOSTADDR
    psql -Xw -h /var/run/postgresql -p 5432 -U compradata_bootstrap -d compradata -v ON_ERROR_STOP=1)
read -r -p 'Identificador aprobado del clúster de producción: ' prod_id
[[ $prod_id =~ ^[0-9]+$ && $prod_id != 7722103885687611431 ]]
[[ $("${pg[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()') == "$prod_id" ]]

backup=$(mktemp -d "$HOME/compradata-periodos-prod.XXXXXXXX")
printf 'Respaldo y evidencias: %s\n' "$backup"
data_dir=$("${pg[@]}" -Atc 'SHOW data_directory')
{ df -Ph "$backup"; docker exec "$pg_id" df -Ph "$data_dir"; docker stats --no-stream "$pg_id"; } > "$backup/recursos-antes.txt"
cat "$backup/recursos-antes.txt"

conf=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/run/secrets/postgrest_conf"}}{{.Source}}{{end}}{{end}}' "$rest")
caddyfile=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/etc/caddy/Caddyfile"}}{{.Source}}{{end}}{{end}}' "$caddy")
test -f "$conf" && test -f "$caddyfile"
grep -Eq '^[[:space:]]*db-schemas[[:space:]]*=[[:space:]]*"compradata_api"[[:space:]]*$' "$conf"
cp -L "$conf" "$backup/postgrest.conf.original"
cp -L "$caddyfile" "$backup/Caddyfile.original"
docker exec "$pg_id" pg_dump -w -h /var/run/postgresql -U compradata_bootstrap -d compradata -Fc > "$backup/compradata-antes.dump"
docker exec "$pg_id" pg_dumpall -w -h /var/run/postgresql -U compradata_bootstrap --roles-only --no-role-passwords > "$backup/roles.sql"
docker exec -i "$pg_id" pg_restore --list < "$backup/compradata-antes.dump" > "$backup/contenido-dump.txt"
test -s "$backup/contenido-dump.txt"

"${pg[@]}" < "$release/sql/tests/periodos_linea_base.sql" > "$backup/linea-base.txt"
grep -Fx '=== Fin huellas de respuestas ===' "$backup/linea-base.txt"
(cd "$backup" && sha256sum compradata-antes.dump roles.sql contenido-dump.txt \
  postgrest.conf.original Caddyfile.original linea-base.txt > SHA256SUMS && sha256sum -c SHA256SUMS)
```

Si el esquema efectivo de PostgREST difiere de `compradata_api`, detené el procedimiento y revisá la configuración activa y los overrides. El respaldo anterior de activación partía de `public`, por eso se reutiliza su patrón de `pg_dump` y `pg_restore --list`, en vez de ejecutar `backup-staging.sh` completo. Conservá el dump y las configuraciones en almacenamiento privado. Verificar el índice del dump no sustituye ensayar su restauración en otra copia si se necesita recuperar la carga. [Respaldo de la activación anterior](activacion_api_staging.md)

## 3. Migración SQL

El guard versionado conserva el nombre `isolated_system_id`. Para producción, derivá una copia privada que cambia solo el nombre de esa variable y el texto del error. Conservá la comprobación exacta del clúster, del rol, del bloqueo, de los propietarios, índices y ACL. Un desvío respecto a la copia probada detiene la migración. Reconciliá el DDL efectivo antes de adaptarla.

```bash
sed -e 's/isolated_system_id/production_system_id/g' \
    -e 's/Base de prueba no confirmada/Base de produccion no confirmada/' \
    "$release/sql/migrations/001_periodos_historicos.guard.sql" > "$backup/guard-produccion.sql"

run_periods() {
  local direction=$1 apply=$2
  [[ $direction == up || $direction == down ]]
  [[ $("${pg[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()') == "$prod_id" ]]
  {
    cat "$backup/guard-produccion.sql"
    sed '/^\\ir 001_periodos_historicos\.guard\.sql$/d' \
      "$release/sql/migrations/001_periodos_historicos.$direction.sql"
  } | "${pg[@]}" -v production_system_id="$prod_id" -v apply="$apply"
}

# La migración referencia etl.etl_runs. Aprovisionar la bitácora si todavía no existe.
if [[ $("${pg[@]}" -Atc "SELECT to_regclass('etl.etl_runs') IS NULL OR to_regclass('etl.etl_changes') IS NULL") == t ]]; then
  { printf 'BEGIN;\n'; cat "$release/sql/etl_runs.sql"; printf '\nCOMMIT;\n'; } |
    "${pg[@]}" | tee "$backup/aprovisionamiento-etl.txt"
fi

run_periods up true | tee "$backup/migracion.txt"
grep -Fxq COMMIT "$backup/migracion.txt"
for year in 2025 2026; do
  "${pg[@]}" -v test_year="$year" -v published=true < "$release/sql/tests/periodos_autorizacion.sql"
done
"${pg[@]}" -v test_year=2024 -v published=false < "$release/sql/tests/periodos_autorizacion.sql"
"${pg[@]}" < "$release/sql/tests/periodos_linea_base.sql" > "$backup/linea-migrada.txt"
```

Compará `linea-migrada.txt` con la línea base de producción. Si una huella difiere, aplicá el criterio ensayado: mismo contenido con orden distinto es equivalente. Revisá aparte que cualquier familia retirada de las opciones esté fuera de los años publicados. Si cambian valores o falta una respuesta, detenete antes de importar. Medí las reconstrucciones con `migracion.txt` y los tamaños en ambas capturas. Usá los 17,047 s de la copia como referencia.

```bash
huellas() {
  grep -Fxq '=== Fin huellas de respuestas ===' "$1" || return 1
  awk -F'|' 'NF == 4 && $1 ~ /^(0|2025|2026)$/ && $4 ~ /^[a-f0-9]+$/ && length($4) == 64' "$1" |
    LC_ALL=C sort
}
huellas "$backup/linea-base.txt" > "$backup/huellas-antes.txt"
huellas "$backup/linea-migrada.txt" > "$backup/huellas-migradas.txt"
test -s "$backup/huellas-antes.txt" && test -s "$backup/huellas-migradas.txt"
diff -u "$backup/huellas-antes.txt" "$backup/huellas-migradas.txt" > "$backup/diferencias-migracion.diff" || [[ $? == 1 ]]
cat "$backup/diferencias-migracion.diff"
```

## 4. Simular e importar 2024

Usá el ETL versionado desde el paquete, con el área de datos bajo `/opt/compradata-uy/etl`. El adaptador de `psql` fija el ID del contenedor y usa su socket local. El archivo aprobado debe estar en `incoming`; si ya figura en `etl.etl_runs`, el importador gestiona el reintento sin volver a cargarlo. No borres el archivo archivado para forzar otra importación.

```bash
read -r -p 'Ruta absoluta del directorio de datos ETL: ' data
data=$(cd -- "$data" && pwd -P)
[[ $data == /opt/compradata-uy/etl || $data == /opt/compradata-uy/etl/* ]]
read -r -p 'Nombre exacto del snapshot de 2024 en incoming: ' snapshot
[[ $snapshot == "${snapshot##*/}" && -f "$data/incoming/$snapshot" ]]
read -r -p 'SHA-256 del snapshot validado: ' snapshot_sha
[[ $snapshot_sha =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$snapshot_sha" "$data/incoming/$snapshot" | sha256sum -c -

cat > "$backup/psql-prod" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
exec docker exec -i "${COMPRADATA_PROD_CONTAINER:?}" env -u PGOPTIONS -u PGSERVICE -u PGHOSTADDR \
  psql -h /var/run/postgresql -p 5432 -U compradata_bootstrap -d compradata "$@"
SH
chmod 700 "$backup/psql-prod"
etl() {
  [[ $("${pg[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()') == "$prod_id" ]]
  env -u PGSERVICE PGHOST=/var/run/postgresql PGDATABASE=compradata \
    COMPRADATA_PROD_CONTAINER="$pg_id" COMPRADATA_PSQL="$backup/psql-prod" \
    python3 "$release/scripts/update.py" "$@" --data-dir "$data" --file "$snapshot"
}

etl --status > "$backup/etl-estado-antes.json"
etl --dry-run | tee "$backup/etl-simulacion.jsonl"
```

Confirmá que el resultado corresponda al hash, año y destino esperados. Revisá `nuevo`, `modificado`, `sin_cambios`, `ausente`, `rechazado` y los rechazos sin OCID. El número de nuevos depende del contenido efectivo de producción. Una carga de 2024 puede modificar OCID existentes o incorporar eventos fechados en 2025–2026. La autorización de un año no congela datos publicados. Antes de `--apply`, ensayá ese plan sobre una copia del respaldo actualizado y compará solo las respuestas publicadas con `linea-migrada.txt`. Si cambia contenido, revisá y aprobá explícitamente ese impacto antes del `--apply` real. La huella se recalcula por destino; no copies el plan de la copia a producción. [Actualización manual OCDS](actualizacion_manual_ocds.md)

```bash
# Ejecutar solo con el plan de producción y el impacto revisados.
time etl --apply | tee "$backup/etl-aplicacion.jsonl"
etl --status > "$backup/etl-estado-despues.json"
"${pg[@]}" -v sha="$snapshot_sha" <<'SQL' | tee "$backup/etl-conciliacion.txt"
SELECT snapshot_year, result->'conteos' AS conteos, finished_at
FROM etl.etl_runs WHERE sha256 = :'sha';
SELECT classification, count(*) FROM etl.etl_changes
WHERE file_sha256 = :'sha' GROUP BY classification ORDER BY classification;
SELECT count(*) AS procedimientos FROM public.procedimientos;
SELECT count(*) AS materializaciones_pobladas FROM pg_matviews
WHERE schemaname = 'indicadores' AND ispopulated;
SQL
"${pg[@]}" -v test_year=2024 -v published=false < "$release/sql/tests/periodos_autorizacion.sql"
"${pg[@]}" < "$release/sql/tests/periodos_linea_base.sql" > "$backup/linea-poscarga.txt"
huellas "$backup/linea-poscarga.txt" > "$backup/huellas-poscarga.txt"
diff -u "$backup/huellas-migradas.txt" "$backup/huellas-poscarga.txt" > "$backup/diferencias-carga.diff" || [[ $? == 1 ]]
cat "$backup/diferencias-carga.diff"
```

Exigí una sola ejecución de bitácora para la huella, los conteos aprobados y 21 vistas pobladas. El ETL vuelve a calcular el plan antes de escribir, compara por OCID y registra el snapshot por SHA-256. Si confirma la base y falla el archivado, revisá la bitácora y repetí `--apply` sobre el mismo archivo pendiente para completar el archivado. Si falla la validación de contenido, detené la publicación. Conservá `linea-poscarga.txt` para separar el impacto de la carga del impacto de habilitar el período.

## 5. Habilitar 2024

Reutilizá los cuatro controles del bloque aprobado para la etapa 6: catálogo, conciliación de indicadores con vistas de eventos, conservación de totales anteriores y claves de negocio. Ejecutalos en la misma transacción que `CALL`, sustituyendo únicamente el destino por el clúster de producción verificado y utilizando el SHA aprobado de la bitácora. El DDL de corrección de fecha de la etapa 6 ya está en la migración y se omite aquí. Si la fecha de actualización de la fuente no está verificada, dejala vacía para guardar `NULL`.

La siguiente versión agrupa esos controles sin volver a inventariar las tablas:

```bash
read -r -p 'Fecha verificable de actualización de la fuente de 2024 (AAAA-MM-DD o vacío): ' source_date
[[ -z $source_date || $source_date =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
"${pg[@]}" -v prod="$prod_id" -v sha="$snapshot_sha" -v src_date="$source_date" <<'SQL' | tee "$backup/publicacion-2024.txt"
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '10min';
SELECT system_identifier::text = :'prod' AS destino FROM pg_control_system() \gset
\if :destino
\else
DO $$ BEGIN RAISE EXCEPTION 'Clúster distinto del aprobado'; END $$;
\endif
DO $$ BEGIN
  IF NOT pg_try_advisory_xact_lock(496843206) THEN RAISE EXCEPTION 'ETL o publicación en curso'; END IF;
END $$;
SELECT sha256 FROM etl.etl_runs WHERE sha256 = :'sha' AND snapshot_year = 2024 \gset
CREATE TEMP TABLE totales_previos ON COMMIT DROP AS
SELECT anio, (datos->'summary' - 'actualizacion_fuente') AS resumen, datos->'monthly' AS mensual
FROM (SELECT y.anio, compradata_api.obtener_indicadores_filtrados(y.anio) AS datos
      FROM (VALUES (2025),(2026)) y(anio)) q;

CALL publicacion.configurar_periodo(2024, true, 'Producción: plan y cobertura revisados',
                                     nullif(:'src_date','')::date, :'sha256');
SET LOCAL ROLE anon;
DO $$ BEGIN
  IF (SELECT array_agg((e->>'anio')::int ORDER BY (e->>'anio')::int)
      FROM jsonb_array_elements(compradata_api.obtener_periodos_habilitados()) e)
     IS DISTINCT FROM ARRAY[2024,2025,2026] THEN RAISE EXCEPTION 'Catálogo inesperado'; END IF;
END $$;
SELECT compradata_api.obtener_periodos_habilitados() AS catalogo;
RESET ROLE;

DO $$
DECLARE
  d jsonb := compradata_api.obtener_indicadores_filtrados(2024)->'summary';
  esperado jsonb;
BEGIN
  SELECT jsonb_build_array(
    (SELECT count(*) FROM indicadores.llamados WHERE fecha >= DATE '2024-01-01' AND fecha < DATE '2025-01-01'),
    (SELECT count(*) FROM indicadores.adjudicaciones WHERE fecha >= DATE '2024-01-01' AND fecha < DATE '2025-01-01'),
    (SELECT count(DISTINCT organismo_id) FROM indicadores.llamados WHERE fecha >= DATE '2024-01-01' AND fecha < DATE '2025-01-01'),
    (SELECT count(DISTINCT proveedor_id) FROM indicadores.proveedores WHERE fecha >= DATE '2024-01-01' AND fecha < DATE '2025-01-01')
  ) INTO esperado;
  IF jsonb_build_array(d->'llamados',d->'adjudicaciones',d->'organismos',d->'proveedores')
     IS DISTINCT FROM esperado THEN RAISE EXCEPTION 'Indicadores 2024 sin conciliar'; END IF;
  IF EXISTS (
      SELECT FROM totales_previos a
      CROSS JOIN LATERAL (SELECT compradata_api.obtener_indicadores_filtrados(a.anio) AS datos) p
      WHERE a.resumen IS DISTINCT FROM (p.datos->'summary' - 'actualizacion_fuente')
         OR a.mensual IS DISTINCT FROM p.datos->'monthly'
  ) THEN RAISE EXCEPTION 'Cambiaron los totales anteriores al publicar 2024'; END IF;
  IF EXISTS (
      SELECT FROM (VALUES
        ('public.procedimientos'::regclass, ARRAY['ocid']),
        ('public.llamados'::regclass, ARRAY['ocid']),
        ('public.adjudicaciones'::regclass, ARRAY['ocid','id_fuente']),
        ('public.adjudicaciones_proveedores'::regclass, ARRAY['ocid','adjudicacion_id','proveedor_id']),
        ('public.llamados_items'::regclass, ARRAY['ocid','ordinal']),
        ('public.adjudicaciones_items'::regclass, ARRAY['ocid','adjudicacion_id','ordinal'])
      ) e(relacion, columnas)
      WHERE NOT EXISTS (
        SELECT FROM pg_constraint c JOIN pg_index i ON i.indexrelid = c.conindid
        WHERE c.conrelid = e.relacion AND c.contype = 'p' AND c.convalidated
          AND i.indisunique AND i.indisvalid AND i.indisready AND i.indislive
          AND ARRAY(SELECT a.attname::text FROM unnest(c.conkey) WITH ORDINALITY k(attnum, pos)
                    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum
                    ORDER BY k.pos) = e.columnas
      )
  ) THEN RAISE EXCEPTION 'Una clave de negocio perdió su garantía de unicidad'; END IF;
  RAISE NOTICE 'Indicadores de 2024 conciliados: %; totales anteriores y seis claves conservados', esperado;
END $$;
COMMIT;
SQL
grep -Fxq COMMIT "$backup/publicacion-2024.txt"
```

## 6. PostgREST y Caddy

Recargá la caché de esquema del PostgREST actual. Probá primero por loopback. Como el esquema activo ya es `compradata_api`, no hace falta ampliar la lista de esquemas ni reiniciar PostgreSQL. Cambiá solo la ruta nueva en la lista de Caddy, validá el candidato dentro del contenedor y recargá. [Caché de esquema de PostgREST](https://docs.postgrest.org/en/stable/references/schema_cache.html) · [Validar y recargar Caddy](https://caddyserver.com/docs/command-line)

```bash
"${pg[@]}" -c "NOTIFY pgrst, 'reload schema';"
curl --fail -sS --retry 5 --retry-all-errors --retry-delay 1 --max-time 10 \
  -H 'Content-Type: application/json' -d '{}' \
  http://127.0.0.1:33000/rpc/obtener_periodos_habilitados | tee "$backup/catalogo-loopback.json"
python3 -c 'import json,sys; assert [r["anio"] for r in json.load(sys.stdin)] == [2026,2025,2024]' < "$backup/catalogo-loopback.json"

cmp -s "$caddyfile" "$backup/Caddyfile.original"
test "$(grep -Ec 'path_regexp .*obtener_opciones_globales\|' "$caddyfile")" = 1
if grep -q 'obtener_periodos_habilitados' "$caddyfile"; then exit 1; fi
sed '/path_regexp .*obtener_opciones_globales|/s/obtener_opciones_globales|/obtener_opciones_globales|obtener_periodos_habilitados|/' \
  "$caddyfile" > "$backup/Caddyfile.candidate"
diff -u "$backup/Caddyfile.original" "$backup/Caddyfile.candidate" || [[ $? == 1 ]]
candidate=$(docker exec "$caddy" mktemp /etc/caddy/periodos-candidate.XXXXXXXX)
docker cp "$backup/Caddyfile.candidate" "$caddy:$candidate"
docker exec "$caddy" caddy validate --config "$candidate" --adapter caddyfile
cat "$backup/Caddyfile.candidate" > "$caddyfile"
if ! docker exec "$caddy" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile; then
  cat "$backup/Caddyfile.original" > "$caddyfile"
  docker exec "$caddy" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
  exit 1
fi

api=https://compras-publicas-uy.duckdns.org
read -r -p 'Origen exacto del frontend de producción: ' frontend_origin
curl --fail -sS --max-time 30 -D "$backup/catalogo-https.headers" \
  -H "Origin: $frontend_origin" -H 'Content-Type: application/json' -d '{}' \
  "$api/rest/v1/rpc/obtener_periodos_habilitados" | tee "$backup/catalogo-https.json"
python3 -c 'import json,sys; assert [r["anio"] for r in json.load(sys.stdin)] == [2026,2025,2024]' < "$backup/catalogo-https.json"
curl --fail -sS -i --max-time 15 -X OPTIONS -H "Origin: $frontend_origin" \
  -H 'Access-Control-Request-Method: POST' -H 'Access-Control-Request-Headers: content-type' \
  "$api/rest/v1/rpc/obtener_periodos_habilitados" | tee "$backup/preflight.txt"
```

Confirmá `Access-Control-Allow-Origin` exacto y que el preflight permita `POST` y `Content-Type`. Si la nueva ruta o un sitio existente falla, restaurá el Caddyfile anterior y recargá antes de liberar el frontend. Conservá también el cambio de allowlist en `infra/vps/Caddyfile.example`, sin incluir la configuración privada.

```bash
for year in 2024 2026; do
  curl --fail -sS --max-time 30 -H 'Content-Type: application/json' \
    -d "{\"p_anio\":$year}" "$api/rest/v1/rpc/obtener_resumen" | tee "$backup/resumen-http-$year.json"
done
code=$(curl -sS --max-time 15 -o /dev/null -w '%{http_code}' \
  -H 'Content-Type: application/json' -d '{}' "$api/rest/v1/rpc/fechas_periodo")
[[ $code == 404 ]]
```

## 7. GitHub y Cloudflare Pages

Cuando exista autorización explícita de push y despliegue, revisá el diff desde la rama de entrega y publicala desde el worktree. Abrí el PR hacia la rama configurada para producción. Si Pages genera una vista previa, su origen debe cumplir la política CORS vigente. Para una comprobación previa desde un origen sin alcance CORS, usá el proxy local ya ensayado. No amplíes el origen público de forma genérica. [Integración Git y vistas previas](https://developers.cloudflare.com/pages/configuration/git-integration/)

```powershell
Set-Location ..\compradata-release-periodos
git status --short
git diff --check origin/main...HEAD
git diff --name-status origin/main...HEAD
# Tras revisar el commit y recibir autorización de push/despliegue:
git push -u origin release/periodos-dinamicos
```

Confirmá en Pages la raíz `frontend`, el comando `npm run build`, la salida `dist` y `VITE_API_URL=https://compras-publicas-uy.duckdns.org` en el entorno de producción. Hacé merge únicamente después de comprobar la RPC pública y CORS. Esperá un despliegue de producción exitoso para el commit aprobado y registrá su identificador. Conservá el despliegue anterior como punto de recuperación.

## 8. Comprobación y reversión

En el frontend publicado, verificá en una sesión nueva que el catálogo muestre 2026, 2025 y 2024, con el año habilitado más reciente por defecto. Seleccioná 2024, aplicá un filtro global, navegá entre indicadores y fichas y recargá para comprobar la preferencia guardada. Probá el selector en móvil y una consulta de 2025 o 2026. En la pestaña Red, confirmá que las llamadas usan la API aprobada y que la RPC de períodos y la consulta anual devuelven HTTP 200. Guardá el SHA del archivo, la huella del plan, los resultados de conciliación, tiempos y los identificadores de commit y despliegue junto con las evidencias privadas.

Para retirar 2024 rápidamente, conservá la migración y ejecutá el procedimiento existente. Su refresco es atómico y el frontend tomará la lista nueva al recargar. Los datos y la bitácora permanecen disponibles para una revisión interna.

```bash
"${pg[@]}" -c "CALL publicacion.configurar_periodo(2024,false,'Retiro operativo de 2024',NULL,NULL)"
"${pg[@]}" -v test_year=2024 -v published=false < "$release/sql/tests/periodos_autorizacion.sql"
```

Para un fallo de interfaz, usá **Rollback to this deployment** en Pages sobre el despliegue de producción anterior. Si hay que retirar la ruta nueva, restaurá únicamente el cambio de Caddy, tras comprobar que el archivo activo sigue siendo el candidato guardado. Si hubo otros cambios de Caddy desde la entrega, retirala mediante un diff sobre la configuración actual. [Reversión de Pages](https://developers.cloudflare.com/pages/configuration/rollbacks/)

```bash
cmp -s "$backup/Caddyfile.candidate" "$caddyfile"
cat "$backup/Caddyfile.original" > "$caddyfile"
docker exec "$caddy" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
docker exec "$caddy" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
```

La inversa completa se puede aplicar con `run_periods down true` y recarga de PostgREST **antes de importar 2024**, o después de una recuperación aprobada de la base a un estado previo a la carga. Si ya están los datos nuevos, la inversa por sí sola quita el control anual de las envolturas originales y puede volver consultables datos de años sin publicación. Para retirarlos de la API conservando la carga, usá el retiro anterior y mantené la migración. Si debés recuperar los datos previos al ETL, validá el dump y restauralo en otra instancia aislada, conciliá con `linea-base.txt` y revisá las escrituras posteriores antes de autorizar cualquier reemplazo. El rollback de Pages y SQL no revierte los registros importados.
