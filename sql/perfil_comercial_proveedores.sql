-- Read-only supplier profiles over the existing refreshed award/provider snapshot.
CREATE INDEX IF NOT EXISTS cache_filtro_proveedores_dim_proveedor_fecha
 ON indicadores.cache_filtro_proveedores_dim(proveedor_id,fecha);
CREATE OR REPLACE FUNCTION public.buscar_proveedores_filtrados(
 p_anio integer,p_texto text,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]'::jsonb)
 FROM (SELECT proveedor_id,proveedor,count(*) adjudicaciones
 FROM indicadores.cache_filtro_proveedores_dim
 WHERE p_anio IN (2025,2026) AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND length(trim(p_texto))>=2 AND (strpos(lower(proveedor),lower(left(trim(p_texto),120)))>0 OR strpos(lower(proveedor_id),lower(left(trim(p_texto),120)))>0)
 AND (p_familia IS NULL OR p_familia=ANY(familias))
 AND (p_organismo IS NULL OR organismo_id=p_organismo)
 AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 GROUP BY 1,2 ORDER BY 3 DESC,1 LIMIT 25)t
$$;
CREATE OR REPLACE FUNCTION public.obtener_perfil_proveedor(
 p_anio integer,p_proveedor text,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH a AS MATERIALIZED (
 SELECT fecha,organismo_id,modalidad_detalle,familias
 FROM indicadores.cache_filtro_proveedores_dim
 WHERE p_anio IN (2025,2026) AND proveedor_id=p_proveedor
 AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(familias))
 AND (p_organismo IS NULL OR organismo_id=p_organismo)
 AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 ), o AS (SELECT organismo_id,count(*) adjudicaciones FROM a WHERE organismo_id IS NOT NULL GROUP BY 1),
 opts AS MATERIALIZED (SELECT public.obtener_opciones_globales() AS data),
 org_names AS (SELECT x.organismo_id,max(x.organismo) organismo FROM opts CROSS JOIN LATERAL jsonb_to_recordset(data->'organismos') x(organismo_id text,organismo text) GROUP BY 1),
 fam_names AS (SELECT x.familia_codigo,max(x.familia) familia FROM opts CROSS JOIN LATERAL jsonb_to_recordset(data->'categorias') x(familia_codigo integer,familia text) GROUP BY 1),
 fam AS (SELECT f AS familia_codigo,count(*) adjudicaciones FROM a CROSS JOIN LATERAL unnest(CASE WHEN cardinality(familias)=0 THEN ARRAY[NULL::integer] ELSE familias END) f WHERE p_familia IS NULL OR f=p_familia GROUP BY 1),
 modalities AS (SELECT coalesce(nullif(trim(modalidad_detalle),''),'Sin modalidad registrada') nombre,count(*) adjudicaciones FROM a GROUP BY 1),
 monthly AS (SELECT extract(month from fecha)::integer mes,count(*) adjudicaciones FROM a GROUP BY 1)
 SELECT jsonb_build_object(
 'adjudicaciones',(SELECT count(*) FROM a),
 'organismos',(SELECT count(*) FROM o),
 'rubros',(SELECT count(*) FROM fam WHERE familia_codigo IS NOT NULL),
 'ultima_fecha',(SELECT max(fecha) FROM a),
 'compradores',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,organismo_id),'[]') FROM (SELECT o.organismo_id,coalesce(n.organismo,o.organismo_id) nombre,o.adjudicaciones FROM o LEFT JOIN org_names n USING(organismo_id) ORDER BY 3 DESC,1 LIMIT 10)t),
 'modalidades',(SELECT coalesce(jsonb_agg(to_jsonb(modalities) ORDER BY adjudicaciones DESC,nombre),'[]') FROM modalities),
 'categorias',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,nombre),'[]') FROM (SELECT fam.familia_codigo,coalesce(n.familia,'Sin rubro identificado') nombre,fam.adjudicaciones FROM fam LEFT JOIN fam_names n USING(familia_codigo))t),
 'mensual',(SELECT jsonb_agg(jsonb_build_object('mes',m,'adjudicaciones',coalesce(monthly.adjudicaciones,0)) ORDER BY m) FROM generate_series(1,12) m LEFT JOIN monthly ON monthly.mes=m)
 )
$$;
REVOKE EXECUTE ON FUNCTION public.buscar_proveedores_filtrados(integer,text,integer,text,text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.obtener_perfil_proveedor(integer,text,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.buscar_proveedores_filtrados(integer,text,integer,text,text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.obtener_perfil_proveedor(integer,text,integer,text,text) TO anon,authenticated;
