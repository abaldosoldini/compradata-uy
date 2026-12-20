-- Productos/servicios identificados en decisiones de adjudicación activas.
-- Una decisión cuenta una sola vez por código de artículo, aunque lo repita.
-- Las modalidades ausentes no se infieren; se conservan como categoría explícita.
-- No se interpretan cantidades o importes heterogéneos como gasto ejecutado.
CREATE MATERIALIZED VIEW indicadores.cache_articulos_adjudicados AS
WITH base AS (
 SELECT extract(year FROM a.fecha_adjudicacion)::integer AS anio,
   coalesce(nullif(trim(l.modalidad_detalle),''),'Sin modalidad registrada') AS modalidad,
   a.ocid,a.id_fuente,a.fecha_adjudicacion AS fecha,
   i.catalogo_codigo AS codigo,c.descripcion AS articulo
 FROM public.adjudicaciones a
 LEFT JOIN public.adjudicaciones_items i ON i.ocid=a.ocid AND i.adjudicacion_id=a.id_fuente
 LEFT JOIN public.catalogo_articulos c ON c.codigo=i.catalogo_codigo
 LEFT JOIN public.llamados l ON l.ocid=a.ocid
 WHERE a.estado='active' AND a.fecha_adjudicacion IS NOT NULL
)
SELECT anio,modalidad,codigo,articulo,grouping(codigo)=1 AS resumen,
 count(DISTINCT (ocid,id_fuente)) AS adjudicaciones,
 count(DISTINCT (ocid,id_fuente)) FILTER(WHERE codigo IS NOT NULL) AS con_catalogo,
 max(fecha) FILTER(WHERE codigo IS NOT NULL) AS ultima_fecha
FROM base
GROUP BY GROUPING SETS ((anio,modalidad),(anio,modalidad,codigo,articulo));
CREATE INDEX cache_articulos_adjudicados_anio_idx ON indicadores.cache_articulos_adjudicados(anio,resumen,modalidad,codigo);
REVOKE ALL ON indicadores.cache_articulos_adjudicados FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_articulos_adjudicados TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.obtener_articulos_adjudicados(
 p_anio integer DEFAULT 2026,p_modalidad text DEFAULT NULL,p_texto text DEFAULT NULL,
 p_limite integer DEFAULT 20,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
WITH modalidades AS MATERIALIZED (
 SELECT modalidad,adjudicaciones,con_catalogo,ultima_fecha
 FROM indicadores.cache_articulos_adjudicados
 WHERE anio=p_anio AND resumen
), filas AS MATERIALIZED (
 SELECT codigo,articulo,sum(adjudicaciones)::bigint AS adjudicaciones
 FROM indicadores.cache_articulos_adjudicados
 WHERE anio=p_anio AND NOT resumen AND codigo IS NOT NULL
 AND (p_modalidad IS NULL OR modalidad=p_modalidad)
 AND (nullif(trim(p_texto),'') IS NULL OR strpos(lower(articulo),lower(left(trim(p_texto),200)))>0 OR strpos(codigo,left(trim(p_texto),200))>0)
 GROUP BY codigo,articulo
), pagina AS (
 SELECT * FROM filas ORDER BY adjudicaciones DESC,codigo
 LIMIT greatest(1,least(coalesce(p_limite,20),50))
 OFFSET greatest(0,least(coalesce(p_offset,0),100000))
)
SELECT jsonb_build_object(
 'articulos',(SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.adjudicaciones DESC,p.codigo),'[]'::jsonb) FROM pagina p),
 'total_articulos',(SELECT count(*) FROM filas),
 'modalidades',(SELECT coalesce(jsonb_agg(jsonb_build_object('modalidad',modalidad,'adjudicaciones',adjudicaciones) ORDER BY modalidad),'[]'::jsonb) FROM modalidades),
 'adjudicaciones',(SELECT coalesce(sum(adjudicaciones),0) FROM modalidades WHERE p_modalidad IS NULL OR modalidad=p_modalidad),
 'con_catalogo',(SELECT coalesce(sum(con_catalogo),0) FROM modalidades WHERE p_modalidad IS NULL OR modalidad=p_modalidad),
 'ultima_fecha',(SELECT max(ultima_fecha) FROM modalidades WHERE p_modalidad IS NULL OR modalidad=p_modalidad),
 'ultima_fecha_resultados',(SELECT max(c.ultima_fecha) FROM indicadores.cache_articulos_adjudicados c JOIN filas f USING(codigo,articulo) WHERE c.anio=p_anio AND NOT c.resumen AND (p_modalidad IS NULL OR c.modalidad=p_modalidad)),
 'total_anual',(SELECT coalesce(sum(adjudicaciones),0) FROM modalidades),
 'sin_modalidad',(SELECT coalesce(sum(adjudicaciones),0) FROM modalidades WHERE modalidad='Sin modalidad registrada')
)
$$;
REVOKE EXECUTE ON FUNCTION public.obtener_articulos_adjudicados(integer,text,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_articulos_adjudicados(integer,text,text,integer,integer) TO anon,authenticated;
ANALYZE indicadores.cache_articulos_adjudicados;
