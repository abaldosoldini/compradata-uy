\set ON_ERROR_STOP on
\if :{?isolated_system_id}
\else
    \set isolated_system_id ''
\endif
\if :{?apply}
\else
    \set apply false
\endif
\timing on

BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '10min';
SELECT set_config('compradata.isolated_system_id', :'isolated_system_id', true);

DO $$
BEGIN
    IF current_database() <> 'compradata' OR session_user <> 'compradata_bootstrap'
       OR (SELECT system_identifier::text FROM pg_control_system())
          IS DISTINCT FROM nullif(current_setting('compradata.isolated_system_id', true), '') THEN
        RAISE EXCEPTION 'Base de prueba no confirmada';
    END IF;
    IF NOT pg_try_advisory_xact_lock(496843206) THEN
        RAISE EXCEPTION 'Hay una importación u operación de publicación en curso';
    END IF;
END;
$$;

-- El DDL de recreación corresponde a las ACL y los índices inventariados en la copia.
DO $$
DECLARE
    item record;
BEGIN
    FOR item IN
        SELECT * FROM (VALUES
            ('cache_opciones_globales', NULL::text),
            ('cache_indicadores_amplios',
             'CREATE UNIQUE INDEX cache_indicadores_amplios_idx ON indicadores.cache_indicadores_amplios USING btree (anio, fam, mod)'),
            ('cache_busqueda_organismos',
             'CREATE UNIQUE INDEX cache_busqueda_organismos_scope ON indicadores.cache_busqueda_organismos USING btree (anio, fam, mod, organismo_id)')
        ) AS expected(nombre, indice)
    LOOP
        IF NOT EXISTS (
            SELECT FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'indicadores' AND c.relname = item.nombre AND c.relkind = 'm'
              AND c.relowner = 'compradata_bootstrap'::regrole AND c.relispopulated
              AND NOT EXISTS (
                  (SELECT acl::text FROM unnest(c.relacl) acl
                   EXCEPT SELECT unnest(ARRAY[
                       'compradata_bootstrap=arwdDxtm/compradata_bootstrap',
                       'anon=r/compradata_bootstrap', 'compras_publicas_uy_backend=r/compradata_bootstrap']))
                  UNION ALL
                  (SELECT unnest(ARRAY[
                       'compradata_bootstrap=arwdDxtm/compradata_bootstrap',
                       'anon=r/compradata_bootstrap', 'compras_publicas_uy_backend=r/compradata_bootstrap'])
                   EXCEPT SELECT acl::text FROM unnest(c.relacl) acl)
              )
              AND (SELECT coalesce(array_agg(pg_get_indexdef(i.indexrelid)), ARRAY[]::text[])
                   FROM pg_index i WHERE i.indrelid = c.oid)
                  = CASE WHEN item.indice IS NULL THEN ARRAY[]::text[] ELSE ARRAY[item.indice] END
              AND NOT EXISTS (SELECT FROM pg_index i WHERE i.indrelid = c.oid AND (NOT i.indisvalid OR NOT i.indisready))
        ) THEN
            RAISE EXCEPTION 'Cambió el propietario, ACL, estado o índice de indicadores.%', item.nombre;
        END IF;
    END LOOP;
END;
$$;
