\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- La API consulta los mismos snapshots que los indicadores existentes.
-- El año publicado es el de adjudicación; el año de origen es un atributo
-- agregado de esas adjudicaciones, no una habilitación de otro período.
CREATE FUNCTION compradata_api.obtener_origen_adjudicaciones(
    p_anio integer,
    p_familia integer DEFAULT NULL,
    p_organismo text DEFAULT NULL,
    p_modalidad text DEFAULT NULL
) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio) THEN (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'anio_llamado', t.anio_llamado,
        'adjudicaciones', t.adjudicaciones
    ) ORDER BY t.anio_llamado DESC NULLS LAST), '[]'::jsonb)
    FROM (
        SELECT extract(year FROM l.fecha)::integer AS anio_llamado,
               count(*) AS adjudicaciones
        FROM indicadores.cache_filtro_adjudicaciones a
        LEFT JOIN indicadores.cache_busqueda_llamados l ON l.ocid = a.ocid
        WHERE a.fecha >= make_date(p_anio, 1, 1)
          AND a.fecha < make_date(p_anio + 1, 1, 1)
          AND (p_familia IS NULL OR p_familia = ANY(a.familias))
          AND (p_organismo IS NULL OR a.organismo_id = p_organismo)
          AND (p_modalidad IS NULL OR a.modalidad_detalle = p_modalidad)
        GROUP BY 1
    ) t
) ELSE indicadores.rechazar_periodo() END;
REVOKE ALL ON FUNCTION compradata_api.obtener_origen_adjudicaciones(integer,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION compradata_api.obtener_origen_adjudicaciones(integer,integer,text,text) TO anon;
NOTIFY pgrst, 'reload schema';
COMMIT;
