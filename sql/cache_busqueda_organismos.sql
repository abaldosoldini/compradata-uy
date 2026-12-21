-- Compact exact annual counts per organisation and global filter combination.
CREATE MATERIALIZED VIEW indicadores.cache_busqueda_organismos AS
WITH events AS (
 SELECT extract(year from fecha)::integer anio,organismo_id,familias,modalidad_detalle,1::integer l,0::integer a
 FROM indicadores.cache_busqueda_llamados WHERE fecha>='2025-01-01' AND fecha<'2027-01-01' AND organismo_id IS NOT NULL
 UNION ALL
 SELECT extract(year from fecha)::integer anio,organismo_id,familias,modalidad_detalle,0,1
 FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>='2025-01-01' AND fecha<'2027-01-01' AND organismo_id IS NOT NULL
)
SELECT anio,organismo_id,fam,mod,sum(l) llamados,sum(a) adjudicaciones
FROM events
CROSS JOIN LATERAL unnest(array_prepend(-1,array_remove(familias,NULL))) fam
CROSS JOIN LATERAL unnest(CASE WHEN coalesce(modalidad_detalle,'')='' THEN ARRAY['']::text[] ELSE ARRAY['',modalidad_detalle] END) mod
GROUP BY 1,2,3,4;
CREATE UNIQUE INDEX cache_busqueda_organismos_scope ON indicadores.cache_busqueda_organismos(anio,fam,mod,organismo_id);
REVOKE ALL ON indicadores.cache_busqueda_organismos FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_busqueda_organismos TO anon,authenticated;
ANALYZE indicadores.cache_busqueda_organismos;
CREATE OR REPLACE FUNCTION public.buscar_organismos_filtrados(
 p_anio integer,p_texto text,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH names AS (
 SELECT x.organismo_id,max(x.organismo) organismo
 FROM jsonb_to_recordset(public.obtener_opciones_globales()->'organismos') x(organismo_id text,organismo text)
 WHERE length(trim(p_texto))>=2
 AND (strpos(lower(x.organismo),lower(left(trim(p_texto),120)))>0 OR strpos(lower(x.organismo_id),lower(left(trim(p_texto),120)))>0)
 AND (p_organismo IS NULL OR x.organismo_id=p_organismo)
 GROUP BY 1
 )
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,adjudicaciones DESC,organismo_id),'[]'::jsonb)
 FROM (SELECT n.organismo_id,n.organismo,c.llamados,c.adjudicaciones
 FROM names n JOIN indicadores.cache_busqueda_organismos c USING(organismo_id)
 WHERE c.anio=p_anio AND c.fam=coalesce(p_familia,-1) AND c.mod=coalesce(p_modalidad,'')
 ORDER BY 3 DESC,4 DESC,1 LIMIT 25)t
$$;
