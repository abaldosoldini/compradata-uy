\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
SELECT set_config('compradata.staging_system_identifier', :'staging_id', true);

DO $guard$
BEGIN
    IF current_database() <> 'compradata' OR session_user <> 'compradata_bootstrap'
       OR (SELECT system_identifier::text FROM pg_control_system()) <>
          current_setting('compradata.staging_system_identifier', true)
       OR nullif(current_setting('compradata.staging_system_identifier', true), '') IS NULL THEN
        RAISE EXCEPTION 'Destino no confirmado como staging';
    END IF;
    IF to_regnamespace('compradata_api') IS NOT NULL THEN
        RAISE EXCEPTION 'compradata_api ya existe';
    END IF;
END
$guard$;

\if :{?rehearse_matrix}
  \if :rehearse_matrix
    \set apply false
    \ir matrix-staging-before.sql
  \endif
\endif

CREATE TEMP TABLE allowed_rpc (signature text PRIMARY KEY) ON COMMIT DROP;
INSERT INTO allowed_rpc VALUES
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
    ('public.obtener_resumen(integer)');
CREATE TEMP TABLE excluded_rpc (signature text PRIMARY KEY) ON COMMIT DROP;
INSERT INTO excluded_rpc VALUES
    ('public.buscar_contrataciones(integer,text,text,integer,text,integer,integer)'),
    ('public.obtener_categorias(integer)'),
    ('public.obtener_comparacion_periodo(integer,integer)'),
    ('public.obtener_filtros(integer)');

CREATE TEMP TABLE base_columns (relation regclass, column_name name, PRIMARY KEY (relation, column_name))
ON COMMIT DROP;
INSERT INTO base_columns
SELECT relation::regclass, unnest(columns)::name
FROM (VALUES
    ('public.adjudicaciones', ARRAY['ocid','id_fuente','estado','fecha_adjudicacion']),
    ('public.adjudicaciones_proveedores', ARRAY['ocid','adjudicacion_id','proveedor_id']),
    ('public.catalogo_articulos', ARRAY['codigo','familia_codigo','familia']),
    ('public.llamados', ARRAY['ocid','titulo','estado','modalidad_detalle','fecha_inicio','fecha_fin']),
    ('public.llamados_items', ARRAY['ocid','catalogo_codigo','descripcion']),
    ('public.organismos', ARRAY['id','nombre']),
    ('public.procedimientos', ARRAY['ocid','organismo_id']),
    ('public.proveedores', ARRAY['id','nombre'])
) AS src(relation, columns);

CREATE TEMP TABLE undo (step bigint GENERATED ALWAYS AS IDENTITY, statement text NOT NULL)
ON COMMIT DROP;

DO $migration$
DECLARE
    item record;
    affected_role name;
    rollback_commands text[];
    arguments text;
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_roles r WHERE pg_has_role('anon', r.oid, 'MEMBER') AND r.rolname <> 'anon'
    ) OR pg_has_role('authenticated', 'anon', 'USAGE') THEN
        RAISE EXCEPTION 'La membresía de anon cambió';
    END IF;
    IF EXISTS (
        SELECT 1 FROM pg_roles r WHERE pg_has_role('compradata_reader', r.oid, 'MEMBER')
          AND (r.rolname <> 'compradata_reader' OR r.rolcanlogin OR r.rolsuper
               OR r.rolbypassrls OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication)
    ) OR pg_has_role('compradata_authenticator', 'compradata_reader', 'MEMBER') THEN
        RAISE EXCEPTION 'Revisar los atributos y las membresías del propietario SECURITY DEFINER';
    END IF;

    IF EXISTS (
        SELECT 1 FROM allowed_rpc a LEFT JOIN pg_proc p ON p.oid = to_regprocedure(a.signature)
        WHERE p.oid IS NULL OR p.prokind <> 'f' OR p.prorettype <> 'jsonb'::regtype
           OR p.proretset OR p.provariadic <> 0 OR p.proallargtypes IS NOT NULL
           OR p.provolatile <> 's' OR NOT has_function_privilege('anon', p.oid, 'EXECUTE')
           OR p.prosecdef IS DISTINCT FROM
               (p.proname IN ('buscar_llamados_explorador','obtener_detalle_llamado'))
           OR (p.prosecdef AND (p.proowner <> 'compradata_reader'::regrole
               OR NOT coalesce(p.proconfig @> ARRAY['search_path=""'], false)
               OR EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner)))
                          WHERE grantee = 0 AND privilege_type = 'EXECUTE')))
    ) THEN
        RAISE EXCEPTION 'Una firma autorizada difiere del inventario o del modelo de seguridad';
    END IF;

    IF EXISTS (
        SELECT 1 FROM base_columns b LEFT JOIN pg_attribute a
          ON a.attrelid = b.relation AND a.attname = b.column_name AND a.attnum > 0 AND NOT a.attisdropped
        WHERE a.attnum IS NULL OR NOT EXISTS (
            SELECT 1 FROM aclexplode(a.attacl) x
            WHERE x.grantee = 'anon'::regrole AND x.grantor = current_user::regrole
              AND x.privilege_type = 'SELECT' AND NOT x.is_grantable
        )
    ) THEN
        RAISE EXCEPTION 'Los grants de columna no coinciden con los grants directos esperados';
    END IF;

    FOR item IN SELECT * FROM base_columns ORDER BY relation::text, column_name LOOP
        EXECUTE format('REVOKE SELECT (%I) ON TABLE %s FROM anon RESTRICT',
                       item.column_name, item.relation);
        INSERT INTO undo(statement) VALUES
            (format('GRANT SELECT (%I) ON TABLE %s TO anon;', item.column_name, item.relation));
    END LOOP;

    FOR item IN
        SELECT e.signature, p.oid, p.proowner,
               EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner)))
                       WHERE grantee = 0 AND privilege_type = 'EXECUTE') AS public_execute,
               EXISTS (SELECT 1 FROM aclexplode(p.proacl)
                       WHERE grantee = 'anon'::regrole AND privilege_type = 'EXECUTE') AS anon_execute
        FROM excluded_rpc e LEFT JOIN pg_proc p ON p.oid = to_regprocedure(e.signature)
        ORDER BY e.signature
    LOOP
        IF item.oid IS NULL OR item.proowner <> current_user::regrole OR EXISTS (
            SELECT 1 FROM pg_proc p
            CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
            WHERE p.oid = item.oid AND x.grantee IN (0, 'anon'::regrole::oid)
              AND (x.grantor <> current_user::regrole OR x.is_grantable)
        ) THEN
            RAISE EXCEPTION 'ACL inesperada para %', item.signature;
        END IF;

        IF item.anon_execute THEN
            EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM anon RESTRICT', item.signature);
            INSERT INTO undo(statement) VALUES (format('GRANT EXECUTE ON FUNCTION %s TO anon;', item.signature));
        END IF;

        IF item.public_execute THEN
            EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC RESTRICT', item.signature);
            INSERT INTO undo(statement) VALUES (format('GRANT EXECUTE ON FUNCTION %s TO PUBLIC;', item.signature));
            -- Preservar acceso efectivo previo solo cuando se habría perdido por retirar PUBLIC.
            FOREACH affected_role IN ARRAY ARRAY['authenticated','compradata_reader']::name[] LOOP
                IF NOT has_function_privilege(affected_role, item.oid, 'EXECUTE') THEN
                    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %I', item.signature, affected_role);
                    INSERT INTO undo(statement) VALUES
                        (format('REVOKE EXECUTE ON FUNCTION %s FROM %I RESTRICT;', item.signature, affected_role));
                END IF;
            END LOOP;
        END IF;
    END LOOP;

    IF EXISTS (
        SELECT 1 FROM pg_class c
        WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r','p','f')
          AND has_any_column_privilege('anon', c.oid, 'SELECT')
    ) OR EXISTS (
        SELECT 1 FROM pg_proc p
        WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('anon', p.oid, 'EXECUTE')
          AND NOT EXISTS (SELECT 1 FROM allowed_rpc a WHERE to_regprocedure(a.signature) = p.oid)
    ) THEN
        RAISE EXCEPTION 'Persisten permisos efectivos inesperados';
    END IF;

    CREATE SCHEMA compradata_api AUTHORIZATION compradata_bootstrap;
    REVOKE ALL ON SCHEMA compradata_api FROM PUBLIC;
    GRANT USAGE ON SCHEMA compradata_api TO anon;
    INSERT INTO undo(statement) VALUES ('DROP SCHEMA compradata_api RESTRICT;');

    FOR item IN
        SELECT a.signature, p.oid, p.proname, p.pronargs
        FROM allowed_rpc a JOIN pg_proc p ON p.oid = to_regprocedure(a.signature)
        ORDER BY a.signature
    LOOP
        SELECT coalesce(string_agg(format('$%s', n), ', ' ORDER BY n), '')
        INTO arguments FROM generate_series(1, item.pronargs::integer) n;
        EXECUTE format('CREATE FUNCTION compradata_api.%I(%s) RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '''' RETURN public.%I(%s)',
                       item.proname, pg_get_function_arguments(item.oid), item.proname, arguments);
        EXECUTE format('REVOKE ALL ON FUNCTION compradata_api.%I(%s) FROM PUBLIC',
                       item.proname, oidvectortypes((SELECT proargtypes FROM pg_proc WHERE oid = item.oid)));
        EXECUTE format('GRANT EXECUTE ON FUNCTION compradata_api.%I(%s) TO anon',
                       item.proname, oidvectortypes((SELECT proargtypes FROM pg_proc WHERE oid = item.oid)));
        INSERT INTO undo(statement) VALUES (format('DROP FUNCTION compradata_api.%I(%s) RESTRICT;',
            item.proname, oidvectortypes((SELECT proargtypes FROM pg_proc WHERE oid = item.oid))));
    END LOOP;

    IF (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'compradata_api'::regnamespace
        AND has_function_privilege('anon', p.oid, 'EXECUTE')) <> 16 OR EXISTS (
        SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) acl
        WHERE p.pronamespace = 'compradata_api'::regnamespace
          AND acl.grantee NOT IN ('anon'::regrole::oid, p.proowner)
    ) THEN
        RAISE EXCEPTION 'La API no tiene exactamente 16 firmas ejecutables';
    END IF;
END
$migration$;

SET LOCAL ROLE anon;
SELECT public.obtener_resumen(2025) IS NOT DISTINCT FROM compradata_api.obtener_resumen(2025)
       AS resumen_coincide
\gset
RESET ROLE;
\if :resumen_coincide
\else
  DO $$ BEGIN RAISE EXCEPTION 'La envoltura cambió el resultado de resumen'; END $$;
\endif

\if :{?rehearse_matrix}
  \if :rehearse_matrix
    \ir matrix-staging-after.sql
  \endif
\endif

\if :{?prepare_rollback}
\else
  \set prepare_rollback false
\endif
\if :apply
  \set prepare_rollback true
\endif
\if :prepare_rollback
  \pset format unaligned
  \pset tuples_only on
  WITH rollback_script AS (
      SELECT -3::bigint AS position, '\set ON_ERROR_STOP on' AS statement UNION ALL
      SELECT -2, 'BEGIN; SET LOCAL search_path = pg_catalog; SET LOCAL lock_timeout = ''5s'';' UNION ALL
      SELECT -1, format(
          'DO $guard$ BEGIN IF current_database() <> %L OR session_user <> %L OR (SELECT system_identifier::text FROM pg_control_system()) <> %L THEN RAISE EXCEPTION ''Destino de rollback distinto''; END IF; END $guard$;',
          current_database(), session_user, (SELECT system_identifier::text FROM pg_control_system()))
      UNION ALL SELECT 1 + (SELECT max(step) FROM undo) - step, statement FROM undo
      UNION ALL SELECT 2147483647, 'COMMIT;'
  )
  SELECT statement FROM rollback_script ORDER BY position
  \g rollback-permisos-staging.sql
\endif

\if :apply
  \set rollback_matches `if cmp -s rollback-permisos-staging.sql rollback-verificado.sql; then echo true; else echo false; fi`
  \if :rollback_matches
  \else
    DO $$ BEGIN RAISE EXCEPTION 'Falta el SQL inverso verificado o el plan de reversión cambió'; END $$;
  \endif
  COMMIT;
\else
  \if :prepare_rollback
    SELECT statement FROM undo ORDER BY step DESC
    \gexec
    SELECT to_regnamespace('compradata_api') IS NULL
           AND NOT EXISTS (SELECT 1 FROM base_columns
               WHERE NOT has_column_privilege('anon', relation, column_name, 'SELECT'))
           AND NOT EXISTS (SELECT 1 FROM excluded_rpc
               WHERE NOT has_function_privilege('anon', to_regprocedure(signature), 'EXECUTE'))
           AS rollback_verified
    \gset
    \if :rollback_verified
      \echo SQL inverso verificado
    \else
      DO $$ BEGIN RAISE EXCEPTION 'El ensayo del SQL inverso no restauró los permisos previstos'; END $$;
    \endif
  \endif
  ROLLBACK;
\endif
