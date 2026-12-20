-- Comparación por meses equivalentes. Agregados privados, sin modificar datos fuente.
-- La presencia por mes permite contar organismos/proveedores distintos en un intervalo,
-- sin sumar ni duplicar los conteos mensuales de entidades únicas.
CREATE MATERIALIZED VIEW indicadores.cache_comparacion_mensual AS
SELECT date_trunc('month',fecha)::date AS mes,'organismo'::text AS dimension,
       organismo_id::text AS clave, NULL::text AS nombre, count(*) AS cantidad
FROM indicadores.llamados WHERE fecha IS NOT NULL AND organismo_id IS NOT NULL
GROUP BY 1,2,3
UNION ALL
SELECT date_trunc('month',fecha)::date,'proveedor',proveedor_id::text,NULL::text,count(*)
FROM indicadores.proveedores WHERE fecha IS NOT NULL AND proveedor_id IS NOT NULL
GROUP BY 1,2,3
UNION ALL
SELECT date_trunc('month',fecha)::date,'rubro',familia_codigo::text,familia,count(DISTINCT ocid)
FROM indicadores.categorias WHERE fecha IS NOT NULL
GROUP BY 1,2,3,4
UNION ALL
SELECT date_trunc('month',fecha)::date,'modalidad',NULL::text,modalidad_detalle,count(*)
FROM indicadores.llamados WHERE fecha IS NOT NULL
GROUP BY 1,2,4;

CREATE INDEX cache_comparacion_mensual_mes_idx ON indicadores.cache_comparacion_mensual(mes,dimension);

-- El último mes disponible para comparar es el anterior al mes de la última
-- actualización de la fuente. No implica cobertura exhaustiva de ese mes.
CREATE MATERIALIZED VIEW indicadores.cache_corte_comparacion AS
SELECT max((fecha_release AT TIME ZONE 'America/Montevideo')::date) corte
FROM public.procedimientos;

REVOKE ALL ON indicadores.cache_comparacion_mensual,indicadores.cache_corte_comparacion FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_comparacion_mensual,indicadores.cache_corte_comparacion TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.obtener_comparacion_periodo(p_mes_desde integer DEFAULT 1,p_mes_hasta integer DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
WITH corte AS (
 SELECT corte, greatest(0,least(12,
   (extract(year FROM corte)::integer-2026)*12+extract(month FROM corte)::integer-1
 )) AS max_mes FROM indicadores.cache_corte_comparacion
), limites AS (
 SELECT corte,max_mes,p_mes_desde AS desde,coalesce(p_mes_hasta,max_mes) AS hasta
 FROM corte
), periodos AS (
 SELECT y.anio,make_date(y.anio,d.desde,1) AS inicio,
        (make_date(y.anio,d.hasta,1)+interval '1 month')::date AS fin
 FROM limites d CROSS JOIN (VALUES (2025),(2026)) y(anio)
 WHERE d.desde BETWEEN 1 AND d.max_mes AND d.hasta BETWEEN d.desde AND d.max_mes
), datos AS (
 SELECT p.anio,
  jsonb_build_object(
    'summary',jsonb_build_object(
       'llamados',coalesce((SELECT sum(e.llamados) FROM indicadores.cache_evolucion_mensual e WHERE e.mes>=p.inicio AND e.mes<p.fin),0),
       'adjudicaciones',coalesce((SELECT sum(e.adjudicaciones) FROM indicadores.cache_evolucion_mensual e WHERE e.mes>=p.inicio AND e.mes<p.fin),0),
       'organismos',(SELECT count(DISTINCT c.clave) FROM indicadores.cache_comparacion_mensual c WHERE c.dimension='organismo' AND c.mes>=p.inicio AND c.mes<p.fin),
       'proveedores',(SELECT count(DISTINCT c.clave) FROM indicadores.cache_comparacion_mensual c WHERE c.dimension='proveedor' AND c.mes>=p.inicio AND c.mes<p.fin)
    ),
    'monthly',(SELECT coalesce(jsonb_agg(jsonb_build_object('mes',m.mes::date,'llamados',coalesce(e.llamados,0),'adjudicaciones',coalesce(e.adjudicaciones,0)) ORDER BY m.mes),'[]'::jsonb)
      FROM generate_series(p.inicio::timestamp,(p.fin-interval '1 month')::timestamp,interval '1 month') m(mes)
      LEFT JOIN indicadores.cache_evolucion_mensual e ON e.mes=m.mes::date),
    'categories',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.llamados DESC),'[]'::jsonb) FROM (
     SELECT c.clave::integer AS familia_codigo,c.nombre AS familia,sum(c.cantidad) AS llamados
     FROM indicadores.cache_comparacion_mensual c WHERE c.dimension='rubro' AND c.mes>=p.inicio AND c.mes<p.fin GROUP BY 1,2
    )t),
    'modalities',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.llamados DESC),'[]'::jsonb) FROM (
     SELECT c.nombre AS modalidad_detalle,sum(c.cantidad) AS llamados FROM indicadores.cache_comparacion_mensual c
     WHERE c.dimension='modalidad' AND c.mes>=p.inicio AND c.mes<p.fin GROUP BY 1
    )t)
  ) AS datos
 FROM periodos p
)
SELECT jsonb_build_object('corte',l.corte,'maxMes',l.max_mes,'desde',l.desde,'hasta',l.hasta,
  'earlier',(SELECT datos FROM datos WHERE anio=2025),
  'later',(SELECT datos FROM datos WHERE anio=2026))
FROM limites l
$$;
REVOKE EXECUTE ON FUNCTION public.obtener_comparacion_periodo(integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_comparacion_periodo(integer,integer) TO anon,authenticated;
ANALYZE indicadores.cache_comparacion_mensual;
