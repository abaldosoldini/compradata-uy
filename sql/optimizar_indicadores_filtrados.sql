-- Prejoin the private provider snapshot once per successful refresh, not per visitor.
CREATE MATERIALIZED VIEW indicadores.cache_filtro_proveedores_dim AS
SELECT v.proveedor_id,v.proveedor,a.fecha,a.organismo_id,a.modalidad_detalle,a.familias
FROM indicadores.cache_filtro_proveedores v
JOIN indicadores.cache_filtro_adjudicaciones a USING(ocid,id_fuente);
CREATE INDEX cache_filtro_proveedores_dim_fecha ON indicadores.cache_filtro_proveedores_dim(fecha);
CREATE INDEX cache_filtro_proveedores_dim_org_fecha ON indicadores.cache_filtro_proveedores_dim(organismo_id,fecha);
CREATE INDEX cache_filtro_proveedores_dim_mod_fecha ON indicadores.cache_filtro_proveedores_dim(modalidad_detalle,fecha);
REVOKE ALL ON indicadores.cache_filtro_proveedores_dim FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_filtro_proveedores_dim TO anon,authenticated;
ANALYZE indicadores.cache_filtro_proveedores_dim;
CREATE OR REPLACE FUNCTION public.obtener_indicadores_filtrados(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_mes_desde integer DEFAULT 1,p_mes_hasta integer DEFAULT 12)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
WITH limites AS (SELECT make_date(p_anio,p_mes_desde,1) inicio,(make_date(p_anio,p_mes_hasta,1)+interval '1 month')::date fin),
 l AS MATERIALIZED (SELECT c.ocid,c.fecha,c.organismo_id,c.organismo,c.modalidad_detalle FROM indicadores.cache_busqueda_llamados c, limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 a AS MATERIALIZED (SELECT c.fecha FROM indicadores.cache_filtro_adjudicaciones c, limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 p AS MATERIALIZED (SELECT v.proveedor_id,v.proveedor,count(*) AS adjudicaciones,max(v.fecha) AS fecha FROM indicadores.cache_filtro_proveedores_dim v,limites d WHERE v.fecha>=d.inicio AND v.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(v.familias)) AND (p_organismo IS NULL OR v.organismo_id=p_organismo) AND (p_modalidad IS NULL OR v.modalidad_detalle=p_modalidad) GROUP BY 1,2),
 cats AS MATERIALIZED (SELECT c.ocid,c.fecha,c.familia_codigo,c.familia,c.modalidad_detalle FROM indicadores.cache_filtro_categorias c,limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR c.familia_codigo=p_familia) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 cm AS (SELECT familia_codigo,familia,coalesce(nullif(trim(modalidad_detalle),''),'Sin modalidad registrada') modalidad,count(DISTINCT ocid) llamados,max(fecha) ultima_fecha FROM cats GROUP BY 1,2,3)
SELECT jsonb_build_object(
 'summary',jsonb_build_object('llamados',(SELECT count(*) FROM l),'adjudicaciones',(SELECT count(*) FROM a),'organismos',(SELECT count(DISTINCT organismo_id) FROM l),'proveedores',(SELECT count(DISTINCT proveedor_id) FROM p),'ultimo_llamado',(SELECT max(fecha) FROM l),'ultima_adjudicacion',(SELECT max(fecha) FROM a),'ultimo_rubro',(SELECT max(fecha) FROM cats),'ultima_adjudicacion_proveedor',(SELECT max(fecha) FROM p),'actualizacion_fuente',(SELECT corte FROM indicadores.cache_corte_comparacion)),
 'monthly',(SELECT coalesce(jsonb_agg(jsonb_build_object('mes',m::date,'llamados',coalesce(lm.n,0),'adjudicaciones',coalesce(am.n,0)) ORDER BY m),'[]') FROM limites d CROSS JOIN LATERAL generate_series(d.inicio::timestamp,(d.fin-interval '1 month')::timestamp,interval '1 month') m LEFT JOIN (SELECT date_trunc('month',fecha)::date mes,count(*) n FROM l GROUP BY 1) lm ON lm.mes=m::date LEFT JOIN (SELECT date_trunc('month',fecha)::date mes,count(*) n FROM a GROUP BY 1) am ON am.mes=m::date),
 'categories',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC),'[]') FROM (SELECT familia_codigo,familia,count(DISTINCT ocid) llamados FROM cats GROUP BY 1,2)t),
 'modalities',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC),'[]') FROM (SELECT modalidad_detalle,count(*) llamados FROM l GROUP BY 1)t),
 'buyers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,organismo_id),'[]') FROM (SELECT organismo_id,organismo,count(*) llamados FROM l GROUP BY 1,2 ORDER BY 3 DESC,1 LIMIT 10)t),
 'suppliers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]') FROM (SELECT proveedor_id,proveedor,adjudicaciones FROM p ORDER BY 3 DESC,1 LIMIT 10)t),
 'categoryModalities',(SELECT coalesce(jsonb_agg(to_jsonb(cm) ORDER BY familia_codigo,modalidad),'[]') FROM cm)
)
$$;
