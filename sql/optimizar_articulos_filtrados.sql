-- Index the remaining selective paths (specific buying organization).
CREATE INDEX cache_filtro_adjudicaciones_org_fecha ON indicadores.cache_filtro_adjudicaciones(organismo_id,fecha);
CREATE INDEX cache_busqueda_llamados_org_fecha ON indicadores.cache_busqueda_llamados(organismo_id,fecha);
CREATE INDEX cache_filtro_categorias_org_fecha ON indicadores.cache_filtro_categorias(organismo_id,fecha);
CREATE MATERIALIZED VIEW indicadores.cache_catalogo_familias AS SELECT codigo,familia_codigo FROM public.catalogo_articulos;
CREATE UNIQUE INDEX cache_catalogo_familias_codigo ON indicadores.cache_catalogo_familias(codigo);
REVOKE ALL ON indicadores.cache_catalogo_familias FROM PUBLIC,anon,authenticated;
GRANT SELECT ON indicadores.cache_catalogo_familias TO anon,authenticated;
ANALYZE indicadores.cache_catalogo_familias;
CREATE FUNCTION indicadores.obtener_articulos_directos(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_texto text DEFAULT NULL,p_limite integer DEFAULT 20,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
WITH a AS MATERIALIZED (SELECT * FROM indicadores.cache_filtro_adjudicaciones WHERE fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1) AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_organismo IS NULL OR organismo_id=p_organismo) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)),
 articles AS MATERIALIZED (SELECT i.*,a.fecha FROM indicadores.cache_filtro_articulos i JOIN a ON a.ocid=i.ocid AND a.id_fuente=i.adjudicacion_id WHERE p_familia IS NULL OR i.familia_codigo=p_familia),
 filas AS (SELECT codigo,articulo,count(*) adjudicaciones,max(fecha) ultima_fecha FROM articles WHERE nullif(trim(p_texto),'') IS NULL OR strpos(lower(articulo),lower(left(trim(p_texto),200)))>0 OR strpos(codigo,left(trim(p_texto),200))>0 GROUP BY 1,2),
 pagina AS (SELECT codigo,articulo,adjudicaciones FROM filas ORDER BY adjudicaciones DESC,codigo LIMIT greatest(1,least(coalesce(p_limite,20),50)) OFFSET greatest(0,least(coalesce(p_offset,0),100000)))
SELECT jsonb_build_object('articulos',(SELECT coalesce(jsonb_agg(to_jsonb(pagina) ORDER BY adjudicaciones DESC,codigo),'[]') FROM pagina),'total_articulos',(SELECT count(*) FROM filas),'adjudicaciones',(SELECT count(*) FROM a),'con_catalogo',(SELECT count(DISTINCT (ocid,adjudicacion_id)) FROM articles),'ultima_fecha',(SELECT max(fecha) FROM articles),'ultima_fecha_resultados',(SELECT max(ultima_fecha) FROM filas),'total_anual',(SELECT count(*) FROM a),'sin_modalidad',(SELECT count(*) FROM a WHERE nullif(trim(modalidad_detalle),'') IS NULL),'modalidades','[]'::jsonb)
$$;
REVOKE EXECUTE ON FUNCTION indicadores.obtener_articulos_directos(integer,integer,text,text,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION indicadores.obtener_articulos_directos(integer,integer,text,text,text,integer,integer) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.obtener_articulos_filtrados(p_anio integer,p_familia integer DEFAULT NULL,p_organismo text DEFAULT NULL,p_modalidad text DEFAULT NULL,p_texto text DEFAULT NULL,p_limite integer DEFAULT 20,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $$
DECLARE scope indicadores.cache_indicadores_amplios%ROWTYPE; result jsonb;
BEGIN
 IF p_organismo IS NOT NULL THEN RETURN indicadores.obtener_articulos_directos(p_anio,p_familia,p_organismo,p_modalidad,p_texto,p_limite,p_offset); END IF;
 SELECT * INTO scope FROM indicadores.cache_indicadores_amplios WHERE anio=p_anio AND fam=coalesce(p_familia,-1) AND mod=coalesce(p_modalidad,'');
 IF NOT FOUND THEN RETURN indicadores.obtener_articulos_directos(p_anio,p_familia,p_organismo,p_modalidad,p_texto,p_limite,p_offset); END IF;
 WITH filas AS MATERIALIZED (
 SELECT c.codigo,c.articulo,sum(c.adjudicaciones)::bigint adjudicaciones,max(c.ultima_fecha) ultima_fecha
 FROM indicadores.cache_articulos_adjudicados c JOIN indicadores.cache_catalogo_familias f USING(codigo)
 WHERE c.anio=p_anio AND NOT c.resumen AND (p_familia IS NULL OR f.familia_codigo=p_familia)
 AND (p_modalidad IS NULL OR c.modalidad=p_modalidad)
 AND (nullif(trim(p_texto),'') IS NULL OR strpos(lower(c.articulo),lower(left(trim(p_texto),200)))>0 OR strpos(c.codigo,left(trim(p_texto),200))>0)
 GROUP BY 1,2
 ), pagina AS (SELECT codigo,articulo,adjudicaciones FROM filas ORDER BY adjudicaciones DESC,codigo LIMIT greatest(1,least(coalesce(p_limite,20),50)) OFFSET greatest(0,least(coalesce(p_offset,0),100000)))
 SELECT jsonb_build_object('articulos',(SELECT coalesce(jsonb_agg(to_jsonb(pagina) ORDER BY adjudicaciones DESC,codigo),'[]') FROM pagina),'total_articulos',(SELECT count(*) FROM filas),'adjudicaciones',scope.datos->'summary'->'adjudicaciones','con_catalogo',scope.con_catalogo,'ultima_fecha',scope.ultima_fecha,'ultima_fecha_resultados',(SELECT max(ultima_fecha) FROM filas),'total_anual',scope.datos->'summary'->'adjudicaciones','sin_modalidad',scope.sin_modalidad,'modalidades','[]'::jsonb) INTO result;
 RETURN result;
END
$$;
