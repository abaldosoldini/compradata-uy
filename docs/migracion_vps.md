# Migración de Compras Públicas UY a un VPS

## Auditoría de origen

La consulta de catálogo en Supabase midió **609.228.467 bytes** con `pg_database_size`. El panel informa 625 MB. Son mediciones distintas y no se ha conciliado su alcance. La versión de origen es PostgreSQL 17.12. La auditoría se realizó por el conector de Supabase mediante consultas SELECT.

| Objetos | Cantidad | Total | Índices directos | TOAST con sus índices |
|---|---:|---:|---:|---:|
| Tablas en `public` | 9 | 330,4 MB | 133,8 MB | 0,07 MB |
| Vistas materializadas en `indicadores` | 21 | 266,5 MB | 83,6 MB | 0,53 MB |
| Otros objetos y espacio de la base | — | 12,4 MB | — | — |

Las dos columnas de desglose ya están incluidas en el total. `adjudicaciones_items` ocupa 121,8 MB y su clave primaria 45,3 MB. `cache_filtro_articulos` ocupa 82,1 MB. Las dos cachés de proveedores `cache_filtro_proveedores` y `cache_filtro_proveedores_dim` ocupan 71,1 MB entre ambas. Tienen proyecciones diferentes y la primera alimenta a la segunda. Eliminar materialización podría trasladar trabajo a las consultas públicas. El índice de `cache_filtro_articulos` acumula 39.316 escaneos en las estadísticas consultadas. No se hallaron pares de índices válidos equivalentes por sus claves, predicados, expresiones, método y opciones. La estimación de espacio recuperable **demostrado** es 0 MB. Un ensayo con una copia restaurada puede medir compactación y proyecciones más estrechas.

Las 21 vistas materializadas están pobladas, pertenecen a `postgres` y permiten SELECT a `anon`. Sus nombres coinciden con el script de refresco, que respeta las 14 dependencias directas detectadas entre materializaciones. Las nueve tablas de origen tienen RLS habilitado y `anon` carece de SELECT directo. Hay seis vistas ordinarias en `indicadores`. Las funciones `buscar_llamados_explorador` y `obtener_detalle_llamado` son SECURITY DEFINER. Antes de exponerlas, revisar propietario, `search_path`, accesos efectivos y resultados como `anon`. Las cadenas de refresco incluyen adjudicaciones → artículos/opciones, proveedores y adjudicaciones → dimensión de proveedores, y dimensión de proveedores → indicadores amplios.

El origen tiene `plpgsql`, `pg_stat_statements`, `uuid-ossp`, `pgcrypto` y `supabase_vault`. La búsqueda de dependencias directas de relaciones y vistas en el catálogo no encontró referencias a esas extensiones. Tampoco se encontraron referencias textuales a `auth.`, `storage.`, `vault.` o `extensions.` en las funciones examinadas. Confirmar extensiones, ACL y dependencias transitivas con el listado y el SQL generado por el respaldo antes de fijar el destino. PostgreSQL 17 mantiene la misma versión mayor durante la primera restauración.

El frontend usa la ruta `POST /rest/v1/rpc/<función>`, JSON y la cabecera pública `apikey`. Las 16 funciones referenciadas son `buscar_llamados_explorador`, `buscar_organismos_filtrados`, `buscar_proveedores_filtrados`, `obtener_articulos_adjudicados`, `obtener_articulos_filtrados`, `obtener_detalle_llamado`, `obtener_evolucion_mensual`, `obtener_indicadores_filtrados`, `obtener_modalidades`, `obtener_modalidades_por_rubro`, `obtener_opciones_globales`, `obtener_perfil_organismo`, `obtener_perfil_proveedor`, `obtener_ranking_organismos`, `obtener_ranking_proveedores` y `obtener_resumen`. Verificar llamadas activas y de respaldo en la comparación de API. La clave pública del navegador no otorga privilegios en el VPS. Validar CORS y OPTIONS desde el origen de Cloudflare Pages.

## Capacidad y decisiones de instalación

La estimación preliminar de 2024 agrega 214 MB escalando el ensayo local por filas. Si las vistas materializadas crecieran también un 56 %, añadirían hasta unos 150 MB bajo ese supuesto. Usar **0,82–0,98 GB** como escenario de planificación para 2024–2026, sujeto al ensayo y al alcance real de las cachés. Un lote futuro comparable podría requerir otros 0,2–0,4 GB de espacio persistente. Para la prueba, mantener **8 GB libres al comenzar** en el filesystem del volumen Docker y el del respaldo si son distintos. Este margen contempla imágenes, una copia, un dump de tránsito, refrescos, WAL y temporales. Los 23 GB informados dan margen si corresponden a ese almacenamiento. Conservar respaldos fuera del VPS.

La inspección manual del responsable confirmó Ubuntu 26.04.1 LTS ARM64, 2 vCPU, 3,7 GiB de RAM con 1,7 GiB disponibles, 2 GiB de swap, 23 GB libres, Docker 29.9.1 y Compose 5.6.0. El host comparte recursos con Hermes Desktop, Hermes Gateway, n8n, PostgreSQL de n8n y Caddy. Caddy ocupa 80 y 443. El sistema tiene actualizaciones y un reinicio pendientes. La instalación no depende de reiniciar ni de instalar paquetes del sistema. El acceso SSH automatizado sigue rechazando la autenticación disponible.

Preparar `/opt/compradata-uy` para el proyecto Compose `compradata-uy-staging`. Colocar sus manifiestos y el archivo de opciones allí. Mantener `/opt/compradata-uy/secrets` privado y comprobar que el proceso de cada contenedor pueda leer el secreto que tiene montado. Usar un volumen Docker propio, una red de base interna y PostgREST en `127.0.0.1:33000`. PostgreSQL no publica 5432. Confirmar que 33000 esté libre antes de levantar el proyecto. Verificar los manifiestos Linux ARM64 y fijar sus digests antes de descargar las imágenes. Caddy y los contenedores existentes quedan fuera de la primera prueba.

| Servicio | Tope de RAM | Tope de CPU | Parámetros iniciales |
|---|---:|---:|---|
| PostgreSQL 17 | 768 MiB | 1 vCPU | 20 conexiones, `shared_buffers=160MB`, `effective_cache_size=384MB`, `work_mem=4MB`, `hash_mem_multiplier=1`, `maintenance_work_mem=64MB`, dos workers de autovacuum de 32 MB |
| PostgREST | 192 MiB | 0,25 vCPU | Pool de cuatro conexiones |

El máximo combinado de los dos contenedores es 960 MiB y 1,25 vCPU. Con los 1,7 GiB disponibles informados, el margen aritmético inicial es de unos 0,76 GiB antes de la actividad adicional del host. Los límites de memoria más swap se igualan a los de RAM para estos contenedores. `work_mem` se aplica por nodo de ejecución y `effective_cache_size` es una estimación para el planificador. El paralelismo de consultas y mantenimiento arranca deshabilitado. El límite de temporales del ejecutor es 2 GB por proceso y no cuenta tablas temporales explícitas. `max_wal_size=1GB` es un objetivo de checkpoints.

Restaurar con un solo proceso y con PostgREST detenido. Durante la prueba de importación y los refrescos, correr una operación pesada a la vez, fuera de picos de n8n. Medir memoria del host, swap, espacio libre, WAL, reinicios de contenedores y latencia de los servicios existentes. Detener la prueba si la RAM disponible cae por debajo de 512 MiB de forma sostenida, si crece la actividad de swap o si se degrada un servicio residente. Revisar esos umbrales antes de ajustar límites. Medir de nuevo con PostgREST y sus cuatro conexiones durante la validación de RPC.

El script de roles propone `anon` sin inicio de sesión para las RPC públicas, un autenticador con acceso únicamente a ese rol, un rol separado de importación y un administrador de arranque exclusivo de la operación. Conservar los nombres de roles necesarios para restaurar ACL. Habilitar LOGIN para el autenticador y el importador después de asignar sus contraseñas. Otorgar al importador acceso a tablas, bitácora y mantenimiento de vistas según las necesidades del importador. Validar en PostgreSQL 17 el privilegio MAINTAIN para REFRESH y el acceso a tablas con RLS. Las credenciales administrativas quedan fuera de la API.

## Respaldo y restauración

1. Configurar en la sesión de Windows `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER` y un `PGSSLMODE` que exija TLS. El script usa `PGPASSWORD` si está disponible o solicita la contraseña con entrada oculta y la mantiene en el entorno del proceso solo durante la conexión y el dump. También admite un servicio libpq seleccionado mediante `PGSERVICE`.
2. Ejecutar `.\infra\vps\backup-supabase.ps1` desde esa sesión. El script verifica la conexión y toma un dump custom de `public` e `indicadores`, incluye `etl` si existe, comprueba el inventario y guarda el SHA-256 en `%LOCALAPPDATA%\CompraDataUY\backups`. Usar `-PgBin` con los binarios PostgreSQL 17 si están disponibles. La versión 18 instalada puede generar el archivo, pero su restauración a 17 debe pasar la prueba antes del traslado. Conservar el inventario de roles sin contraseñas y revisar dependencias externas. Un dump por esquema no arrastra esas dependencias. Un TOC válido no sustituye una restauración.
3. Tras la autorización, iniciar solo PostgreSQL en el proyecto Compose de prueba. Aplicar `roles.sql` a una base vacía y reconciliar roles y extensiones con el inventario. Restaurar el archivo con `pg_restore --no-owner --exit-on-error --single-transaction --dbname=compradata` dentro de la instancia de prueba con el rol de restauración. Auditar y reasignar propietarios y privilegios al destino, especialmente para las funciones SECURITY DEFINER. Mantener un propietario de aplicación sin login. Verificar que el listado restaure las 21 materializaciones en orden de dependencia y ensayar el refresco del repositorio.
4. Contrastar conteos, claves, restricciones referenciales, huellas de datos y definiciones contra el origen. Comparar resultados JSON de las RPC de 2025 y 2026 para año, meses, filtros combinados, paginación y ausencia de datos. Probar acceso denegado a tablas base, CORS y llamadas con el encabezado público actual. Medir latencias y presión sobre CPU, disco, RAM y WAL durante consultas y refresco. Ejecutar la simulación del importador en la copia con archivos separados y comprobar el destino antes de cada comando.
5. Tras validar la restauración, iniciar PostgREST y probarlo en loopback, desde el host o a través de un túnel SSH. El proyecto base funciona sin tocar Caddy. La fase posterior de [publicación HTTPS](#publicación-https-de-la-api) tiene sus propios requisitos de topología, permisos y autorización. Mantener el sitio actual apuntando a Supabase durante toda la prueba.

### Secuencia de instalación para autorización

1. Verificar el respaldo, su SHA-256 y la restauración local a PostgreSQL 17. Acordar una ventana de baja carga con acceso al VPS.
2. Copiar la configuración a `/opt/compradata-uy`, comprobar espacio y puerto 33000, validar el Compose y confirmar las imágenes ARM64 con `docker buildx imagetools inspect` o una inspección equivalente del manifiesto.
3. Desde el directorio del proyecto, validar con `docker compose --env-file .env -f compose.yaml config --quiet` y arrancar solamente `postgres` con `docker compose --env-file .env -f compose.yaml up -d postgres`. Preparar roles, restaurar y comparar contra Supabase.
4. Desde Linux, cargar los roles con `docker compose exec -T postgres psql -X -U compradata_bootstrap -d compradata -v ON_ERROR_STOP=1 < roles.sql` y restaurar con `docker compose exec -T postgres pg_restore -U compradata_bootstrap -d compradata --no-owner --exit-on-error --single-transaction < observatorio.dump`. Estos comandos usan el socket del contenedor y no requieren publicar 5432. Aplicar los ajustes de permisos que surjan del inventario.
5. Arrancar `postgrest` en loopback solo después de verificar datos y permisos. Comparar las RPC y los indicadores. La publicación por Caddy, el cambio de frontend y la carga de 2024 requieren decisiones posteriores.

## Recuperación y reversión

Mantener un respaldo lógico cifrado fuera del VPS, registrar su SHA-256, conservar el inventario de roles y probar periódicamente la restauración a un volumen nuevo. Acordar frecuencia y retención según la pérdida de datos y el tiempo de recuperación aceptables. Restaurar antes de redirigir tráfico. Si se cancela la prueba, ejecutar `docker compose -p compradata-uy-staging stop postgrest postgres` desde `/opt/compradata-uy` y conservar su volumen y archivos de respaldo. Si más adelante se publica por Caddy, guardar previamente una copia de su configuración y restaurar ese bloque en caso de reversión. Mantener Supabase disponible para revertir el destino de la API. Si hubo cargas desde el corte, conciliar los snapshots y la bitácora antes de revertir para preservar los cambios.

## Publicación HTTPS de la API

El operador reportó que el PostgREST restaurado responde en `127.0.0.1:33000`, que los siete bloques de indicadores coinciden con Supabase para las 220 combinaciones y que el frontend funcionó contra el VPS por un túnel SSH. El cambio de ordenamiento determinista está registrado en `3390842`. La salida a HTTPS conserva este despliegue y mantiene Cloudflare Pages apuntando a Supabase hasta superar la prueba pública.

[Plan de publicación HTTPS](publicacion_https_vps.md) con la topología inspeccionada, la auditoría manual, la configuración propuesta y el rollback.

## Referencias

- [Parámetros de recursos en PostgreSQL 17](https://www.postgresql.org/docs/17/runtime-config-resource.html)
- [Imagen oficial de PostgreSQL](https://hub.docker.com/_/postgres/tags?name=17)
- [Imagen oficial de PostgREST 16.8 para ARM64](https://github.com/orgs/PostgREST/packages/container/postgrest/1738064948?tag=v16.8)
- [Patrones de configuración de Caddy](https://caddyserver.com/docs/caddyfile/patterns)
- [HTTPS automático en Caddy](https://caddyserver.com/docs/automatic-https)
- [Respaldos lógicos en Supabase](https://supabase.com/docs/guides/platform/backups)
