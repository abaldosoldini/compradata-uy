-- Search cache in private schema; avoids correlated item scans per call.
-- Source fields and search semantics identical to existing read-only RPC.
BEGIN;
SET LOCAL statement_timeout='120s';
CREATE MATERIALIZED VIEW indicadores.cache_busqueda_llamados AS
WITH items AS (
 SELECT i.ocid,
        array_agg(DISTINCT lower(coalesce(i.descripcion,''))) AS descripciones,
        array_agg(DISTINCT c.familia_codigo) FILTER (WHERE c.familia_codigo IS NOT NULL) AS familias
 FROM public.llamados_items i
 LEFT JOIN public.catalogo_articulos c ON c.codigo=i.catalogo_codigo
 GROUP BY i.ocid
)
SELECT l.*, coalesce(i.descripciones,ARRAY[]::text[]) AS descripciones,
       coalesce(i.familias,ARRAY[]::integer[]) AS familias
FROM indicadores.llamados l
LEFT JOIN items i USING (ocid);
CREATE UNIQUE INDEX cache_busqueda_llamados_ocid_idx ON indicadores.cache_busqueda_llamados(ocid);
CREATE INDEX cache_busqueda_llamados_fecha_idx ON indicadores.cache_busqueda_llamados(fecha DESC,ocid);
REVOKE ALL ON indicadores.cache_busqueda_llamados FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_busqueda_llamados TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.buscar_contrataciones(
 p_anio integer DEFAULT 2026,p_texto text DEFAULT NULL,p_organismo text DEFAULT NULL,
 p_familia integer DEFAULT NULL,p_modalidad text DEFAULT NULL,p_limite integer DEFAULT 25,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.fecha DESC,t.ocid),'[]'::jsonb)
 FROM (
  SELECT l.ocid,l.titulo,l.estado,l.modalidad_detalle,l.organismo_id,l.organismo,l.fecha,l.fecha_fin
  FROM indicadores.cache_busqueda_llamados l
  WHERE l.fecha>=make_date(p_anio,1,1) AND l.fecha<make_date(p_anio+1,1,1)
   AND (p_organismo IS NULL OR l.organismo_id=p_organismo)
   AND (p_modalidad IS NULL OR l.modalidad_detalle=p_modalidad)
   AND (p_familia IS NULL OR p_familia=ANY(l.familias))
   AND (nullif(trim(p_texto),'') IS NULL OR strpos(lower(coalesce(l.titulo,'')),lower(trim(p_texto)))>0
        OR EXISTS(SELECT 1 FROM unnest(l.descripciones) d WHERE strpos(d,lower(trim(p_texto)))>0))
  ORDER BY l.fecha DESC,l.ocid
  LIMIT greatest(1,least(coalesce(p_limite,25),100)) OFFSET greatest(coalesce(p_offset,0),0)
 )t
$$;
REVOKE EXECUTE ON FUNCTION public.buscar_contrataciones(integer,text,text,integer,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.buscar_contrataciones(integer,text,text,integer,text,integer,integer) TO anon,authenticated;
ANALYZE indicadores.cache_busqueda_llamados;
COMMIT;
