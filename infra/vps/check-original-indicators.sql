\set ON_ERROR_STOP on
\pset pager off
\if :{?rpc_schema}
\else
    \set rpc_schema public
\endif
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '90s';

SELECT current_database() = 'compradata' AND current_user = 'compradata_bootstrap'
       AND (SELECT system_identifier::text FROM pg_control_system()) = :'staging_id'
       AS staging_verified
\gset
\if :staging_verified
\else
    DO $$ BEGIN RAISE EXCEPTION 'Destino no confirmado como staging'; END $$;
\endif

SET LOCAL ROLE anon;

WITH matrix AS MATERIALIZED (
    SELECT *
    FROM jsonb_to_recordset(convert_from(decode(:'matrix_b64', 'base64'), 'UTF8')::jsonb)
         AS m(anio integer, fam integer, mod text)
), inputs AS MATERIALIZED (
    SELECT anio, fam, mod, nullif(fam, -1) AS p_familia, nullif(mod, '') AS p_modalidad
    FROM matrix
), compared AS MATERIALIZED (
    SELECT i.*, c.datos AS cache_json,
           :"rpc_schema".obtener_indicadores_filtrados(
               p_anio => i.anio,
               p_familia => i.p_familia,
               p_organismo => NULL::text,
               p_modalidad => i.p_modalidad,
               p_mes_desde => 1,
               p_mes_hasta => 12
           ) AS rpc_json
    FROM inputs i
    LEFT JOIN indicadores.cache_indicadores_amplios c USING (anio, fam, mod)
), checks AS (
    SELECT count(*) AS combinations,
           count(DISTINCT (anio, fam, mod)) AS unique_combinations,
           count(*) FILTER (WHERE anio = 2025) AS combinations_2025,
           count(*) FILTER (WHERE anio = 2026) AS combinations_2026,
           count(*) FILTER (WHERE fam IS NULL OR mod IS NULL) AS missing_keys,
           count(*) FILTER (WHERE cache_json IS NULL) AS cache_missing,
           count(*) FILTER (WHERE rpc_json IS NULL) AS rpc_missing,
           count(*) FILTER (WHERE fam = -1 AND p_familia IS NULL) AS familia_sin_seleccion,
           count(*) FILTER (WHERE mod = '' AND p_modalidad IS NULL) AS modalidad_sin_seleccion,
           count(*) FILTER (WHERE fam = -1 AND mod = ''
                            AND p_familia IS NULL AND p_modalidad IS NULL) AS ambos_sin_seleccion,
           count(*) FILTER (WHERE p_familia IS DISTINCT FROM
                                CASE WHEN fam = -1 THEN NULL ELSE fam END
                               OR p_modalidad IS DISTINCT FROM
                                CASE WHEN mod = '' THEN NULL ELSE mod END) AS argumentos_incorrectos,
           count(*) FILTER (WHERE rpc_json IS DISTINCT FROM cache_json) AS json_differences,
           count(*) FILTER (WHERE rpc_json::text IS DISTINCT FROM cache_json::text) AS text_differences
    FROM compared
), reference(block, expected) AS (
    VALUES
        ('buyers', '50e7a34b531e27197d94611f98b202e5'),
        ('categories', '62e40a7db5e7a53f9e8144b233961ad7'),
        ('categoryModalities', 'ccdafe2ee406a293aef46ee4d6f07d7d'),
        ('modalities', '5b33b4ac2fc3cb64e157fab66e72c2c5'),
        ('monthly', '4e26f1ac139c78310c746fb309901edb'),
        ('summary', '64d7cfea3efa3466a997850d3e2c1fd5'),
        ('suppliers', '405e770e73fcf73403e744cbce3534f9')
), blocks AS (
    SELECT c.anio, c.fam, c.mod, s.source, r.block, r.expected, s.payload -> r.block AS v
    FROM compared c
    CROSS JOIN reference r
    CROSS JOIN LATERAL (VALUES ('cache', c.cache_json), ('rpc', c.rpc_json)) AS s(source, payload)
), normalized AS (
    SELECT anio, fam, mod, source, block, expected, jsonb_typeof(v) AS source_type,
           CASE
               WHEN jsonb_typeof(v) = 'array' THEN (
                   SELECT coalesce(
                       jsonb_agg(e ORDER BY e::text COLLATE "C"),
                       '[]'::jsonb
                   )
                   FROM jsonb_array_elements(v) AS a(e)
               )
               ELSE v
           END AS normalizado
    FROM blocks
), digests AS (
    SELECT source, block, expected,
           count(*) FILTER (WHERE source_type =
               CASE WHEN block = 'summary' THEN 'object' ELSE 'array' END) AS valid_types,
           md5(string_agg(
               jsonb_build_array(anio,fam,mod,normalizado)::text,
               E'\n' ORDER BY anio,fam,mod COLLATE "C"
           )) AS actual
    FROM normalized
    GROUP BY source, block, expected
), summary AS (
    SELECT count(*) = 14 AND count(DISTINCT block) = 7
           AND coalesce(bool_and(valid_types = 220 AND actual = expected), false) AS hashes_match,
           jsonb_agg(to_jsonb(d) ORDER BY block, source) AS hashes
    FROM digests d
)
SELECT k.combinations = 220 AND k.unique_combinations = 220
       AND k.combinations_2025 = 111 AND k.combinations_2026 = 109
       AND k.missing_keys = 0 AND k.cache_missing = 0 AND k.rpc_missing = 0
       AND k.familia_sin_seleccion = 42 AND k.modalidad_sin_seleccion = 16
       AND k.ambos_sin_seleccion = 2 AND k.argumentos_incorrectos = 0
       AND k.json_differences = 0 AND k.text_differences = 0 AND s.hashes_match AS probe_ok,
       jsonb_pretty(jsonb_build_object(
           'rol', current_user,
           'verificaciones', to_jsonb(k),
           'hashes_coinciden', s.hashes_match,
           'hashes', s.hashes,
           'diferencias', (
               SELECT coalesce(jsonb_agg(jsonb_build_object(
                   'anio', c.anio, 'fam', c.fam, 'mod', c.mod,
                   'p_familia', c.p_familia, 'p_modalidad', c.p_modalidad,
                   'cache_ausente', c.cache_json IS NULL, 'rpc_ausente', c.rpc_json IS NULL,
                   'bloques_distintos', (
                       SELECT coalesce(jsonb_agg(key ORDER BY key COLLATE "C"), '[]'::jsonb)
                       FROM jsonb_object_keys(coalesce(c.cache_json, '{}'::jsonb)
                                           || coalesce(c.rpc_json, '{}'::jsonb)) AS keys(key)
                       WHERE (c.cache_json -> key)::text IS DISTINCT FROM (c.rpc_json -> key)::text
                   )
               ) ORDER BY c.anio, c.fam, c.mod COLLATE "C"), '[]'::jsonb)
               FROM compared c
               WHERE c.cache_json IS NULL OR c.rpc_json IS NULL
                  OR c.cache_json::text IS DISTINCT FROM c.rpc_json::text
           )
       )) AS probe_report
FROM checks k CROSS JOIN summary s
\gset

\echo :probe_report
ROLLBACK;

\if :probe_ok
\else
    DO $$ BEGIN RAISE EXCEPTION 'La prueba de solo lectura detectó diferencias'; END $$;
\endif
