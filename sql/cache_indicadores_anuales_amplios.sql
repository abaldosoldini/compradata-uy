-- Annual broad scopes: aggregate once per refresh, without duplicating a call or award
-- when the family filter is absent. Empty string and -1 denote no modality/family filter.
CREATE MATERIALIZED VIEW indicadores.cache_indicadores_amplios AS
WITH l AS MATERIALIZED (
 SELECT extract(year FROM c.fecha)::int anio,f.fam,m.mod,c.fecha,c.organismo_id,c.organismo,c.modalidad_detalle
 FROM indicadores.cache_busqueda_llamados c
 CROSS JOIN LATERAL (SELECT -1 AS fam UNION ALL SELECT unnest(c.familias)) f
 CROSS JOIN LATERAL (SELECT ''::text AS mod UNION ALL SELECT c.modalidad_detalle WHERE nullif(trim(c.modalidad_detalle),'') IS NOT NULL) m
 WHERE c.fecha>='2025-01-01' AND c.fecha<'2027-01-01'
), a AS MATERIALIZED (
 SELECT extract(year FROM c.fecha)::int anio,f.fam,m.mod,c.fecha,c.modalidad_detalle,cardinality(c.familias)>0 con_catalogo
 FROM indicadores.cache_filtro_adjudicaciones c
 CROSS JOIN LATERAL (SELECT -1 AS fam UNION ALL SELECT unnest(c.familias)) f
 CROSS JOIN LATERAL (SELECT ''::text AS mod UNION ALL SELECT c.modalidad_detalle WHERE nullif(trim(c.modalidad_detalle),'') IS NOT NULL) m
 WHERE c.fecha>='2025-01-01' AND c.fecha<'2027-01-01'
), p AS MATERIALIZED (
 SELECT extract(year FROM c.fecha)::int anio,f.fam,m.mod,c.proveedor_id,c.proveedor,count(*) adjudicaciones,max(c.fecha) fecha
 FROM indicadores.cache_filtro_proveedores_dim c
 CROSS JOIN LATERAL (SELECT -1 AS fam UNION ALL SELECT unnest(c.familias)) f
 CROSS JOIN LATERAL (SELECT ''::text AS mod UNION ALL SELECT c.modalidad_detalle WHERE nullif(trim(c.modalidad_detalle),'') IS NOT NULL) m
 WHERE c.fecha>='2025-01-01' AND c.fecha<'2027-01-01'
 GROUP BY 1,2,3,4,5
), cm AS MATERIALIZED (
 SELECT extract(year FROM c.fecha)::int anio,f.fam,m.mod,c.familia_codigo,c.familia,
 coalesce(nullif(trim(c.modalidad_detalle),''),'Sin modalidad registrada') modalidad,count(DISTINCT c.ocid) llamados,max(c.fecha) ultima_fecha
 FROM indicadores.cache_filtro_categorias c
 CROSS JOIN LATERAL (SELECT -1 AS fam UNION ALL SELECT c.familia_codigo WHERE c.familia_codigo IS NOT NULL) f
 CROSS JOIN LATERAL (SELECT ''::text AS mod UNION ALL SELECT c.modalidad_detalle WHERE nullif(trim(c.modalidad_detalle),'') IS NOT NULL) m
 WHERE c.fecha>='2025-01-01' AND c.fecha<'2027-01-01'
 GROUP BY 1,2,3,4,5,6
), ls AS (SELECT anio,fam,mod,count(*) llamados,count(DISTINCT organismo_id) organismos,max(fecha) ultimo_llamado FROM l GROUP BY 1,2,3),
 asu AS (SELECT anio,fam,mod,count(*) adjudicaciones,max(fecha) ultima_adjudicacion,count(*) FILTER(WHERE con_catalogo) con_catalogo,count(*) FILTER(WHERE nullif(trim(modalidad_detalle),'') IS NULL) sin_modalidad,max(fecha) FILTER(WHERE con_catalogo) ultima_fecha FROM a GROUP BY 1,2,3),
 ps AS (SELECT anio,fam,mod,count(DISTINCT proveedor_id) proveedores,max(fecha) ultima_adjudicacion_proveedor FROM p GROUP BY 1,2,3),
 scope AS (SELECT anio,fam,mod FROM ls UNION SELECT anio,fam,mod FROM asu),
 lm AS (SELECT anio,fam,mod,extract(month FROM fecha)::int mes,count(*) llamados FROM l GROUP BY 1,2,3,4),
 am AS (SELECT anio,fam,mod,extract(month FROM fecha)::int mes,count(*) adjudicaciones FROM a GROUP BY 1,2,3,4),
 monthly AS (SELECT s.anio,s.fam,s.mod,jsonb_agg(jsonb_build_object('mes',make_date(s.anio,m,1),'llamados',coalesce(lm.llamados,0),'adjudicaciones',coalesce(am.adjudicaciones,0)) ORDER BY m) datos FROM scope s CROSS JOIN generate_series(1,12) m LEFT JOIN lm ON (lm.anio,lm.fam,lm.mod,lm.mes)=(s.anio,s.fam,s.mod,m) LEFT JOIN am ON (am.anio,am.fam,am.mod,am.mes)=(s.anio,s.fam,s.mod,m) GROUP BY 1,2,3),
 br AS (SELECT anio,fam,mod,organismo_id,organismo,count(*) llamados,row_number() OVER(PARTITION BY anio,fam,mod ORDER BY count(*) DESC,organismo_id COLLATE "C",organismo COLLATE "C") rn FROM l GROUP BY 1,2,3,4,5),
 buyers AS (SELECT anio,fam,mod,jsonb_agg(jsonb_build_object('organismo_id',organismo_id,'organismo',organismo,'llamados',llamados) ORDER BY rn) datos FROM br WHERE rn<=10 GROUP BY 1,2,3),
 pr AS (SELECT *,row_number() OVER(PARTITION BY anio,fam,mod ORDER BY adjudicaciones DESC,proveedor_id) rn FROM p),
 suppliers AS (SELECT anio,fam,mod,jsonb_agg(jsonb_build_object('proveedor_id',proveedor_id,'proveedor',proveedor,'adjudicaciones',adjudicaciones) ORDER BY rn) datos FROM pr WHERE rn<=10 GROUP BY 1,2,3),
 ca AS (SELECT anio,fam,mod,familia_codigo,familia,sum(llamados) llamados FROM cm GROUP BY 1,2,3,4,5),
 categories AS (SELECT anio,fam,mod,jsonb_agg(jsonb_build_object('familia_codigo',familia_codigo,'familia',familia,'llamados',llamados) ORDER BY llamados DESC) datos FROM ca GROUP BY 1,2,3),
 cmod AS (SELECT anio,fam,mod,max(ultima_fecha) ultimo_rubro,jsonb_agg(jsonb_build_object('familia_codigo',familia_codigo,'familia',familia,'modalidad',modalidad,'llamados',llamados,'ultima_fecha',ultima_fecha) ORDER BY familia_codigo,modalidad) datos FROM cm GROUP BY 1,2,3),
 mo AS (SELECT anio,fam,mod,modalidad_detalle,count(*) llamados FROM l GROUP BY 1,2,3,4),
 modalities AS (SELECT anio,fam,mod,jsonb_agg(jsonb_build_object('modalidad_detalle',modalidad_detalle,'llamados',llamados) ORDER BY llamados DESC) datos FROM mo GROUP BY 1,2,3)
SELECT s.*,jsonb_build_object(
 'summary',jsonb_build_object('llamados',coalesce(ls.llamados,0),'adjudicaciones',coalesce(asu.adjudicaciones,0),'organismos',coalesce(ls.organismos,0),'proveedores',coalesce(ps.proveedores,0),'ultimo_llamado',ls.ultimo_llamado,'ultima_adjudicacion',asu.ultima_adjudicacion,'ultimo_rubro',cmod.ultimo_rubro,'ultima_adjudicacion_proveedor',ps.ultima_adjudicacion_proveedor,'actualizacion_fuente',(SELECT corte FROM indicadores.cache_corte_comparacion)),
 'monthly',monthly.datos,'buyers',coalesce(buyers.datos,'[]'),'suppliers',coalesce(suppliers.datos,'[]'),'categories',coalesce(categories.datos,'[]'),'modalities',coalesce(modalities.datos,'[]'),'categoryModalities',coalesce(cmod.datos,'[]')) datos,
 coalesce(asu.con_catalogo,0) con_catalogo,coalesce(asu.sin_modalidad,0) sin_modalidad,asu.ultima_fecha
FROM scope s LEFT JOIN ls USING(anio,fam,mod) LEFT JOIN asu USING(anio,fam,mod) LEFT JOIN ps USING(anio,fam,mod) LEFT JOIN monthly USING(anio,fam,mod) LEFT JOIN buyers USING(anio,fam,mod) LEFT JOIN suppliers USING(anio,fam,mod) LEFT JOIN categories USING(anio,fam,mod) LEFT JOIN cmod USING(anio,fam,mod) LEFT JOIN modalities USING(anio,fam,mod);
CREATE UNIQUE INDEX cache_indicadores_amplios_idx ON indicadores.cache_indicadores_amplios(anio,fam,mod);
REVOKE ALL ON indicadores.cache_indicadores_amplios FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_indicadores_amplios TO anon,authenticated;
ANALYZE indicadores.cache_indicadores_amplios;

-- Keep the direct implementation for specific organisms and non-annual ranges.
CREATE FUNCTION indicadores.obtener_indicadores_directos(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_mes_desde integer DEFAULT 1,p_mes_hasta integer DEFAULT 12)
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
 'buyers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,organismo_id COLLATE "C",organismo COLLATE "C"),'[]') FROM (SELECT organismo_id,organismo,count(*) llamados FROM l GROUP BY 1,2 ORDER BY count(*) DESC,organismo_id COLLATE "C",organismo COLLATE "C" LIMIT 10)t),
 'suppliers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]') FROM (SELECT proveedor_id,proveedor,adjudicaciones FROM p ORDER BY 3 DESC,1 LIMIT 10)t),
 'categoryModalities',(SELECT coalesce(jsonb_agg(to_jsonb(cm) ORDER BY familia_codigo,modalidad),'[]') FROM cm)
)
$$;
REVOKE EXECUTE ON FUNCTION indicadores.obtener_indicadores_directos(integer,integer,text,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION indicadores.obtener_indicadores_directos(integer,integer,text,text,integer,integer) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.obtener_indicadores_filtrados(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_mes_desde integer DEFAULT 1,p_mes_hasta integer DEFAULT 12)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 IF p_organismo IS NULL AND p_mes_desde=1 AND p_mes_hasta=12 THEN
 SELECT datos INTO result FROM indicadores.cache_indicadores_amplios WHERE anio=p_anio AND fam=coalesce(p_familia,-1) AND mod=coalesce(p_modalidad,'');
 IF FOUND THEN RETURN result; END IF;
 END IF;
 RETURN indicadores.obtener_indicadores_directos(p_anio,p_familia,p_organismo,p_modalidad,p_mes_desde,p_mes_hasta);
END
$$;
