# Publicación HTTPS de staging en el VPS

Plan para revisión. La auditoría se puede ejecutar manualmente por SSH antes de autorizar la activación. El DNS confirmado es `compras-publicas-uy.duckdns.org → 2.29.111.179`.

La auditoría encontró lecturas directas por columna y cuatro funciones adicionales ejecutables por `anon`. Completar el [endurecimiento de la API de staging](endurecimiento_api_staging.md) y sus pruebas antes de activar Caddy. Las comprobaciones de `public` que siguen corresponden al estado previo a ese cambio de esquema.

## Auditoría manual de solo lectura

Copiar `infra/vps/audit-anon.sql` a la sesión SSH. Ejecutar desde Bash en el VPS con el usuario que administra Docker.

```bash
pg=compradata-uy-staging-postgres-1
rest=compradata-uy-staging-postgrest-1
caddy=n8n-caddy-1
proxy=compradata-uy-staging_proxy
dbnet=compradata-uy-staging_database

docker inspect -f '{{.Name}} {{json .HostConfig.PortBindings}}{{range $k,$v := .NetworkSettings.Networks}} {{$k}}={{json $v.Aliases}}{{end}}' "$pg" "$rest" "$caddy"
docker network inspect -f '{{.Name}} internal={{.Internal}} {{range .Containers}}{{.Name}} {{end}}' "$proxy" "$dbnet"
docker inspect -f '{{range .Mounts}}{{println .Source .Destination}}{{end}}' "$caddy"
docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.service"}} {{index .Config.Labels "com.docker.compose.project.working_dir"}} {{index .Config.Labels "com.docker.compose.project.config_files"}}' "$caddy" "$rest"
docker exec "$caddy" caddy version
# Mostrar únicamente opciones no secretas del archivo de PostgREST.
docker exec "$rest" cat /run/secrets/postgrest_conf |
  sed -nE '/^[[:space:]]*db-(schemas|anon-role|extra-search-path|config)[[:space:]]*=/p'
# Listar claves de posibles overrides sin mostrar sus valores.
docker inspect -f '{{range .Config.Env}}{{println (index (split . "=") 0)}}{{end}}' "$rest" |
  sed -n '/^PGRST_/p'
docker exec -i "$pg" psql -X -v ON_ERROR_STOP=1 -U compradata_bootstrap -d compradata   < ./audit-anon.sql
docker exec "$pg" psql -X -U compradata_bootstrap -d compradata -v ON_ERROR_STOP=1   -c "SELECT r.rolname, s.setdatabase, a.setting FROM pg_db_role_setting s JOIN pg_roles r ON r.oid = s.setrole CROSS JOIN LATERAL unnest(s.setconfig) AS a(setting) WHERE r.rolname = 'compradata_authenticator' AND (s.setdatabase = 0 OR s.setdatabase = (SELECT oid FROM pg_database WHERE datname = current_database())) AND split_part(a.setting, '=', 1) IN ('pgrst.db_schemas','pgrst.db_anon_role','pgrst.db_extra_search_path','pgrst.db_pre_config');"
```

Confirmar la configuración efectiva de PostgREST si aparecen overrides o un hook de configuración, y resolver discrepancias antes de publicar. Validar `public` como esquema expuesto y `anon` como rol de solicitudes sin JWT. Si `cat` falta en la imagen, obtener la ruta de origen del montaje de ese archivo con `docker inspect` y aplicar el mismo filtro en el host.

- Las 16 firmas deben existir, con USAGE en su esquema y EXECUTE efectivo. Revisar las firmas adicionales en el inventario, incluidas sobrecargas de las rutas autorizadas. Las auxiliares de esquemas internos pueden ser necesarias para funciones SECURITY INVOKER. Resolver cualquier RPC adicional alcanzable en una ruta permitida antes de activar.
- Confirmar que el autenticador pueda asumir `anon` y que ninguno pueda asumir roles privilegiados. Revisar el acceso de `anon` a tablas base y columnas, escrituras, secuencias, creación de objetos y políticas RLS. Conservar la lectura de vistas y materializaciones requerida por las RPC.
- Revisar propietario, `search_path` vacío, referencias calificadas y cuerpo de las dos SECURITY DEFINER. El SQL informa permisos efectivos considerando herencia y PUBLIC. El inventario de relaciones incluye permisos de columna aun cuando el rol carezca de ese permiso sobre la relación completa.
- Confirmar que únicamente PostgREST esté en `staging_proxy` antes del cambio, con alias `postgrest`. La red de base debe ser interna y contener únicamente PostgreSQL y PostgREST. PostgreSQL debe carecer de bindings y PostgREST debe publicar 33000 solo en loopback. Confirmar que Caddy conserve `n8n_frontend` y los tres montajes registrados.

## Publicación HTTPS tras aprobación

El endurecimiento de staging está aplicado. Las 16 RPC pasaron la verificación HTTP, el frontend funcionó por túnel, las 220 combinaciones coincidieron y el respaldo de PostgreSQL está en `/root/compradata-activacion.dIzExSSW`.

### Red, HTTPS y CORS

Caddy conserva `n8n_frontend` y se incorpora a `compradata-uy-staging_proxy` mediante una edición persistente del manifiesto activo de n8n. La red ya existe y se declara externa para n8n. El candidato conserva las otras opciones de Compose y el script verifica esa diferencia sobre la configuración resuelta. Solo Caddy se recrea para adquirir la red, con una posible interrupción breve del tráfico que pasa por él. Tras verificar los sitios existentes y el upstream de PostgREST, se recarga el Caddyfile. PostgreSQL sigue en su red interna y PostgREST conserva su binding en `127.0.0.1:33000`. [Redes externas de Compose](https://docs.docker.com/reference/compose-file/networks/)

Caddy gestiona el certificado y la redirección HTTP a HTTPS del nuevo dominio. El bloque acepta POST y OPTIONS en las 16 rutas y elimina `/rest/v1` antes de pasar POST a PostgREST. Caddy responde OPTIONS localmente. Se permite CORS solo al origen público indicado al preparar el cambio. Para el sitio actual se usa `https://compras-publicas-uy.pages.dev`; si el navegador usa otro dominio canónico, introducir ese origen exacto. CORS autoriza `apikey` y `Content-Type`, sin credenciales de navegador. El resto de rutas y métodos HTTPS recibe 404. [HTTPS automático de Caddy](https://caddyserver.com/docs/automatic-https) · [Match de rutas](https://caddyserver.com/docs/caddyfile/matchers)

El sitio limita el cuerpo a 16 KiB y aplica 5 s para conectar al upstream y 30 s para recibir su encabezado de respuesta. El preflight no consume una conexión a PostgreSQL. Esos tiempos de Caddy no sustituyen un límite de ejecución por sentencia en PostgreSQL. La fase no agrega módulos ni un límite por IP. Confirmar la versión y los módulos del Caddy existente antes de evaluar un limitador por IP, y fijar un umbral a partir de tráfico y latencias medidos. Conservar los límites actuales de PostgREST y del contenedor durante esta fase. [Límite de cuerpo de Caddy](https://caddyserver.com/docs/caddyfile/directives/request_body) · [Transporte del proxy](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy)

### Transferencia y preparación

Ejecutar solo tras aprobación. Los scripts requieren Bash, Python 3, curl, Docker Compose y el cliente `wget` de la imagen Caddy. La preparación comprueba las redes y el Caddyfile original, almacena copias privadas de los manifiestos, su archivo de entorno si se usó, los archivos de configuración bajo `/etc/caddy` y el inventario de montajes. Los volúmenes de certificados y configuración de Caddy mantienen sus montajes. Importaciones externas y formatos Compose que no se puedan editar y verificar automáticamente detienen la preparación.

```powershell
$Repo = 'C:\Users\abald\OneDrive\Documentos\GitHub\compradata-uy'
$Vps = "$(Read-Host 'Usuario SSH del VPS')@2.29.111.179"
$Archivos = @('publish-https.sh', 'prepare-caddy-compose.py', 'Caddyfile.example') |
    ForEach-Object { Join-Path "$Repo\infra\vps" $_ }
scp.exe @Archivos "${Vps}:compradata-ensayo/"
if ($LASTEXITCODE -ne 0) { throw 'Falló la transferencia' }
```

En el VPS, confirmar que el registro A apunta a `2.29.111.179`, que un AAAA no dirige el tráfico a otro host y que 80 y 443 llegan a Caddy. Identificar la ruta exacta del manifiesto que contiene los bloques `services.caddy.networks` y `networks`. Introducir los sitios existentes servidos por Caddy, incluidos n8n y Hermes si corresponde. Si el Compose original especificó `--env-file`, exportar `N8N_COMPOSE_ENV_FILE` con la ruta absoluta antes de preparar.

```bash
docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' n8n-caddy-1
read -r -p 'Ruta absoluta del manifiesto activo que define Caddy: ' manifiesto
read -r -a sitios -p 'URLs de los sitios existentes, separadas por espacios: '
bash "$HOME/compradata-ensayo/publish-https.sh" prepare "$manifiesto" \
  https://compras-publicas-uy.pages.dev "${sitios[@]}"
```

Anotar el directorio privado de respaldo que imprime el script. La preparación compara la semántica de los dos Compose, verifica la configuración de Caddy original y candidata en el contenedor y comprueba los estados HTTP de los sitios existentes. La preparación no reinicia Caddy ni publica el sitio. Si falla el reconocimiento del manifiesto, compartir su estructura de redes para ajustar la edición.

### Activar y verificar

En el VPS, usar el respaldo generado por la preparación.

```bash
read -r -p 'Ruta del respaldo HTTPS: ' respaldo
bash "$HOME/compradata-ensayo/publish-https.sh" activate "$respaldo"
```

El script verifica integridad y ausencia de cambios en los archivos activos antes de aplicar. Recrea solo Caddy para sumar la red y valida los sitios existentes y el acceso a `postgrest:3000`. Luego recarga la configuración HTTPS, valida TLS desde el VPS y vuelve a probar los sitios previos. Un error de la activación inicia la reversión. Se puede repetir la validación local con el subcomando `verify` y el mismo respaldo.

Desde Windows o una máquina externa, usar los mismos tres archivos de la captura de staging. La comprobación valida el certificado con la confianza normal de Node, la redirección, los preflight para las 16 rutas, las respuestas, los 220 casos, los siete bloques, los 404 del proxy, la exclusión de esquemas internos, el límite de cuerpo y que un origen ajeno carezca de CORS. También comprobar fuera del VPS los sitios existentes.

```powershell
$Repo = 'C:\Users\abald\OneDrive\Documentos\GitHub\compradata-uy'
$Pruebas = Read-Host 'Carpeta de fixtures.json, matriz.json y baseline.json de staging'
node "$Repo\infra\vps\check-staging-rpc.mjs" https "$Pruebas\fixtures.json" "$Pruebas\matriz.json" "$Pruebas\baseline.json" https://compras-publicas-uy.pages.dev
if ($LASTEXITCODE -ne 0) { throw 'Falló la validación externa. Ejecutar rollback en el VPS.' }
```

### Rollback

Si falla la validación externa o se degrada un sitio existente, restaurar el Compose y Caddyfile originales desde el respaldo. El script verifica las sumas, comprueba la topología anterior y repite las pruebas de los sitios existentes. La base, PostgREST y los volúmenes de Caddy siguen en su despliegue actual.

```bash
read -r -p 'Ruta del respaldo HTTPS: ' respaldo
bash "$HOME/compradata-ensayo/publish-https.sh" rollback "$respaldo"
```

Conservar el respaldo en el VPS. Los cambios a Cloudflare Pages, Supabase y frontend de producción requieren una etapa aparte.
