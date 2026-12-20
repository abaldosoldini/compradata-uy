-- Última fecha real de evento, no fecha de carga ni último día del mes.
-- Agregados mensuales privados para conservar el filtro de períodos del comparador.
CREATE MATERIALIZED VIEW indicadores.cache_fechas_mensuales AS
SELECT date_trunc('month',fecha)::date AS mes,tipo,max(fecha)::date AS ultima_fecha
FROM (
  SELECT fecha,'llamado'::text AS tipo FROM indicadores.llamados
  UNION ALL SELECT fecha,'adjudicacion' FROM indicadores.adjudicaciones
  UNION ALL SELECT fecha,'rubro' FROM indicadores.categorias
  UNION ALL SELECT fecha,'proveedor' FROM indicadores.proveedores
) eventos
WHERE fecha IS NOT NULL
GROUP BY 1,2;
CREATE UNIQUE INDEX cache_fechas_mensuales_mes_tipo_idx ON indicadores.cache_fechas_mensuales(mes,tipo);
REVOKE ALL ON indicadores.cache_fechas_mensuales FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_fechas_mensuales TO anon,authenticated;

CREATE OR REPLACE FUNCTION indicadores.fechas_periodo(p_inicio date,p_fin date)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT jsonb_build_object(
   'ultimo_llamado',max(ultima_fecha) FILTER(WHERE tipo='llamado'),
   'ultima_adjudicacion',max(ultima_fecha) FILTER(WHERE tipo='adjudicacion'),
   'ultimo_rubro',max(ultima_fecha) FILTER(WHERE tipo='rubro'),
   'ultima_adjudicacion_proveedor',max(ultima_fecha) FILTER(WHERE tipo='proveedor')
 )
 FROM indicadores.cache_fechas_mensuales
 WHERE mes>=p_inicio AND mes<p_fin
$$;
REVOKE EXECUTE ON FUNCTION indicadores.fechas_periodo(date,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION indicadores.fechas_periodo(date,date) TO anon,authenticated;

-- Extiende la respuesta existente; conserva los indicadores y la firma.
CREATE OR REPLACE FUNCTION public.obtener_resumen(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT to_jsonb(r) || indicadores.fechas_periodo(make_date(p_anio,1,1),make_date(p_anio+1,1,1))
   || jsonb_build_object('actualizacion_fuente',(SELECT corte FROM indicadores.cache_corte_comparacion))
 FROM indicadores.cache_resumen_anual r WHERE anio=p_anio
$$;
REVOKE EXECUTE ON FUNCTION public.obtener_resumen(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_resumen(integer) TO anon,authenticated;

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
    ) || indicadores.fechas_periodo(p.inicio,p.fin),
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
