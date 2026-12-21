
-- Filtros globales: fuentes independientes por evento; no se suman entidades únicas mensuales.
CREATE MATERIALIZED VIEW indicadores.cache_filtro_adjudicaciones AS
SELECT a.ocid,a.id_fuente,a.fecha,a.organismo_id,o.nombre AS organismo,l.modalidad_detalle,
 coalesce(i.familias,ARRAY[]::integer[]) AS familias
FROM indicadores.adjudicaciones a
LEFT JOIN indicadores.llamados l USING(ocid)
LEFT JOIN public.organismos o ON o.id=a.organismo_id
LEFT JOIN (
 SELECT i.ocid,i.adjudicacion_id,array_agg(DISTINCT c.familia_codigo) AS familias
 FROM public.adjudicaciones_items i JOIN public.catalogo_articulos c ON c.codigo=i.catalogo_codigo
 GROUP BY 1,2
)i ON i.ocid=a.ocid AND i.adjudicacion_id=a.id_fuente
WHERE a.fecha IS NOT NULL;
CREATE UNIQUE INDEX cache_filtro_adjudicaciones_id ON indicadores.cache_filtro_adjudicaciones(ocid,id_fuente);
CREATE INDEX cache_filtro_adjudicaciones_fecha ON indicadores.cache_filtro_adjudicaciones(fecha);
CREATE MATERIALIZED VIEW indicadores.cache_filtro_articulos AS
SELECT DISTINCT i.ocid,i.adjudicacion_id,c.codigo,c.descripcion AS articulo,c.familia_codigo,c.familia
FROM public.adjudicaciones_items i JOIN public.catalogo_articulos c ON c.codigo=i.catalogo_codigo
JOIN indicadores.cache_filtro_adjudicaciones a ON a.ocid=i.ocid AND a.id_fuente=i.adjudicacion_id;
CREATE UNIQUE INDEX cache_filtro_articulos_id ON indicadores.cache_filtro_articulos(ocid,adjudicacion_id,codigo);
CREATE MATERIALIZED VIEW indicadores.cache_filtro_proveedores AS SELECT * FROM indicadores.proveedores WHERE fecha IS NOT NULL;
CREATE INDEX cache_filtro_proveedores_id ON indicadores.cache_filtro_proveedores(ocid,id_fuente);
CREATE MATERIALIZED VIEW indicadores.cache_filtro_categorias AS SELECT * FROM indicadores.categorias WHERE fecha IS NOT NULL;
CREATE INDEX cache_filtro_categorias_id ON indicadores.cache_filtro_categorias(ocid);
REVOKE ALL ON indicadores.cache_filtro_proveedores,indicadores.cache_filtro_categorias FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_filtro_proveedores,indicadores.cache_filtro_categorias TO anon,authenticated;
REVOKE ALL ON indicadores.cache_filtro_adjudicaciones,indicadores.cache_filtro_articulos FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_filtro_adjudicaciones,indicadores.cache_filtro_articulos TO anon,authenticated;

CREATE FUNCTION public.obtener_opciones_globales()
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
SELECT jsonb_build_object(
 'categorias',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY familia),'[]') FROM (SELECT DISTINCT familia_codigo,familia FROM indicadores.cache_categorias WHERE anio IN(2025,2026) AND familia_codigo IS NOT NULL UNION SELECT DISTINCT familia_codigo,familia FROM indicadores.cache_filtro_articulos)t),
 'organismos',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY organismo),'[]') FROM (SELECT DISTINCT organismo_id,organismo FROM indicadores.cache_organismos WHERE anio IN(2025,2026) AND organismo_id IS NOT NULL UNION SELECT DISTINCT organismo_id,organismo FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>='2025-01-01' AND fecha<'2027-01-01' AND organismo_id IS NOT NULL)t),
 'modalidades',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY modalidad_detalle),'[]') FROM (SELECT DISTINCT modalidad_detalle FROM indicadores.cache_modalidades WHERE anio IN(2025,2026) AND nullif(trim(modalidad_detalle),'') IS NOT NULL UNION SELECT DISTINCT modalidad_detalle FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>='2025-01-01' AND fecha<'2027-01-01' AND nullif(trim(modalidad_detalle),'') IS NOT NULL)t)
)
$$;
CREATE FUNCTION public.obtener_indicadores_filtrados(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_mes_desde integer DEFAULT 1,p_mes_hasta integer DEFAULT 12)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
WITH limites AS (SELECT make_date(p_anio,p_mes_desde,1) inicio,(make_date(p_anio,p_mes_hasta,1)+interval '1 month')::date fin),
 l AS MATERIALIZED (SELECT c.* FROM indicadores.cache_busqueda_llamados c, limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 a AS MATERIALIZED (SELECT c.* FROM indicadores.cache_filtro_adjudicaciones c, limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 p AS MATERIALIZED (SELECT v.* FROM indicadores.cache_filtro_proveedores v JOIN a USING(ocid,id_fuente)),
 cats AS MATERIALIZED (SELECT c.* FROM indicadores.cache_filtro_categorias c JOIN l USING(ocid) WHERE p_familia IS NULL OR c.familia_codigo=p_familia),
 cm AS (SELECT familia_codigo,familia,coalesce(nullif(trim(modalidad_detalle),''),'Sin modalidad registrada') modalidad,count(DISTINCT ocid) llamados,max(fecha) ultima_fecha FROM cats GROUP BY 1,2,3)
SELECT jsonb_build_object(
 'summary',jsonb_build_object('llamados',(SELECT count(*) FROM l),'adjudicaciones',(SELECT count(*) FROM a),'organismos',(SELECT count(DISTINCT organismo_id) FROM l),'proveedores',(SELECT count(DISTINCT proveedor_id) FROM p),'ultimo_llamado',(SELECT max(fecha) FROM l),'ultima_adjudicacion',(SELECT max(fecha) FROM a),'ultimo_rubro',(SELECT max(fecha) FROM cats),'ultima_adjudicacion_proveedor',(SELECT max(fecha) FROM p),'actualizacion_fuente',(SELECT corte FROM indicadores.cache_corte_comparacion)),
 'monthly',(SELECT coalesce(jsonb_agg(jsonb_build_object('mes',m::date,'llamados',coalesce(lm.n,0),'adjudicaciones',coalesce(am.n,0)) ORDER BY m),'[]') FROM limites d CROSS JOIN LATERAL generate_series(d.inicio::timestamp,(d.fin-interval '1 month')::timestamp,interval '1 month') m LEFT JOIN (SELECT date_trunc('month',fecha)::date mes,count(*) n FROM l GROUP BY 1) lm ON lm.mes=m::date LEFT JOIN (SELECT date_trunc('month',fecha)::date mes,count(*) n FROM a GROUP BY 1) am ON am.mes=m::date),
 'categories',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC),'[]') FROM (SELECT familia_codigo,familia,count(DISTINCT ocid) llamados FROM cats GROUP BY 1,2)t),
 'modalities',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC),'[]') FROM (SELECT modalidad_detalle,count(*) llamados FROM l GROUP BY 1)t),
 'buyers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,organismo_id),'[]') FROM (SELECT organismo_id,organismo,count(*) llamados FROM l GROUP BY 1,2 ORDER BY 3 DESC,1 LIMIT 10)t),
 'suppliers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]') FROM (SELECT proveedor_id,proveedor,count(*) adjudicaciones FROM p GROUP BY 1,2 ORDER BY 3 DESC,1 LIMIT 10)t),
 'categoryModalities',(SELECT coalesce(jsonb_agg(to_jsonb(cm) ORDER BY familia_codigo,modalidad),'[]') FROM cm)
)
$$;
CREATE FUNCTION public.obtener_articulos_filtrados(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_texto text DEFAULT NULL,p_limite integer DEFAULT 20,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
WITH a AS MATERIALIZED (SELECT * FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1) AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_organismo IS NULL OR organismo_id=p_organismo) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)),
 articles AS MATERIALIZED (SELECT i.*,a.fecha FROM indicadores.cache_filtro_articulos i JOIN a ON a.ocid=i.ocid AND a.id_fuente=i.adjudicacion_id WHERE p_familia IS NULL OR i.familia_codigo=p_familia),
 filas AS (SELECT codigo,articulo,count(*) adjudicaciones,max(fecha) ultima_fecha FROM articles WHERE nullif(trim(p_texto),'') IS NULL OR strpos(lower(articulo),lower(left(trim(p_texto),200)))>0 OR strpos(codigo,left(trim(p_texto),200))>0 GROUP BY 1,2),
 pagina AS (SELECT codigo,articulo,adjudicaciones FROM filas ORDER BY adjudicaciones DESC,codigo LIMIT greatest(1,least(coalesce(p_limite,20),50)) OFFSET greatest(0,least(coalesce(p_offset,0),100000)))
SELECT jsonb_build_object('articulos',(SELECT coalesce(jsonb_agg(to_jsonb(pagina) ORDER BY adjudicaciones DESC,codigo),'[]') FROM pagina),'total_articulos',(SELECT count(*) FROM filas),'adjudicaciones',(SELECT count(*) FROM a),'con_catalogo',(SELECT count(DISTINCT (ocid,adjudicacion_id)) FROM articles),'ultima_fecha',(SELECT max(fecha) FROM articles),'ultima_fecha_resultados',(SELECT max(ultima_fecha) FROM filas),'total_anual',(SELECT count(*) FROM a),'sin_modalidad',(SELECT count(*) FROM a WHERE nullif(trim(modalidad_detalle),'') IS NULL),'modalidades','[]'::jsonb)
$$;
REVOKE EXECUTE ON FUNCTION public.obtener_opciones_globales(),public.obtener_indicadores_filtrados(integer,integer,text,text,integer,integer),public.obtener_articulos_filtrados(integer,integer,text,text,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_opciones_globales(),public.obtener_indicadores_filtrados(integer,integer,text,text,integer,integer),public.obtener_articulos_filtrados(integer,integer,text,text,text,integer,integer) TO anon,authenticated;
ANALYZE indicadores.cache_filtro_adjudicaciones;
ANALYZE indicadores.cache_filtro_articulos;
