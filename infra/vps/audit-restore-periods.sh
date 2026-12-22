#!/usr/bin/env bash
set -euo pipefail
umask 077

# Run on the VPS as an existing user with access to Docker.
# Optional arguments: database role and database name.
if (( $# > 2 )); then
  printf 'Uso: bash audit-restore-periods.sh [rol] [base]\n' >&2
  exit 2
fi

container=compradata-restore-test
role=${1:-compradata_bootstrap}
database=${2:-compradata}
if [[ ! $role =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ || ! $database =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ ]]; then
  printf 'Indicá un nombre de rol y de base, sin cadenas de conexión.\n' >&2
  exit 2
fi

# Pin the exact running container ID and use only its local PostgreSQL socket.
target=$(docker container inspect --format '{{if and .State.Running (eq .Name "/compradata-restore-test")}}{{.Id}}{{end}}' "$container")
if [[ ! $target =~ ^[a-f0-9]{64}$ ]]; then
  printf 'No se encontró el contenedor aislado en ejecución.\n' >&2
  exit 1
fi

report=$(mktemp ./compradata-inventario.XXXXXXXX.txt)
if ! docker exec -i -e PGCLIENTENCODING=UTF8 "$target" env -u PGOPTIONS -u PGSERVICE -u PGHOSTADDR \
    psql -X -w --host=/var/run/postgresql --port=5432 --username="$role" --dbname="$database" \
    --set=ON_ERROR_STOP=1 --pset=pager=off --pset=linestyle=unicode \
    > "$report" <<'SQL'
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

\echo '=== Destino: compradata-restore-test / metadatos PostgreSQL ==='
SELECT current_database() AS base, session_user AS rol,
       current_setting('server_version') AS version,
       current_setting('transaction_read_only') AS solo_lectura,
       transaction_timestamp() AT TIME ZONE 'UTC' AS fecha_utc;

\echo '=== Esquemas y ACL ==='
SELECT nspname AS esquema, pg_get_userbyid(nspowner) AS propietario,
       coalesce(nspacl, acldefault('n', nspowner)) AS acl
FROM pg_namespace WHERE nspname IN ('public','indicadores','compradata_api','etl')
ORDER BY nspname;

\echo '=== Roles y membresías ==='
SELECT rolname, rolcanlogin, rolsuper, rolbypassrls, rolcreatedb, rolcreaterole,
       rolreplication, rolinherit
FROM pg_roles WHERE rolname !~ '^pg_' ORDER BY rolname;

SELECT granted.rolname AS rol_otorgado, member.rolname AS miembro,
       pg_get_userbyid(m.grantor) AS otorgante, m.admin_option,
       to_jsonb(m)->>'inherit_option' AS opcion_heredar,
       to_jsonb(m)->>'set_option' AS opcion_asumir
FROM pg_auth_members m JOIN pg_roles granted ON granted.oid = m.roleid
JOIN pg_roles member ON member.oid = m.member
ORDER BY 1, 2, 3;

\echo '=== Vistas, materializaciones, tablas base y ACL ==='
SELECT c.oid::regclass AS relacion, c.relkind AS tipo, pg_get_userbyid(c.relowner) AS propietario,
       CASE WHEN c.relkind = 'm' THEN c.relispopulated END AS poblada,
       c.relrowsecurity AS rls, c.relforcerowsecurity AS rls_forzada,
       coalesce(c.relacl, acldefault('r', c.relowner)) AS acl
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public','indicadores','compradata_api','etl')
  AND c.relkind IN ('v','m','r','p')
ORDER BY n.nspname, c.relname;

SELECT c.oid::regclass AS relacion, a.attname AS columna, a.attacl AS acl
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public','indicadores','compradata_api','etl')
  AND a.attnum > 0 AND NOT a.attisdropped AND a.attacl IS NOT NULL
ORDER BY n.nspname, c.relname, a.attnum;

SELECT c.oid::regclass AS relacion, r.rolname,
       has_schema_privilege(r.oid, n.oid, 'USAGE') AS uso_esquema,
       has_table_privilege(r.oid, c.oid, 'SELECT') AS lee_relacion,
       has_any_column_privilege(r.oid, c.oid, 'SELECT') AS lee_alguna_columna
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN pg_roles r
WHERE n.nspname IN ('public','indicadores','compradata_api','etl')
  AND c.relkind IN ('v','m','r','p')
  AND r.rolname IN ('anon','authenticated','compradata_reader','compradata_authenticator')
ORDER BY n.nspname, c.relname, r.rolname;

\echo '=== Dependencias directas registradas, salientes y entrantes ==='
WITH objetos AS (
    SELECT 'pg_class'::regclass AS clase, c.oid
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname IN ('public','indicadores','compradata_api','etl') AND c.relkind IN ('v','m')
    UNION ALL
    SELECT 'pg_proc'::regclass, p.oid
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public','indicadores','compradata_api') AND p.prokind IN ('f','p')
), aristas AS (
    SELECT DISTINCT CASE WHEN r.oid IS NOT NULL THEN 'pg_class'::regclass::oid ELSE d.classid END AS clase,
           coalesce(r.ev_class, d.objid) AS objeto,
           d.refclassid AS clase_ref, d.refobjid AS objeto_ref, d.deptype
    FROM pg_depend d
    LEFT JOIN pg_rewrite r ON d.classid = 'pg_rewrite'::regclass AND r.oid = d.objid
    WHERE d.classid IN ('pg_class'::regclass,'pg_proc'::regclass,'pg_rewrite'::regclass,
                        'pg_trigger'::regclass,'pg_constraint'::regclass)
      AND d.refclassid IN ('pg_class'::regclass,'pg_proc'::regclass)
)
SELECT pg_describe_object(a.clase, a.objeto, 0) AS dependiente,
       pg_describe_object(a.clase_ref, a.objeto_ref, 0) AS dependencia, a.deptype AS tipo
FROM aristas a
WHERE (a.clase, a.objeto) <> (a.clase_ref, a.objeto_ref)
  AND (EXISTS (SELECT FROM objetos o WHERE (o.clase, o.oid) = (a.clase, a.objeto))
    OR EXISTS (SELECT FROM objetos o WHERE (o.clase, o.oid) = (a.clase_ref, a.objeto_ref)))
ORDER BY 1, 2, 3;

\echo '=== Índices de vistas materializadas y tablas del proyecto ==='
SELECT c.oid::regclass AS relacion, i.indexrelid::regclass AS indice,
       pg_get_userbyid(ix.relowner) AS propietario, i.indisunique AS unico,
       i.indisvalid AS valido, i.indisready AS listo,
       CASE WHEN definition.ddl ~* '(password|passwd|secret|token|api[_-]?key|://|private key|vault)'
            THEN '[definición omitida por marcador sensible]' ELSE definition.ddl END AS definicion
FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
JOIN pg_class ix ON ix.oid = i.indexrelid JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL (SELECT pg_get_indexdef(i.indexrelid) AS ddl) definition
WHERE n.nspname IN ('public','indicadores','compradata_api','etl') AND c.relkind IN ('m','r','p')
ORDER BY n.nspname, c.relname, ix.relname;

\echo '=== Políticas RLS (expresiones con marcador sensible omitidas) ==='
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       CASE WHEN qual ~* '(password|passwd|secret|token|api[_-]?key|://|private key|vault)'
            THEN '[omitida]' ELSE qual END AS condicion,
       CASE WHEN with_check ~* '(password|passwd|secret|token|api[_-]?key|://|private key|vault)'
            THEN '[omitida]' ELSE with_check END AS comprobacion
FROM pg_policies WHERE schemaname IN ('public','indicadores','compradata_api','etl')
ORDER BY schemaname, tablename, policyname;

\echo '=== Funciones de aplicación y ACL ==='
SELECT p.oid::regprocedure AS firma, pg_get_userbyid(p.proowner) AS propietario,
       l.lanname AS lenguaje, p.prosecdef AS security_definer, p.provolatile AS volatilidad,
       p.pronargdefaults AS cantidad_defaults,
       ARRAY(SELECT setting FROM unnest(p.proconfig) AS cfg(setting)
             WHERE setting ~ '^(search_path|statement_timeout|lock_timeout|row_security)=') AS ajustes,
       coalesce(p.proacl, acldefault('f', p.proowner)) AS acl,
       has_schema_privilege(r.oid, n.oid, 'USAGE') AND
         has_function_privilege(r.oid, p.oid, 'EXECUTE') AS ejecutable_anon
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace JOIN pg_language l ON l.oid = p.prolang
LEFT JOIN pg_roles r ON r.rolname = 'anon'
WHERE n.nspname IN ('public','indicadores','compradata_api') AND p.prokind IN ('f','p')
  AND NOT EXISTS (SELECT FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass
                  AND d.objid = p.oid AND d.deptype = 'e')
ORDER BY n.nspname, p.oid::regprocedure::text;

\echo '=== Definiciones efectivas y líneas candidatas a restricciones temporales ==='
\x on
WITH definiciones AS (
    SELECT c.oid::regclass::text AS objeto, pg_get_viewdef(c.oid, true) AS ddl
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname IN ('public','indicadores','compradata_api','etl') AND c.relkind IN ('v','m')
    UNION ALL
    SELECT p.oid::regprocedure::text, pg_get_functiondef(p.oid)
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public','indicadores','compradata_api') AND p.prokind IN ('f','p')
      AND NOT EXISTS (SELECT FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass
                      AND d.objid = p.oid AND d.deptype = 'e')
), seguras AS (
    SELECT objeto, CASE WHEN ddl ~* '(password|passwd|secret|token|api[_-]?key|://|private key|vault|current_setting\(|set_config\()'
                        THEN NULL ELSE ddl END AS ddl
    FROM definiciones
)
SELECT objeto, coalesce(ddl, '[definición omitida por marcador sensible]') AS definicion,
       (SELECT string_agg(numero || ' | ' || trim(linea), E'\n' ORDER BY numero)
        FROM regexp_split_to_table(ddl, E'\n') WITH ORDINALITY AS x(linea, numero)
        WHERE linea ~* '(^|[^[:alnum:]_])((19|20)[0-9]{2}|p_anio|make_date|date_trunc|current_date|current_timestamp|now|extract|fecha_release|corte)([^[:alnum:]_]|$)') AS lineas_temporales
FROM seguras ORDER BY objeto;
\x off

\echo '=== Verificación de las 16 firmas esperadas en compradata_api ==='
\echo 'Comprueba catálogo y acceso del rol. No invoca RPC ni comprueba HTTP/Caddy.'
WITH esperadas(firma) AS (
    VALUES ('buscar_llamados_explorador(integer,text,text,integer,text,boolean,integer,integer)'),
           ('buscar_organismos_filtrados(integer,text,integer,text,text)'),
           ('buscar_proveedores_filtrados(integer,text,integer,text,text)'),
           ('obtener_articulos_adjudicados(integer,text,text,integer,integer)'),
           ('obtener_articulos_filtrados(integer,integer,text,text,text,integer,integer)'),
           ('obtener_detalle_llamado(integer,text)'), ('obtener_evolucion_mensual(integer)'),
           ('obtener_indicadores_filtrados(integer,integer,text,text,integer,integer)'),
           ('obtener_modalidades(integer)'), ('obtener_modalidades_por_rubro(integer)'),
           ('obtener_opciones_globales()'), ('obtener_perfil_organismo(integer,text,integer,text,text)'),
           ('obtener_perfil_proveedor(integer,text,integer,text,text)'),
           ('obtener_ranking_organismos(integer,integer)'),
           ('obtener_ranking_proveedores(integer,integer)'), ('obtener_resumen(integer)')
), candidatas AS (
    SELECT firma, to_regprocedure('compradata_api.' || firma) AS api,
           to_regprocedure('public.' || firma) AS interna
    FROM esperadas
), comprobadas AS (
    SELECT c.firma, p.oid IS NOT NULL AS existe,
           p.prokind = 'f' AND p.prorettype = 'jsonb'::regtype AND NOT p.proretset AS devuelve_jsonb,
           NOT p.prosecdef AND p.provolatile = 's' AS invoker_stable,
           has_schema_privilege(r.oid, p.pronamespace, 'USAGE') AND
             has_function_privilege(r.oid, p.oid, 'EXECUTE') AS acceso_anon,
           NOT EXISTS (SELECT FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) acl
                       WHERE acl.grantee = 0 AND acl.privilege_type = 'EXECUTE') AS sin_execute_public,
           q.oid IS NOT NULL AND p.proargnames IS NOT DISTINCT FROM q.proargnames
             AND p.pronargdefaults = q.pronargdefaults
             AND pg_get_expr(p.proargdefaults, 0) IS NOT DISTINCT FROM pg_get_expr(q.proargdefaults, 0)
               AS argumentos_coinciden,
           EXISTS (SELECT FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid
                   AND d.refclassid = 'pg_proc'::regclass AND d.refobjid = q.oid) AS dependencia_interna
    FROM candidatas c LEFT JOIN pg_proc p ON p.oid = c.api LEFT JOIN pg_proc q ON q.oid = c.interna
    LEFT JOIN pg_roles r ON r.rolname = 'anon'
)
SELECT *, count(*) FILTER (WHERE existe AND devuelve_jsonb AND invoker_stable AND acceso_anon
       AND sin_execute_public AND argumentos_coinciden AND dependencia_interna) OVER () AS conformes_de_16
FROM comprobadas ORDER BY firma;

\echo '=== Todos los objetos accesibles a anon en el esquema API (incluye extras) ==='
SELECT 'rutina' AS tipo, p.oid::regprocedure::text AS objeto
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace CROSS JOIN pg_roles r
WHERE n.nspname = 'compradata_api' AND r.rolname = 'anon'
  AND has_schema_privilege(r.oid, n.oid, 'USAGE') AND has_function_privilege(r.oid, p.oid, 'EXECUTE')
UNION ALL
SELECT 'relacion', c.oid::regclass::text
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace CROSS JOIN pg_roles r
WHERE n.nspname = 'compradata_api' AND r.rolname = 'anon' AND c.relkind IN ('v','m','r','p','f')
  AND has_schema_privilege(r.oid, n.oid, 'USAGE') AND has_any_column_privilege(r.oid, c.oid, 'SELECT')
ORDER BY 1, 2;

ROLLBACK;
\echo '=== FIN DEL INVENTARIO ==='
SQL
then
  printf 'La auditoría falló. El informe parcial queda en %s\n' "$report" >&2
  exit 1
fi

printf 'Informe completo: %s\n' "$report"
