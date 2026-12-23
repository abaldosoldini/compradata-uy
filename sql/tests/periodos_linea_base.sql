\set ON_ERROR_STOP on
\pset pager off
\if :{?anio_desde}
\else
    \set anio_desde 2025
\endif
\if :{?incluir_contratos}
\else
    \set incluir_contratos off
\endif
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '120s';

-- Captura agregada. No imprime OCID, nombres ni contenidos de respuestas.
\echo '=== Recursos antes de las consultas ==='
SELECT pg_database_size(current_database()) AS bytes_base;
SELECT c.oid::regclass AS materializacion, pg_relation_size(c.oid) AS bytes_heap,
       pg_indexes_size(c.oid) AS bytes_indices, pg_total_relation_size(c.oid) AS bytes_totales
FROM pg_class c WHERE c.relnamespace = 'indicadores'::regnamespace AND c.relkind = 'm'
ORDER BY 1;
SELECT temp_files, temp_bytes, blks_read, blks_hit
FROM pg_stat_database WHERE datname = current_database();
SELECT count(*) FILTER (WHERE NOT granted) AS bloqueos_en_espera,
       count(*) FILTER (WHERE granted AND mode = 'AccessExclusiveLock') AS exclusivos_concedidos
FROM pg_locks WHERE database = (SELECT oid FROM pg_database WHERE datname = current_database());

SET LOCAL ROLE anon;
\echo '=== Inicio huellas de respuestas ==='
\pset format unaligned
\pset fieldsep '|'
\pset tuples_only on

WITH periodos(anio) AS (SELECT generate_series(:'anio_desde'::integer, 2026)),
fixtures AS MATERIALIZED (
    SELECT p.anio, l.ocid, l.organismo_id, a.proveedor_id, l.texto_organismo, a.texto_proveedor
    FROM periodos p
    LEFT JOIN LATERAL (
        SELECT ocid, organismo_id, left(organismo, 12) AS texto_organismo
        FROM indicadores.cache_busqueda_llamados
        WHERE fecha >= make_date(p.anio,1,1) AND fecha < make_date(p.anio+1,1,1)
          AND organismo_id IS NOT NULL AND length(organismo) >= 2 ORDER BY ocid COLLATE "C" LIMIT 1
    ) l ON true
    LEFT JOIN LATERAL (
        SELECT proveedor_id, left(proveedor, 12) AS texto_proveedor
        FROM indicadores.cache_filtro_proveedores_dim
        WHERE fecha >= make_date(p.anio,1,1) AND fecha < make_date(p.anio+1,1,1)
          AND proveedor_id IS NOT NULL AND length(proveedor) >= 2
        ORDER BY proveedor_id COLLATE "C", proveedor COLLATE "C" LIMIT 1
    ) a ON true
), respuestas AS (
    SELECT f.anio, r.caso, r.datos FROM fixtures f
    CROSS JOIN LATERAL (VALUES
        ('explorador', compradata_api.buscar_llamados_explorador(f.anio, p_limite => 5)),
        ('detalle', compradata_api.obtener_detalle_llamado(f.anio, f.ocid)),
        ('organismos_busqueda', compradata_api.buscar_organismos_filtrados(f.anio, f.texto_organismo)),
        ('proveedores_busqueda', compradata_api.buscar_proveedores_filtrados(f.anio, f.texto_proveedor)),
        ('articulos_adjudicados', compradata_api.obtener_articulos_adjudicados(f.anio)),
        ('articulos_anual', compradata_api.obtener_articulos_filtrados(f.anio)),
        ('articulos_directos', compradata_api.obtener_articulos_filtrados(f.anio, p_organismo => f.organismo_id)),
        ('evolucion', compradata_api.obtener_evolucion_mensual(f.anio)),
        ('indicadores_directos', compradata_api.obtener_indicadores_filtrados(f.anio, p_organismo => f.organismo_id, p_mes_hasta => 6)),
        ('modalidades', compradata_api.obtener_modalidades(f.anio)),
        ('modalidades_rubro', compradata_api.obtener_modalidades_por_rubro(f.anio)),
        ('organismo_perfil', compradata_api.obtener_perfil_organismo(f.anio, f.organismo_id)),
        ('proveedor_perfil', compradata_api.obtener_perfil_proveedor(f.anio, f.proveedor_id)),
        ('ranking_organismos', compradata_api.obtener_ranking_organismos(f.anio)),
        ('ranking_proveedores', compradata_api.obtener_ranking_proveedores(f.anio)),
        ('resumen', compradata_api.obtener_resumen(f.anio)),
        ('explorador_vacio', compradata_api.buscar_llamados_explorador(f.anio,'__periodos_fixture_vacio__'))
    ) r(caso, datos)
    UNION ALL
    SELECT c.anio, 'indicadores_anual:' || c.fam || ':' || encode(sha256(convert_to(c.mod,'UTF8')), 'hex'),
           compradata_api.obtener_indicadores_filtrados(c.anio, nullif(c.fam,-1), p_modalidad => nullif(c.mod,''))
    FROM indicadores.cache_indicadores_amplios c JOIN periodos p USING(anio)
    UNION ALL
    SELECT 0, r.caso, r.datos FROM (VALUES
        ('opciones', compradata_api.obtener_opciones_globales()),
        ('default_articulos', compradata_api.obtener_articulos_adjudicados()),
        ('default_evolucion', compradata_api.obtener_evolucion_mensual()),
        ('default_modalidades', compradata_api.obtener_modalidades()),
        ('default_modalidades_rubro', compradata_api.obtener_modalidades_por_rubro()),
        ('default_ranking_organismos', compradata_api.obtener_ranking_organismos()),
        ('default_ranking_proveedores', compradata_api.obtener_ranking_proveedores()),
        ('default_resumen', compradata_api.obtener_resumen())
    ) r(caso, datos)
)
SELECT anio, caso, coalesce(jsonb_typeof(datos), 'sql_null'),
       encode(sha256(convert_to(coalesce(datos::text, 'SQL NULL'), 'UTF8')), 'hex')
FROM respuestas ORDER BY anio, caso COLLATE "C";

\if :incluir_contratos
-- Firmas y permiso efectivo del rol que usa PostgREST. La huella no incluye OID ni DDL.
WITH rpc AS (
    SELECT p.proname AS nombre, pg_get_function_identity_arguments(p.oid) AS identidad,
           pg_get_function_arguments(p.oid) AS argumentos,
           pg_get_function_result(p.oid) AS resultado,
           p.proretset AS devuelve_conjunto, p.provolatile AS volatilidad,
           p.prosecdef AS seguridad_definidor,
           has_function_privilege(current_user, p.oid, 'EXECUTE') AS ejecutable
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'compradata_api' AND p.prokind = 'f'
)
SELECT 0, 'contrato_rpc:' || nombre || '(' || identidad || ')', 'object',
       encode(sha256(convert_to(to_jsonb(rpc)::text, 'UTF8')), 'hex')
FROM rpc ORDER BY nombre COLLATE "C", identidad COLLATE "C";

SELECT 0, 'catalogo_periodos', jsonb_typeof(datos),
       encode(sha256(convert_to(datos::text, 'UTF8')), 'hex')
FROM (SELECT compradata_api.obtener_periodos_habilitados() AS datos) catalogo;

-- Algunas copias no tienen la RPC de origen. Si existe, su respuesta también
-- debe conservarse: completar un llamado puede cambiar el año atribuido.
SELECT to_regprocedure('compradata_api.obtener_origen_adjudicaciones(integer,integer,text,text)')
       IS NOT NULL AS incluir_origen \gset
\if :incluir_origen
SELECT y.anio, 'origen_adjudicaciones', jsonb_typeof(o.datos),
       encode(sha256(convert_to(o.datos::text, 'UTF8')), 'hex')
FROM generate_series(:'anio_desde'::integer, 2026) y(anio)
CROSS JOIN LATERAL (SELECT compradata_api.obtener_origen_adjudicaciones(y.anio) AS datos) o
ORDER BY y.anio;
\endif
\endif

\echo '=== Fin huellas de respuestas ==='
ROLLBACK;
