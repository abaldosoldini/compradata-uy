-- Capa de indicadores precalculados. Las vistas originales siguen disponibles.
-- Contiene únicamente agregados de datos públicos; esquema fuera de la Data API.
CREATE MATERIALIZED VIEW indicadores.cache_resumen_anual AS
SELECT * FROM indicadores.resumen_anual;

CREATE MATERIALIZED VIEW indicadores.cache_evolucion_mensual AS
SELECT * FROM indicadores.evolucion_mensual;

CREATE MATERIALIZED VIEW indicadores.cache_categorias AS
SELECT extract(year FROM fecha)::integer AS anio, familia_codigo, familia,
       count(DISTINCT ocid) AS llamados
FROM indicadores.categorias
WHERE fecha IS NOT NULL
GROUP BY 1,2,3;

CREATE MATERIALIZED VIEW indicadores.cache_modalidades AS
SELECT extract(year FROM fecha)::integer AS anio, modalidad_detalle, count(*) AS llamados
FROM indicadores.llamados
WHERE fecha IS NOT NULL
GROUP BY 1,2;

CREATE MATERIALIZED VIEW indicadores.cache_organismos AS
SELECT extract(year FROM fecha)::integer AS anio, organismo_id, organismo, count(*) AS llamados
FROM indicadores.llamados
WHERE fecha IS NOT NULL
GROUP BY 1,2,3;

CREATE MATERIALIZED VIEW indicadores.cache_proveedores AS
SELECT extract(year FROM fecha)::integer AS anio, proveedor_id, proveedor, count(*) AS adjudicaciones
FROM indicadores.proveedores
WHERE fecha IS NOT NULL
GROUP BY 1,2,3;

CREATE UNIQUE INDEX cache_resumen_anual_anio_idx ON indicadores.cache_resumen_anual(anio);
CREATE UNIQUE INDEX cache_evolucion_mensual_mes_idx ON indicadores.cache_evolucion_mensual(mes);
CREATE INDEX cache_categorias_anio_idx ON indicadores.cache_categorias(anio);
CREATE INDEX cache_modalidades_anio_idx ON indicadores.cache_modalidades(anio);
CREATE INDEX cache_organismos_ranking_idx ON indicadores.cache_organismos(anio,llamados DESC,organismo_id);
CREATE INDEX cache_proveedores_ranking_idx ON indicadores.cache_proveedores(anio,adjudicaciones DESC,proveedor_id);

REVOKE ALL ON indicadores.cache_resumen_anual, indicadores.cache_evolucion_mensual,
  indicadores.cache_categorias, indicadores.cache_modalidades, indicadores.cache_organismos,
  indicadores.cache_proveedores FROM PUBLIC, anon, authenticated;
GRANT SELECT ON indicadores.cache_resumen_anual, indicadores.cache_evolucion_mensual,
  indicadores.cache_categorias, indicadores.cache_modalidades, indicadores.cache_organismos,
  indicadores.cache_proveedores TO anon, authenticated;

-- Mismas firmas, claves JSON, criterios y límites que la API original.
CREATE OR REPLACE FUNCTION public.obtener_resumen(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT to_jsonb(r) FROM indicadores.cache_resumen_anual r WHERE anio=p_anio
$$;

CREATE OR REPLACE FUNCTION public.obtener_evolucion_mensual(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('mes',m.mes,'llamados',coalesce(e.llamados,0),'adjudicaciones',coalesce(e.adjudicaciones,0)) ORDER BY m.mes),'[]'::jsonb)
 FROM (SELECT make_date(p_anio,n,1) mes FROM generate_series(1,12) n) m
 LEFT JOIN indicadores.cache_evolucion_mensual e USING(mes)
$$;

CREATE OR REPLACE FUNCTION public.obtener_categorias(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.llamados DESC),'[]'::jsonb)
 FROM (SELECT familia_codigo,familia,llamados FROM indicadores.cache_categorias WHERE anio=p_anio)t
$$;

CREATE OR REPLACE FUNCTION public.obtener_modalidades(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.llamados DESC),'[]'::jsonb)
 FROM (SELECT modalidad_detalle,llamados FROM indicadores.cache_modalidades WHERE anio=p_anio)t
$$;

CREATE OR REPLACE FUNCTION public.obtener_ranking_organismos(p_anio integer DEFAULT 2026,p_limite integer DEFAULT 10)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.llamados DESC,t.organismo_id),'[]'::jsonb)
 FROM (SELECT organismo_id,organismo,llamados FROM indicadores.cache_organismos WHERE anio=p_anio
 ORDER BY llamados DESC,organismo_id LIMIT greatest(1,least(coalesce(p_limite,10),100)))t
$$;

CREATE OR REPLACE FUNCTION public.obtener_ranking_proveedores(p_anio integer DEFAULT 2026,p_limite integer DEFAULT 10)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.adjudicaciones DESC,t.proveedor_id),'[]'::jsonb)
 FROM (SELECT proveedor_id,proveedor,adjudicaciones FROM indicadores.cache_proveedores WHERE anio=p_anio
 ORDER BY adjudicaciones DESC,proveedor_id LIMIT greatest(1,least(coalesce(p_limite,10),100)))t
$$;

CREATE OR REPLACE FUNCTION public.obtener_filtros(p_anio integer DEFAULT 2026)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT jsonb_build_object('organismos',
   (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.organismo),'[]'::jsonb)
    FROM (SELECT organismo_id,organismo FROM indicadores.cache_organismos WHERE anio=p_anio)t),
   'categorias',public.obtener_categorias(p_anio),
   'modalidades',public.obtener_modalidades(p_anio))
$$;

-- Las funciones existentes conservan sus permisos; la búsqueda sigue en vivo.
REVOKE EXECUTE ON FUNCTION public.obtener_resumen(integer),public.obtener_evolucion_mensual(integer),
  public.obtener_categorias(integer),public.obtener_modalidades(integer),
  public.obtener_ranking_organismos(integer,integer),public.obtener_ranking_proveedores(integer,integer),
  public.obtener_filtros(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_resumen(integer),public.obtener_evolucion_mensual(integer),
  public.obtener_categorias(integer),public.obtener_modalidades(integer),
  public.obtener_ranking_organismos(integer,integer),public.obtener_ranking_proveedores(integer,integer),
  public.obtener_filtros(integer) TO anon, authenticated;
