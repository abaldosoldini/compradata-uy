-- Organisation profiles reuse the event snapshots and their organisation/date indexes.
CREATE OR REPLACE FUNCTION public.buscar_organismos_filtrados(
 p_anio integer,p_texto text,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH names AS MATERIALIZED (
 SELECT x.organismo_id,max(x.organismo) organismo
 FROM jsonb_to_recordset(public.obtener_opciones_globales()->'organismos') x(organismo_id text,organismo text)
 WHERE p_anio IN (2025,2026) AND length(trim(p_texto))>=2
 AND (strpos(lower(x.organismo),lower(left(trim(p_texto),120)))>0 OR strpos(lower(x.organismo_id),lower(left(trim(p_texto),120)))>0)
 AND (p_organismo IS NULL OR x.organismo_id=p_organismo)
 GROUP BY 1
 ), l AS (
 SELECT c.organismo_id,count(*) llamados FROM indicadores.cache_busqueda_llamados c JOIN names n USING(organismo_id)
 WHERE c.fecha>=make_date(p_anio,1,1) AND c.fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad) GROUP BY 1
 ), a AS (
 SELECT c.organismo_id,count(*) adjudicaciones FROM indicadores.cache_filtro_adjudicaciones c JOIN names n USING(organismo_id)
 WHERE c.fecha>=make_date(p_anio,1,1) AND c.fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad) GROUP BY 1
 )
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,adjudicaciones DESC,organismo_id),'[]'::jsonb)
 FROM (SELECT n.organismo_id,n.organismo,coalesce(l.llamados,0) llamados,coalesce(a.adjudicaciones,0) adjudicaciones
 FROM names n LEFT JOIN l USING(organismo_id) LEFT JOIN a USING(organismo_id)
 WHERE l.llamados IS NOT NULL OR a.adjudicaciones IS NOT NULL ORDER BY 3 DESC,4 DESC,1 LIMIT 25)t
$$;
CREATE OR REPLACE FUNCTION public.obtener_perfil_organismo(
 p_anio integer,p_perfil text,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH l AS MATERIALIZED (
 SELECT fecha,modalidad_detalle,familias FROM indicadores.cache_busqueda_llamados
 WHERE p_anio IN (2025,2026) AND organismo_id=p_perfil AND (p_organismo IS NULL OR p_organismo=p_perfil)
 AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 ), a AS MATERIALIZED (
 SELECT fecha FROM indicadores.cache_filtro_adjudicaciones
 WHERE p_anio IN (2025,2026) AND organismo_id=p_perfil AND (p_organismo IS NULL OR p_organismo=p_perfil)
 AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 ), p AS MATERIALIZED (
 SELECT proveedor_id,proveedor,count(*) adjudicaciones
 FROM indicadores.cache_filtro_proveedores_dim
 WHERE p_anio IN (2025,2026) AND organismo_id=p_perfil AND (p_organismo IS NULL OR p_organismo=p_perfil)
 AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 GROUP BY 1,2
 ), fam_names AS (
 SELECT x.familia_codigo,max(x.familia) familia FROM jsonb_to_recordset(public.obtener_opciones_globales()->'categorias') x(familia_codigo integer,familia text) GROUP BY 1
 ), fam AS (
 SELECT f familia_codigo,count(*) llamados FROM l CROSS JOIN LATERAL unnest(CASE WHEN cardinality(familias)=0 THEN ARRAY[NULL::integer] ELSE familias END) f
 WHERE p_familia IS NULL OR f=p_familia GROUP BY 1
 ), mod AS (
 SELECT coalesce(nullif(trim(modalidad_detalle),''),'Sin modalidad registrada') nombre,count(*) llamados FROM l GROUP BY 1
 ), lm AS (SELECT extract(month from fecha)::integer mes,count(*) llamados FROM l GROUP BY 1),
 am AS (SELECT extract(month from fecha)::integer mes,count(*) adjudicaciones FROM a GROUP BY 1)
 SELECT jsonb_build_object(
 'llamados',(SELECT count(*) FROM l),'adjudicaciones',(SELECT count(*) FROM a),'proveedores',(SELECT count(DISTINCT proveedor_id) FROM p),
 'ultimo_llamado',(SELECT max(fecha) FROM l),'ultima_adjudicacion',(SELECT max(fecha) FROM a),
 'proveedores_top',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]') FROM (SELECT proveedor_id,coalesce(proveedor,proveedor_id) nombre,adjudicaciones FROM p ORDER BY 3 DESC,1 LIMIT 10)t),
 'modalidades',(SELECT coalesce(jsonb_agg(to_jsonb(mod) ORDER BY llamados DESC,nombre),'[]') FROM mod),
 'categorias',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,nombre),'[]') FROM (SELECT fam.familia_codigo,coalesce(n.familia,'Sin rubro identificado') nombre,fam.llamados FROM fam LEFT JOIN fam_names n USING(familia_codigo))t),
 'mensual',(SELECT jsonb_agg(jsonb_build_object('mes',m,'llamados',coalesce(lm.llamados,0),'adjudicaciones',coalesce(am.adjudicaciones,0)) ORDER BY m) FROM generate_series(1,12) m LEFT JOIN lm ON lm.mes=m LEFT JOIN am ON am.mes=m)
 )
$$;
REVOKE EXECUTE ON FUNCTION public.buscar_organismos_filtrados(integer,text,integer,text,text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.obtener_perfil_organismo(integer,text,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.buscar_organismos_filtrados(integer,text,integer,text,text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.obtener_perfil_organismo(integer,text,integer,text,text) TO anon,authenticated;
