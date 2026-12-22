\set ON_ERROR_STOP on
\pset pager off
BEGIN READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '30s';

SELECT current_database(), session_user, current_setting('server_version');
SELECT rolname, rolcanlogin, rolsuper, rolbypassrls, rolcreatedb, rolcreaterole,
       rolreplication, rolinherit,
       pg_has_role('compradata_reader', oid, 'USAGE') AS reader_hereda,
       pg_has_role('compradata_reader', oid, 'SET') AS reader_asume,
       pg_has_role('anon', oid, 'SET') AS anon_asume,
       pg_has_role('compradata_authenticator', oid, 'SET') AS api_asume
FROM pg_roles
WHERE pg_has_role('compradata_reader', oid, 'MEMBER')
   OR rolname IN ('anon','compradata_authenticator')
ORDER BY rolname;

SELECT datname, has_database_privilege('compradata_reader', oid, 'CONNECT') AS conexion,
       has_database_privilege('compradata_reader', oid, 'CREATE') AS crear,
       has_database_privilege('compradata_reader', oid, 'TEMP') AS temporal
FROM pg_database WHERE datname = current_database();

SELECT nspname, pg_get_userbyid(nspowner) AS propietario,
       has_schema_privilege('compradata_reader', oid, 'USAGE') AS uso,
       has_schema_privilege('compradata_reader', oid, 'CREATE') AS crear
FROM pg_namespace WHERE nspname !~ '^pg_' AND nspname <> 'information_schema';

SELECT c.oid::regclass AS relacion, c.relkind, pg_get_userbyid(c.relowner) AS propietario,
       c.relrowsecurity AS rls, c.relforcerowsecurity AS force_rls, c.reloptions,
       ARRAY(SELECT privilegio
             FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE',
                               'REFERENCES','TRIGGER','MAINTAIN']) AS permiso(privilegio)
             WHERE has_table_privilege('compradata_reader', c.oid, privilegio)) AS reader_relacion,
       ARRAY(SELECT a.attname || ':' || privilegio FROM pg_attribute a
             CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) AS permiso(privilegio)
             WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
               AND has_column_privilege('compradata_reader', c.oid, a.attnum, privilegio)
               AND NOT has_table_privilege('compradata_reader', c.oid, privilegio)
             ORDER BY a.attnum, privilegio) AS reader_columnas
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname !~ '^pg_' AND n.nspname <> 'information_schema'
  AND c.relkind IN ('r','p','v','m','f')
ORDER BY relacion;

SELECT c.oid::regclass AS secuencia,
       has_sequence_privilege('compradata_reader', c.oid, 'SELECT') AS leer,
       has_sequence_privilege('compradata_reader', c.oid, 'USAGE') AS uso,
       has_sequence_privilege('compradata_reader', c.oid, 'UPDATE') AS actualizar
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind = 'S' AND n.nspname !~ '^pg_';

SELECT p.oid::regprocedure AS ejecutable_por_reader, pg_get_userbyid(p.proowner) AS propietario,
       p.prosecdef AS security_definer
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname !~ '^pg_' AND n.nspname <> 'information_schema'
  AND has_schema_privilege('compradata_reader', n.oid, 'USAGE')
  AND has_function_privilege('compradata_reader', p.oid, 'EXECUTE')
ORDER BY 1;

SELECT * FROM pg_policies WHERE schemaname IN ('public', 'indicadores')
ORDER BY schemaname, tablename, policyname;

SELECT p.oid::regprocedure AS firma, pg_get_userbyid(p.proowner) AS propietario,
       p.prosecdef, p.provolatile, p.proconfig,
       CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(acl.grantee) END AS receptor,
       pg_get_userbyid(acl.grantor) AS otorgante, acl.is_grantable,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') AS ejecuta_authenticated
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) acl
WHERE n.nspname IN ('public', 'indicadores') AND acl.privilege_type = 'EXECUTE'
ORDER BY firma, receptor, otorgante;

SELECT c.oid::regclass AS tabla, a.attname AS columna,
       CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(acl.grantee) END AS receptor,
       pg_get_userbyid(acl.grantor) AS otorgante, acl.is_grantable
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
CROSS JOIN LATERAL aclexplode(a.attacl) acl
WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r','p','f')
  AND a.attnum > 0 AND NOT a.attisdropped AND acl.privilege_type = 'SELECT'
ORDER BY tabla, a.attnum, receptor;

-- Revisar definiciones desplegadas, incluidas ramas PL/pgSQL y auxiliares.
-- pg_depend por sí solo omite referencias de cuerpos almacenados como texto.
SELECT p.oid::regprocedure AS firma, pg_get_functiondef(p.oid) AS definicion
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('public','indicadores') AND p.prokind = 'f'
  AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR p.proowner = 'compradata_reader'::regrole)
ORDER BY firma;

SET LOCAL ROLE compradata_reader;
SELECT current_user, row_security_active('public.llamados') AS rls_llamados,
       row_security_active('public.llamados_items') AS rls_items;

-- Verificar las columnas de las SECURITY DEFINER con el rol propietario sin devolver filas.
SELECT ocid, id_fuente, descripcion FROM public.llamados LIMIT 0;
SELECT ocid, ordinal, codigo_articulo_fuente, descripcion, cantidad, unidad
FROM public.llamados_items LIMIT 0;
SELECT ocid, titulo, estado, modalidad_detalle, organismo_id, organismo,
       fecha, fecha_fin, familias, descripciones
FROM indicadores.cache_busqueda_llamados LIMIT 0;
SELECT ocid, id_fuente, fecha FROM indicadores.cache_filtro_adjudicaciones LIMIT 0;
SELECT ocid, id_fuente, proveedor_id, proveedor FROM indicadores.cache_filtro_proveedores LIMIT 0;
SELECT corte FROM indicadores.cache_corte_comparacion LIMIT 0;
ROLLBACK;
