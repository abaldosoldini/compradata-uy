\set ON_ERROR_STOP on
\pset pager off
BEGIN READ ONLY;
SET LOCAL statement_timeout = '30s';

SELECT current_database(), session_user, current_setting('server_version');

SELECT rolname, rolcanlogin, rolsuper, rolcreatedb, rolcreaterole,
       rolreplication, rolbypassrls, rolinherit,
       pg_has_role('anon', oid, 'USAGE') AS anon_hereda,
       pg_has_role('anon', oid, 'SET') AS anon_puede_asumir,
       pg_has_role('compradata_authenticator', oid, 'USAGE') AS api_hereda,
       pg_has_role('compradata_authenticator', oid, 'SET') AS api_puede_asumir
FROM pg_roles
WHERE rolname IN ('anon', 'compradata_authenticator')
   OR pg_has_role('anon', oid, 'MEMBER')
   OR pg_has_role('compradata_authenticator', oid, 'MEMBER')
ORDER BY rolname;

SELECT rolname,
       has_database_privilege(oid, current_database(), 'CONNECT') AS conexion,
       has_database_privilege(oid, current_database(), 'CREATE') AS crear,
       has_database_privilege(oid, current_database(), 'TEMP') AS temporal
FROM pg_roles WHERE rolname IN ('anon', 'compradata_authenticator');

SET LOCAL ROLE anon;
SELECT current_user, session_user;

SELECT nspname, has_schema_privilege(oid, 'USAGE') AS uso,
       has_schema_privilege(oid, 'CREATE') AS crear
FROM pg_namespace
WHERE nspname !~ '^pg_' AND nspname <> 'information_schema'
ORDER BY nspname;

WITH autorizadas(firma) AS (
    VALUES
        ('public.buscar_llamados_explorador(integer,text,text,integer,text,boolean,integer,integer)'),
        ('public.buscar_organismos_filtrados(integer,text,integer,text,text)'),
        ('public.buscar_proveedores_filtrados(integer,text,integer,text,text)'),
        ('public.obtener_articulos_adjudicados(integer,text,text,integer,integer)'),
        ('public.obtener_articulos_filtrados(integer,integer,text,text,text,integer,integer)'),
        ('public.obtener_detalle_llamado(integer,text)'),
        ('public.obtener_evolucion_mensual(integer)'),
        ('public.obtener_indicadores_filtrados(integer,integer,text,text,integer,integer)'),
        ('public.obtener_modalidades(integer)'),
        ('public.obtener_modalidades_por_rubro(integer)'),
        ('public.obtener_opciones_globales()'),
        ('public.obtener_perfil_organismo(integer,text,integer,text,text)'),
        ('public.obtener_perfil_proveedor(integer,text,integer,text,text)'),
        ('public.obtener_ranking_organismos(integer,integer)'),
        ('public.obtener_ranking_proveedores(integer,integer)'),
        ('public.obtener_resumen(integer)')
)
SELECT firma, p.oid IS NOT NULL AS existe, pg_get_function_arguments(p.oid) AS argumentos,
       has_schema_privilege(p.pronamespace, 'USAGE') AS uso_esquema,
       has_function_privilege(p.oid, 'EXECUTE') AS ejecutar,
       pg_get_userbyid(p.proowner) AS propietario,
       p.prosecdef AS security_definer, p.provolatile AS volatilidad,
       ARRAY(SELECT ajuste FROM unnest(p.proconfig) AS ajustes(ajuste)
             WHERE ajuste LIKE 'search_path=%') AS search_path
FROM autorizadas a
LEFT JOIN pg_proc p ON p.oid = to_regprocedure(a.firma) AND p.prokind = 'f'
ORDER BY firma;

-- Incluye sobrecargas, funciones adicionales de public y auxiliares de otros esquemas.
SELECT n.nspname, p.oid::regprocedure AS firma, p.prokind,
       pg_get_userbyid(p.proowner) AS propietario, p.prosecdef AS security_definer,
       p.provolatile AS volatilidad,
       ARRAY(SELECT ajuste FROM unnest(p.proconfig) AS ajustes(ajuste)
             WHERE ajuste LIKE 'search_path=%') AS search_path
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname !~ '^pg_' AND n.nspname <> 'information_schema'
  AND has_schema_privilege(n.oid, 'USAGE') AND has_function_privilege(p.oid, 'EXECUTE')
ORDER BY n.nspname, firma;

SELECT n.nspname, c.relname, c.relkind, pg_get_userbyid(c.relowner) AS propietario,
       c.relrowsecurity AS rls, c.relforcerowsecurity AS force_rls,
       CASE WHEN c.relkind IN ('r', 'p') THEN row_security_active(c.oid) END AS rls_activa,
       has_schema_privilege(n.oid, 'USAGE') AS uso_esquema,
       ARRAY(SELECT permiso FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE',
             'TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) AS permisos(permiso)
             WHERE has_table_privilege(c.oid, permiso)) AS permisos_relacion,
       ARRAY(SELECT a.attname || ':' || permiso
             FROM pg_attribute a CROSS JOIN
                  unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) AS permisos(permiso)
             WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
               AND has_column_privilege(c.oid, a.attnum, permiso)
               AND NOT has_table_privilege(c.oid, permiso)
             ORDER BY a.attnum, permiso) AS permisos_solo_columna
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r','p','v','m','f') AND n.nspname !~ '^pg_'
  AND n.nspname <> 'information_schema'
ORDER BY n.nspname, c.relname;

SELECT n.nspname, c.relname,
       has_schema_privilege(n.oid, 'USAGE') AS uso_esquema,
       has_sequence_privilege(c.oid, 'SELECT') AS leer,
       has_sequence_privilege(c.oid, 'USAGE') AS uso,
       has_sequence_privilege(c.oid, 'UPDATE') AS actualizar
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind = 'S' AND n.nspname !~ '^pg_'
ORDER BY n.nspname, c.relname;

SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_policies WHERE schemaname !~ '^pg_' ORDER BY schemaname, tablename, policyname;

SELECT pg_get_functiondef(to_regprocedure(firma))
FROM (VALUES ('public.buscar_llamados_explorador(integer,text,text,integer,text,boolean,integer,integer)'),
             ('public.obtener_detalle_llamado(integer,text)')) AS definiciones(firma);

SELECT jsonb_typeof(public.obtener_resumen(2025)) AS tipo_resumen;
ROLLBACK;
