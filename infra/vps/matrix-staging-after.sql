SET LOCAL ROLE anon;
SELECT current_user AS rol_rpc_nueva;
INSERT INTO pg_temp.rehearsal_responses (phase, anio, fam, mod, response)
SELECT 'nueva', anio, fam, mod,
       compradata_api.obtener_indicadores_filtrados(anio, nullif(fam, -1), NULL, nullif(mod, ''), 1, 12)
FROM pg_temp.rehearsal_matrix;

WITH explorer AS MATERIALIZED (
    SELECT public.buscar_llamados_explorador(2025, p_limite => 1) AS original,
           compradata_api.buscar_llamados_explorador(2025, p_limite => 1) AS nueva
), detail AS MATERIALIZED (
    SELECT original = nueva AND original -> 0 ->> 'ocid' IS NOT NULL AS explorador_coincide,
           original -> 0 ->> 'ocid' AS ocid,
           public.obtener_detalle_llamado(2025, original -> 0 ->> 'ocid') AS original,
           compradata_api.obtener_detalle_llamado(2025, original -> 0 ->> 'ocid') AS nueva
    FROM explorer
)
SELECT coalesce(explorador_coincide AND original = nueva AND original ->> 'ocid' = ocid, false)
       AS definer_checks_pass
FROM detail
\gset
\echo Paridad de las dos SECURITY DEFINER con datos bajo anon: :definer_checks_pass
RESET ROLE;

\if :definer_checks_pass
\else
    DO $$ BEGIN RAISE EXCEPTION 'Una RPC SECURITY DEFINER no devolvió el resultado esperado'; END $$;
\endif

SELECT count(*) FILTER (WHERE c.relnamespace = 'public'::regnamespace
                           AND c.relkind IN ('r','p','f')
                           AND has_any_column_privilege('anon', c.oid, 'SELECT'))
       AS tablas_base_legibles_por_anon
FROM pg_class c;

SELECT n.nspname AS esquema, count(*) AS funciones_ejecutables_por_anon
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('public', 'indicadores', 'compradata_api')
  AND has_schema_privilege('anon', n.oid, 'USAGE')
  AND has_function_privilege('anon', p.oid, 'EXECUTE')
GROUP BY n.nspname
ORDER BY n.nspname;

SELECT count(*) AS combinaciones_comparadas,
       count(*) FILTER (WHERE anterior.response = nueva.response) AS coincidencias_exactas,
       count(*) FILTER (WHERE anterior.response IS DISTINCT FROM nueva.response) AS diferencias
FROM pg_temp.rehearsal_responses anterior
JOIN pg_temp.rehearsal_responses nueva USING (anio, fam, mod)
WHERE anterior.phase = 'anterior' AND nueva.phase = 'nueva';

SELECT anterior.anio, anterior.fam, anterior.mod, clave AS bloque_distinto
FROM pg_temp.rehearsal_responses anterior
JOIN pg_temp.rehearsal_responses nueva USING (anio, fam, mod)
CROSS JOIN LATERAL jsonb_object_keys(anterior.response || nueva.response) AS keys(clave)
WHERE anterior.phase = 'anterior' AND nueva.phase = 'nueva'
  AND anterior.response -> clave IS DISTINCT FROM nueva.response -> clave
ORDER BY anterior.anio, anterior.fam, anterior.mod, clave;

DO $assert$
BEGIN
    IF (SELECT count(*) FROM pg_temp.rehearsal_responses WHERE phase = 'nueva') <> 220
       OR EXISTS (
           SELECT 1 FROM pg_temp.rehearsal_responses anterior
           JOIN pg_temp.rehearsal_responses nueva USING (anio, fam, mod)
           WHERE anterior.phase = 'anterior' AND nueva.phase = 'nueva'
             AND anterior.response IS DISTINCT FROM nueva.response
       ) THEN
        RAISE EXCEPTION 'La RPC nueva difiere de la anterior';
    END IF;
END
$assert$;

CREATE TEMP TABLE rehearsal_hashes ON COMMIT DROP AS
WITH reference(block, expected) AS (
    VALUES
        ('buyers', '50e7a34b531e27197d94611f98b202e5'),
        ('categories', '62e40a7db5e7a53f9e8144b233961ad7'),
        ('categoryModalities', 'ccdafe2ee406a293aef46ee4d6f07d7d'),
        ('modalities', '5b33b4ac2fc3cb64e157fab66e72c2c5'),
        ('monthly', '4e26f1ac139c78310c746fb309901edb'),
        ('summary', '64d7cfea3efa3466a997850d3e2c1fd5'),
        ('suppliers', '405e770e73fcf73403e744cbce3534f9')
), normalized AS (
    SELECT m.phase, m.anio, m.fam, m.mod, r.block, r.expected,
           jsonb_typeof(v) AS source_type,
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
    FROM pg_temp.rehearsal_responses m
    CROSS JOIN reference r
    CROSS JOIN LATERAL (SELECT m.response -> r.block AS v) b
), serialized AS (
    SELECT phase, block, expected, count(*) AS combinations,
           count(*) FILTER (WHERE source_type =
               CASE WHEN block = 'summary' THEN 'object' ELSE 'array' END) AS expected_types,
           md5(string_agg(
               jsonb_build_array(anio,fam,mod,normalizado)::text,
               E'\n' ORDER BY anio,fam,mod COLLATE "C"
           )) AS actual
    FROM normalized
    GROUP BY phase, block, expected
)
SELECT phase, block, combinations, expected_types, expected, actual, expected = actual AS match
FROM serialized;

SELECT anterior.block, anterior.expected, anterior.actual AS md5_original,
       nueva.actual AS md5_nueva, anterior.actual = nueva.actual AS misma_serializacion,
       anterior.match AS original_coincide, nueva.match AS nueva_coincide,
       anterior.expected_types AS tipos_validos_original, nueva.expected_types AS tipos_validos_nueva
FROM pg_temp.rehearsal_hashes anterior
JOIN pg_temp.rehearsal_hashes nueva USING (block)
WHERE anterior.phase = 'anterior' AND nueva.phase = 'nueva'
ORDER BY anterior.block;

SELECT count(*) = 14
       AND count(DISTINCT block) = 7
       AND count(*) FILTER (WHERE phase = 'anterior') = 7
       AND count(*) FILTER (WHERE phase = 'nueva') = 7
       AND coalesce(bool_and(combinations = 220 AND expected_types = 220 AND match), false)
       AS references_match
FROM pg_temp.rehearsal_hashes
\gset
