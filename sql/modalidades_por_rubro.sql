-- Distribución de llamados por modalidad dentro de cada familia del catálogo.
-- Mismo universo, fecha y unidad de conteo que cache_categorias.
CREATE MATERIALIZED VIEW indicadores.cache_modalidades_por_rubro AS
SELECT extract(year FROM fecha)::integer AS anio,
       familia_codigo,familia,
       coalesce(nullif(trim(modalidad_detalle),''),'Sin modalidad registrada') AS modalidad,
       count(DISTINCT ocid) AS llamados,
       max(fecha)::date AS ultima_fecha
FROM indicadores.categorias
WHERE fecha IS NOT NULL
GROUP BY 1,2,3,4;

CREATE INDEX cache_modalidades_rubro_anio_idx
ON indicadores.cache_modalidades_por_rubro(anio,familia_codigo);
REVOKE ALL ON indicadores.cache_modalidades_por_rubro FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_modalidades_por_rubro TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.obtener_modalidades_por_rubro(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.familia_codigo NULLS LAST,t.modalidad),'[]'::jsonb)
FROM (
 SELECT familia_codigo,familia,modalidad,llamados,ultima_fecha
 FROM indicadores.cache_modalidades_por_rubro WHERE anio=p_anio
)t
$$;
REVOKE EXECUTE ON FUNCTION public.obtener_modalidades_por_rubro(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_modalidades_por_rubro(integer) TO anon,authenticated;
ANALYZE indicadores.cache_modalidades_por_rubro;
