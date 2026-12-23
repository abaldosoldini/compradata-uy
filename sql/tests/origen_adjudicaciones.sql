\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '60s';
SET LOCAL ROLE anon;

-- Staging: reconcile against the actual API (no writes) for all published
-- years, and for a populated family, organization, modality and empty scope.
DO $$
DECLARE
    y integer;
    f integer;
    o text;
    m text;
    scope record;
    result jsonb;
    expected bigint;
    actual bigint;
BEGIN
    FOR y IN SELECT (p->>'anio')::integer
        FROM jsonb_array_elements(compradata_api.obtener_periodos_habilitados()) p
    LOOP
        SELECT a.familias[1],a.organismo_id,a.modalidad_detalle INTO f,o,m
        FROM indicadores.cache_filtro_adjudicaciones a
        WHERE a.fecha>=make_date(y,1,1) AND a.fecha<make_date(y+1,1,1)
          AND cardinality(a.familias)>0 AND a.organismo_id IS NOT NULL
          AND nullif(a.modalidad_detalle,'') IS NOT NULL
        LIMIT 1;

        FOR scope IN SELECT * FROM (VALUES
            (NULL::integer,NULL::text,NULL::text),
            (f,NULL,NULL),(NULL,o,NULL),(NULL,NULL,m),(f,o,m),
            (NULL,'__fixture_origen_sin_resultados__',NULL)
        ) AS s(familia,organismo,modalidad)
        LOOP
            result := compradata_api.obtener_origen_adjudicaciones(y,scope.familia,scope.organismo,scope.modalidad);
            SELECT coalesce(sum((r->>'adjudicaciones')::bigint),0) INTO actual
            FROM jsonb_array_elements(result) r;
            IF scope.familia IS NULL AND scope.organismo IS NULL AND scope.modalidad IS NULL THEN
                expected := (compradata_api.obtener_resumen(y)->>'adjudicaciones')::bigint;
            ELSE
                expected := (compradata_api.obtener_indicadores_filtrados(y,scope.familia,scope.organismo,scope.modalidad)->'summary'->>'adjudicaciones')::bigint;
            END IF;
            IF actual IS DISTINCT FROM expected THEN
                RAISE EXCEPTION 'Total distinto en % (%): % vs %', y, scope, actual, expected;
            END IF;
            IF EXISTS (
                SELECT 1 FROM jsonb_array_elements(result) r
                GROUP BY r->'anio_llamado' HAVING count(*)>1
            ) THEN RAISE EXCEPTION 'Años duplicados en %', y; END IF;
        END LOOP;
        RAISE NOTICE 'Año %: totales y filtros coinciden', y;
    END LOOP;

    SELECT g INTO y FROM generate_series(1900,9999) g
    WHERE NOT indicadores.periodo_publicado(g) LIMIT 1;
    IF y IS NOT NULL THEN
        BEGIN
            PERFORM compradata_api.obtener_origen_adjudicaciones(y);
            RAISE EXCEPTION 'Período no publicado aceptado: %', y;
        EXCEPTION WHEN SQLSTATE 'PT403' THEN NULL;
        END;
    END IF;
END $$;
ROLLBACK;
