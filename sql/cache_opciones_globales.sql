-- Cache only public filter metadata to avoid rescanning article and award rows on page load.
CREATE MATERIALIZED VIEW indicadores.cache_opciones_globales AS
SELECT (SELECT jsonb_build_object(
 'categorias',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY familia),'[]') FROM (SELECT DISTINCT familia_codigo,familia FROM indicadores.cache_categorias WHERE anio IN(2025,2026) AND familia_codigo IS NOT NULL UNION SELECT DISTINCT familia_codigo,familia FROM indicadores.cache_filtro_articulos)t),
 'organismos',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY organismo),'[]') FROM (SELECT DISTINCT organismo_id,organismo FROM indicadores.cache_organismos WHERE anio IN(2025,2026) AND organismo_id IS NOT NULL UNION SELECT DISTINCT organismo_id,organismo FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>='2025-01-01' AND fecha<'2027-01-01' AND organismo_id IS NOT NULL)t),
 'modalidades',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY modalidad_detalle),'[]') FROM (SELECT DISTINCT modalidad_detalle FROM indicadores.cache_modalidades WHERE anio IN(2025,2026) AND nullif(trim(modalidad_detalle),'') IS NOT NULL UNION SELECT DISTINCT modalidad_detalle FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>='2025-01-01' AND fecha<'2027-01-01' AND nullif(trim(modalidad_detalle),'') IS NOT NULL)t)
)) AS opciones;
REVOKE ALL ON indicadores.cache_opciones_globales FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_opciones_globales TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.obtener_opciones_globales()
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT opciones FROM indicadores.cache_opciones_globales
$$;
REVOKE EXECUTE ON FUNCTION public.obtener_opciones_globales() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_opciones_globales() TO anon,authenticated;
