# Endurecimiento de la API de staging

Propuesta para revisión. El resultado previo identificó 25 permisos de columna sobre ocho tablas, cuatro funciones adicionales de `public` ejecutables por `anon` y dos funciones `SECURITY DEFINER` propiedad de `compradata_reader`. La salida disponible informa el propietario y el cuerpo de esas dos funciones. La auditoría pendiente comprobará sus ACL y los permisos efectivos del propietario.

## Dependencias por RPC

Los nombres abreviados en la tabla pertenecen a `indicadores` y las relaciones son materializaciones. El rol que ejecuta cada cuerpo requiere `USAGE` sobre sus esquemas y `SELECT` sobre las relaciones o columnas consultadas. Las llamadas auxiliares requieren `EXECUTE`. La capa `compradata_api` añade `USAGE` de ese esquema y `EXECUTE` de sus 16 funciones para `anon`. Los cuerpos de `public` conservan sus firmas y privilegios originales en las rutas autorizadas.

| RPC | Rol del cuerpo | Relaciones y funciones |
| --- | --- | --- |
| `buscar_llamados_explorador` | `compradata_reader` | `cache_busqueda_llamados`. `public.llamados` requiere `ocid`, `id_fuente`, `descripcion`. |
| `buscar_organismos_filtrados` | `anon` | `cache_busqueda_organismos` y `public.obtener_opciones_globales()`. La versión anterior usa `cache_busqueda_llamados` y `cache_filtro_adjudicaciones` en lugar de `cache_busqueda_organismos`. |
| `buscar_proveedores_filtrados` | `anon` | `cache_filtro_proveedores_dim`. |
| `obtener_articulos_adjudicados` | `anon` | `cache_articulos_adjudicados`. |
| `obtener_articulos_filtrados` | `anon` | Ruta anual con `cache_indicadores_amplios`, `cache_articulos_adjudicados` y `cache_catalogo_familias`. Ruta selectiva o sin caché con `obtener_articulos_directos`, que lee `cache_filtro_adjudicaciones` y `cache_filtro_articulos`. |
| `obtener_detalle_llamado` | `compradata_reader` | `cache_busqueda_llamados`, `cache_filtro_adjudicaciones`, `cache_filtro_proveedores`, `cache_corte_comparacion`. En `public.llamados`, `ocid`, `id_fuente`, `descripcion`. En `public.llamados_items`, `ocid`, `ordinal`, `codigo_articulo_fuente`, `descripcion`, `cantidad`, `unidad`. |
| `obtener_evolucion_mensual` | `anon` | `cache_evolucion_mensual`. |
| `obtener_indicadores_filtrados` | `anon` | Ruta anual con `cache_indicadores_amplios`. Ruta filtrada o sin caché con `obtener_indicadores_directos`, que lee `cache_busqueda_llamados`, `cache_filtro_adjudicaciones`, `cache_filtro_proveedores_dim`, `cache_filtro_categorias` y `cache_corte_comparacion`. |
| `obtener_modalidades` | `anon` | `cache_modalidades`. |
| `obtener_modalidades_por_rubro` | `anon` | `cache_modalidades_por_rubro`. |
| `obtener_opciones_globales` | `anon` | `cache_opciones_globales`. |
| `obtener_perfil_organismo` | `anon` | `cache_busqueda_llamados`, `cache_filtro_adjudicaciones`, `cache_filtro_proveedores_dim` y `public.obtener_opciones_globales()`. |
| `obtener_perfil_proveedor` | `anon` | `cache_filtro_proveedores_dim` y `public.obtener_opciones_globales()`. |
| `obtener_ranking_organismos` | `anon` | `cache_organismos`. |
| `obtener_ranking_proveedores` | `anon` | `cache_proveedores`. |
| `obtener_resumen` | `anon` | `cache_resumen_anual`, `cache_corte_comparacion` y `fechas_periodo`, que lee `cache_fechas_mensuales`. |

Contrastar esta tabla con las definiciones desplegadas que imprime `audit-reader.sql`. Las dependencias de refresco de las materializaciones pertenecen al rol de mantenimiento y no requieren lectura de tablas base por `anon` durante la consulta. El inventario anterior incluye 21 materializaciones y seis vistas ordinarias con `SELECT` para `anon`. Se conservan sus ACL en esta migración. Revisar aparte las vistas y cachés sobrantes antes de reducir permisos internos.

## Cambios y criterio de aprobación

- Retirar los permisos directos por columna de `anon` en `adjudicaciones`, `adjudicaciones_proveedores`, `catalogo_articulos`, `llamados`, `llamados_items`, `organismos`, `procedimientos` y `proveedores`. Se espera que el otorgante sea `compradata_bootstrap`. La migración aborta si el origen difiere o queda `SELECT` efectivo sobre una tabla base de `public`, incluso por columna. Preserva las políticas existentes, incluidas `consulta_publica` y `lectura_interna`.
- Retirar `EXECUTE` de `anon` para `buscar_contrataciones`, `obtener_categorias`, `obtener_comparacion_periodo` y `obtener_filtros`. Retirar también `EXECUTE` de `PUBLIC` en esas cuatro firmas si existe. Si esa era la única vía de acceso de `authenticated` o `compradata_reader`, otorgar explícitamente el mismo acceso a ese rol y registrar su inversa. Esta excepción conserva permisos efectivos. Revisar con el inventario de roles y ACL cualquier otro consumidor de las cuatro funciones antes de autorizar. [REVOKE en PostgreSQL 17](https://www.postgresql.org/docs/17/sql-revoke.html)
- Usar `compradata_api` como único esquema HTTP. Mantener `public` como esquema de implementación evita mover funciones que se invocan entre sí y preserva las llamadas SQL existentes a las firmas autorizadas. Cada función de API delega en una firma calificada mediante un cuerpo SQL analizado al crearse. Es `SECURITY INVOKER`, conserva nombres de argumentos y valores predeterminados, y devuelve el mismo JSON. La lista de Caddy puede seguir como filtro adicional cuando se autorice HTTPS. Mantener solo `public` expuesto exigiría seguir controlando por ACL cualquier relación o función futura. [CREATE FUNCTION de PostgreSQL 17](https://www.postgresql.org/docs/17/sql-createfunction.html) · [Esquemas de PostgREST](https://docs.postgrest.org/en/stable/references/api/schemas.html)

La migración no altera las dos funciones originales `SECURITY DEFINER` ni los permisos sobre sus tablas para `compradata_reader`. Para aprobar, confirmar que el propietario tenga `NOLOGIN`, carezca de atributos y membresías privilegiadas y ejerza RLS bajo su rol. Revisar sus permisos sobre relaciones, columnas y secuencias, las definiciones SQL estáticas con referencias calificadas, `search_path` vacío y las ACL de las dos funciones. El acceso previsto es de sus propietarios, `anon` y `authenticated` si su concesión previa está justificada. Si el propietario tiene permisos innecesarios o falta acceso a las columnas o políticas requeridas, documentar la corrección específica antes de ejecutar la migración.

## Auditoría y línea base

Ejecutar tras autorización desde el VPS de staging, usando el contenedor identificado en la inspección. Los scripts se leen desde el directorio local al shell SSH.

```bash
set -euo pipefail
umask 077
pg=compradata-uy-staging-postgres-1
rest=compradata-uy-staging-postgrest-1
work=$(mktemp -d "$HOME/compradata-permisos.XXXXXXXX")
psql_cmd=(docker exec -i "$pg" psql -X -v ON_ERROR_STOP=1 -U compradata_bootstrap -d compradata)
"${psql_cmd[@]}" < audit-anon.sql > "$work/anon-antes.txt"
"${psql_cmd[@]}" < audit-reader.sql > "$work/reader-antes.txt"
docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.project.config_files"}}' "$pg" "$rest"
docker inspect -f '{{range .Mounts}}{{println .Source .Destination}}{{end}}' "$rest"
staging_id=$("${psql_cmd[@]}" -Atc 'SELECT system_identifier FROM pg_control_system()')
printf '%s\n' "$staging_id" > "$work/staging-id.txt"
docker exec "$pg" pg_dump -U compradata_bootstrap -d compradata --schema-only > "$work/esquema-antes.sql"
```

Comprobar el proyecto, el identificador del clúster de staging, la fuente del montaje `/run/secrets/postgrest_conf` y los overrides de configuración. Confirmar que el servicio de staging solo atienda el contrato anónimo. Si existen consumidores HTTP con JWT, revisar su contrato antes de cambiar el esquema expuesto. Guardar una copia privada del archivo de PostgREST y del manifiesto activo si contiene overrides, preservando permisos. Mantener disponible el respaldo lógico completo ya previsto. La copia del esquema sirve para inspeccionar ACL y objetos. El rollback generado es la vía de reversión para esta migración.

Antes de cambiar los permisos, ejecutar desde el VPS o desde la estación local mediante el túnel SSH existente en loopback. El archivo de fixtures contiene cadenas JSON con las claves `ocid`, `organismo`, `proveedor`, `textoOrganismo` y `textoProveedor`. Elegir en 2025 un OCID con artículos y proveedores, un organismo con artículos adjudicados, un proveedor con adjudicaciones y términos que los encuentren. Usar la matriz histórica exacta en formato JSON, como arreglo ordenado de 220 objetos de parámetros de `obtener_indicadores_filtrados`.

```bash
node check-staging-rpc.mjs capture fixtures.json matriz-220.json baseline.json
```

Conservar el mismo snapshot, fixtures, orden de la matriz y artefacto de referencia durante toda la comprobación. El script requiere una versión de Node con `JSON.rawJSON` y acceso al loopback de staging. Calcula SHA-256 por bloque sobre la secuencia de las 220 respuestas, ordena las claves de los objetos, mantiene el orden de los arrays y conserva los literales numéricos. Si se quieren contrastar los literales de los hashes históricos, hace falta su artefacto y su método exacto de serialización. El comparador preparado valida igualdad entre staging antes y después con su propia serialización reproducible.

## Ensayo, activación y pruebas

### Ensayo de las 220 combinaciones por RPC con rollback obligatorio

Para este ensayo, usar `rehearse-staging.sql`. Ejecuta primero la auditoría de `compradata_reader` y después fuerza `apply=false`. En un único snapshot `REPEATABLE READ`, carga la matriz CSV, guarda las 220 respuestas de la función original y aplica provisionalmente la migración. Consulta luego `compradata_api.obtener_indicadores_filtrados` para las 220 combinaciones con `SET LOCAL ROLE anon`. Comprueba igualdad del JSONB completo, incluido el orden original de los arrays. `fam=-1` y `mod=""` pasan como `NULL`; los meses son 1 a 12. El ensayo termina con `ROLLBACK` y se conecta directamente a PostgreSQL. PostgREST sigue usando su configuración activa.

Copiar desde Windows `matriz-indicadores.csv` del directorio temporal y los cinco SQL indicados al directorio de trabajo de la sesión SSH de staging. Usar el identificador confirmado del clúster. El CSV debe quedar en el directorio de trabajo de psql porque `\copy` lo lee como archivo del cliente.

```bash
set -euo pipefail
umask 077
pg=compradata-uy-staging-postgres-1
docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$pg"
staging_id=$(docker exec "$pg" psql -X -U compradata_bootstrap -d compradata -Atc 'SELECT system_identifier FROM pg_control_system()')
job=$(docker exec "$pg" mktemp -d /tmp/compradata-ensayo.XXXXXXXX)
for file in rehearse-staging.sql audit-reader.sql harden-staging.sql matrix-staging-before.sql matrix-staging-after.sql matriz-indicadores.csv; do
  docker cp "./$file" "$pg:$job/$file"
done
docker exec -w "$job" "$pg" psql -X -U compradata_bootstrap -d compradata \
  -v ON_ERROR_STOP=1 -v staging_id="$staging_id" -f rehearse-staging.sql 2>&1 |
  tee ensayo-permisos-staging.txt
```

La salida informa coincidencias exactas, claves de combinaciones con diferencias y los siete MD5 para la RPC original, la nueva y la referencia. La serialización histórica ordena cada array con `jsonb_agg(e ORDER BY e::text COLLATE "C")`, conserva los arrays vacíos como `[]` mediante `COALESCE`, serializa cada fila con `jsonb_build_array(anio,fam,mod,normalizado)::text` y concatena las filas con un salto de línea, ordenadas por `anio,fam,mod COLLATE "C"`. Los controles de cantidad y tipo usan el valor anterior a la normalización. Se exigen las 14 coincidencias con referencia. El ensayo también compara las dos RPC `SECURITY DEFINER` bajo `anon` usando un llamado real del explorador e informa las tablas base legibles y el conteo de funciones ejecutables por esquema. Cualquier desacuerdo en los hashes conserva el error del ensayo después del rollback.

### Activación posterior

Usar los [comandos de activación y rollback de staging](activacion_api_staging.md). El procedimiento genera y ensaya el SQL inverso antes de aplicar, conserva los respaldos y detalla las pruebas HTTP y del frontend.
