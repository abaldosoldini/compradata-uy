-- Public explorer projection. Only official public tender fields are returned.
-- The definer is used solely to read the otherwise private normalized source tables.
CREATE OR REPLACE FUNCTION public.buscar_llamados_explorador(
 p_anio integer,p_texto text DEFAULT NULL,p_organismo text DEFAULT NULL,p_familia integer DEFAULT NULL,p_modalidad text DEFAULT NULL,
 p_plazo boolean DEFAULT false,p_limite integer DEFAULT 25,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 WITH page AS MATERIALIZED (
 SELECT c.ocid,c.titulo,c.estado,c.modalidad_detalle,c.organismo_id,c.organismo,c.fecha,
 (c.fecha_fin AT TIME ZONE 'UTC')::date fecha_cierre
 FROM indicadores.cache_busqueda_llamados c
 WHERE p_anio IN(2025,2026) AND c.fecha>=make_date(p_anio,1,1) AND c.fecha<make_date(p_anio+1,1,1)
 AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_familia IS NULL OR p_familia=ANY(c.familias))
 AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)
 AND (NOT coalesce(p_plazo,false) OR (c.estado='active' AND (c.fecha_fin AT TIME ZONE 'UTC')::date >= (now() AT TIME ZONE 'America/Montevideo')::date))
 AND (nullif(trim(p_texto),'') IS NULL OR strpos(lower(coalesce(c.titulo,'')),lower(left(trim(p_texto),200)))>0
 OR strpos(c.ocid,left(trim(p_texto),200))>0
 OR EXISTS(SELECT 1 FROM unnest(c.descripciones) d WHERE strpos(d,lower(left(trim(p_texto),200)))>0))
 ORDER BY c.fecha DESC,c.ocid LIMIT greatest(1,least(coalesce(p_limite,25),50)) OFFSET greatest(0,least(coalesce(p_offset,0),55000))
 )
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY fecha DESC,ocid),'[]'::jsonb)
 FROM (SELECT page.*,s.id_fuente,left(s.descripcion,500) descripcion FROM page LEFT JOIN public.llamados s USING(ocid))t
$$;
CREATE OR REPLACE FUNCTION public.obtener_detalle_llamado(p_anio integer,p_ocid text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 WITH l AS MATERIALIZED (
 SELECT c.ocid,c.titulo,c.estado,c.modalidad_detalle,c.organismo_id,c.organismo,c.fecha,
 (c.fecha_fin AT TIME ZONE 'UTC')::date fecha_cierre,s.id_fuente,left(s.descripcion,10000) descripcion
 FROM indicadores.cache_busqueda_llamados c JOIN public.llamados s USING(ocid)
 WHERE p_anio IN(2025,2026) AND c.ocid=p_ocid AND c.fecha>=make_date(p_anio,1,1) AND c.fecha<make_date(p_anio+1,1,1)
 ), items AS MATERIALIZED (
 SELECT i.ordinal,i.codigo_articulo_fuente codigo,left(i.descripcion,1500) articulo,i.cantidad,i.unidad
 FROM public.llamados_items i JOIN l USING(ocid)
 ), a AS MATERIALIZED (
 SELECT c.ocid,c.id_fuente,c.fecha FROM indicadores.cache_filtro_adjudicaciones c JOIN l USING(ocid)
 ), p AS MATERIALIZED (
 SELECT v.proveedor_id,v.proveedor nombre,count(*) adjudicaciones,max(a.fecha) ultima_fecha
 FROM indicadores.cache_filtro_proveedores v JOIN a USING(ocid,id_fuente)
 GROUP BY 1,2
 )
 SELECT to_jsonb(l)||jsonb_build_object(
 'total_items',(SELECT count(*) FROM items),'items',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY ordinal),'[]'::jsonb) FROM (SELECT * FROM items ORDER BY ordinal LIMIT 100)t),
 'adjudicaciones_activas',(SELECT count(*) FROM a),'total_proveedores',(SELECT count(DISTINCT proveedor_id) FROM p),
 'proveedores',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]'::jsonb) FROM (SELECT * FROM p ORDER BY adjudicaciones DESC,proveedor_id LIMIT 100)t),
 'ultima_adjudicacion',(SELECT max(fecha) FROM a),
 'corte_fuente',(SELECT corte FROM indicadores.cache_corte_comparacion)
 ) FROM l
$$;
REVOKE ALL ON FUNCTION public.buscar_llamados_explorador(integer,text,text,integer,text,boolean,integer,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.obtener_detalle_llamado(integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.buscar_llamados_explorador(integer,text,text,integer,text,boolean,integer,integer) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.obtener_detalle_llamado(integer,text) TO anon,authenticated;
