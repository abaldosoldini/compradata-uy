\set ON_ERROR_STOP on
\ir 001_periodos_historicos.guard.sql

CREATE SCHEMA publicacion AUTHORIZATION compradata_bootstrap;
REVOKE ALL ON SCHEMA publicacion FROM PUBLIC;

CREATE TABLE publicacion.periodos (
    anio integer PRIMARY KEY CHECK (anio BETWEEN 2017 AND 9998),
    habilitado boolean NOT NULL,
    validacion text NOT NULL CHECK (btrim(validacion) <> ''),
    actualizacion_fuente date,
    snapshot_validado text REFERENCES etl.etl_runs(sha256),
    procesamiento timestamptz,
    publicado_en timestamptz,
    retirado_en timestamptz,
    CHECK (NOT habilitado OR retirado_en IS NULL)
);
REVOKE ALL ON publicacion.periodos FROM PUBLIC;

-- Los años vigentes conservan el corte mostrado antes de la migración.
-- Se dejan nulas las fechas históricas de procesamiento y publicación sin evidencia.
INSERT INTO publicacion.periodos (anio, habilitado, validacion, actualizacion_fuente)
SELECT a.anio, true, 'Ratificación de cobertura pública anterior a la migración', c.corte
FROM (VALUES (2025), (2026)) a(anio) CROSS JOIN indicadores.cache_corte_comparacion c;

CREATE VIEW publicacion.periodos_activos AS
SELECT anio, make_date(anio, 1, 1) AS inicio, make_date(anio + 1, 1, 1) AS fin,
       actualizacion_fuente, procesamiento, publicado_en
FROM publicacion.periodos WHERE habilitado;

CREATE FUNCTION indicadores.corte_publicado() RETURNS date
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
RETURN (SELECT max(actualizacion_fuente) FROM publicacion.periodos_activos);

CREATE FUNCTION indicadores.periodo_publicado(p_anio integer) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
RETURN EXISTS (SELECT FROM publicacion.periodos_activos WHERE anio = p_anio);

CREATE FUNCTION indicadores.rechazar_periodo() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    RAISE SQLSTATE 'PT403' USING MESSAGE = 'Período no publicado';
END;
$$;

REVOKE ALL ON FUNCTION indicadores.corte_publicado(), indicadores.periodo_publicado(integer),
    indicadores.rechazar_periodo() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION indicadores.corte_publicado() TO anon, compradata_reader;
GRANT EXECUTE ON FUNCTION indicadores.periodo_publicado(integer), indicadores.rechazar_periodo() TO anon;

CREATE FUNCTION compradata_api.obtener_periodos_habilitados() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
RETURN (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'anio', p.anio, 'actualizacion_fuente', p.actualizacion_fuente,
        'procesamiento', p.procesamiento, 'publicado_en', p.publicado_en
    ) ORDER BY p.anio DESC), '[]'::jsonb)
    FROM publicacion.periodos_activos p
    WHERE EXISTS (SELECT FROM indicadores.cache_busqueda_llamados l WHERE l.fecha >= p.inicio AND l.fecha < p.fin)
       OR EXISTS (SELECT FROM indicadores.cache_filtro_adjudicaciones a WHERE a.fecha >= p.inicio AND a.fecha < p.fin)
);
REVOKE ALL ON FUNCTION compradata_api.obtener_periodos_habilitados() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION compradata_api.obtener_periodos_habilitados() TO anon;

-- Interfaz de operación privada. El snapshot usado como evidencia puede contener eventos de otros años.
CREATE PROCEDURE publicacion.configurar_periodo(
    p_anio integer, p_publicar boolean, p_validacion text,
    p_actualizacion_fuente date, p_sha256 text
)
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
    fecha_procesamiento timestamptz;
BEGIN
    IF NOT pg_try_advisory_xact_lock(496843206) THEN
        RAISE EXCEPTION 'Hay una importación u operación de publicación en curso';
    END IF;
    IF p_anio IS NULL OR p_anio NOT BETWEEN 2017 AND 9998 OR p_publicar IS NULL
       OR nullif(btrim(p_validacion), '') IS NULL THEN
        RAISE EXCEPTION 'Indicá un año, una decisión y su referencia de validación';
    END IF;

    IF p_publicar THEN
        SELECT finished_at INTO STRICT fecha_procesamiento FROM etl.etl_runs WHERE sha256 = p_sha256;
        IF NOT EXISTS (
            SELECT FROM indicadores.cache_busqueda_llamados
            WHERE fecha >= make_date(p_anio, 1, 1) AND fecha < make_date(p_anio + 1, 1, 1)
        ) AND NOT EXISTS (
            SELECT FROM indicadores.cache_filtro_adjudicaciones
            WHERE fecha >= make_date(p_anio, 1, 1) AND fecha < make_date(p_anio + 1, 1, 1)
        ) THEN
            RAISE EXCEPTION 'El período carece de eventos disponibles';
        END IF;

        INSERT INTO publicacion.periodos (anio, habilitado, validacion, actualizacion_fuente,
                                           snapshot_validado, procesamiento, publicado_en)
        VALUES (p_anio, true, p_validacion, p_actualizacion_fuente, p_sha256,
                fecha_procesamiento, clock_timestamp())
        ON CONFLICT (anio) DO UPDATE SET
            habilitado = true,
            validacion = excluded.validacion,
            actualizacion_fuente = excluded.actualizacion_fuente,
            snapshot_validado = excluded.snapshot_validado,
            procesamiento = excluded.procesamiento,
            publicado_en = CASE WHEN periodos.habilitado THEN periodos.publicado_en ELSE excluded.publicado_en END,
            retirado_en = NULL;
    ELSE
        UPDATE publicacion.periodos SET habilitado = false, retirado_en = clock_timestamp(), validacion = p_validacion
        WHERE anio = p_anio AND habilitado;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'El período no está publicado';
        END IF;
    END IF;

    REFRESH MATERIALIZED VIEW indicadores.cache_opciones_globales;
    REFRESH MATERIALIZED VIEW indicadores.cache_indicadores_amplios;
    REFRESH MATERIALIZED VIEW indicadores.cache_busqueda_organismos;
END;
$$;
REVOKE ALL ON PROCEDURE publicacion.configurar_periodo(integer,boolean,text,date,text) FROM PUBLIC;


DROP MATERIALIZED VIEW indicadores.cache_opciones_globales RESTRICT;
CREATE MATERIALIZED VIEW indicadores.cache_opciones_globales AS
SELECT ( SELECT jsonb_build_object('categorias', ( SELECT COALESCE(jsonb_agg(to_jsonb(t.*) ORDER BY t.familia), '[]'::jsonb) AS "coalesce"
                   FROM ( SELECT DISTINCT cache_categorias.familia_codigo,
                            cache_categorias.familia
                           FROM indicadores.cache_categorias
                          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE periodo.anio = cache_categorias.anio) AND cache_categorias.familia_codigo IS NOT NULL
                        UNION
                         SELECT DISTINCT cache_filtro_articulos.familia_codigo,
                            cache_filtro_articulos.familia
                           FROM indicadores.cache_filtro_articulos
                          JOIN indicadores.cache_filtro_adjudicaciones a
                            ON (a.ocid, a.id_fuente) = (cache_filtro_articulos.ocid, cache_filtro_articulos.adjudicacion_id)
                          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE a.fecha >= periodo.inicio AND a.fecha < periodo.fin)) t), 'organismos', ( SELECT COALESCE(jsonb_agg(to_jsonb(t.*) ORDER BY t.organismo), '[]'::jsonb) AS "coalesce"
                   FROM ( SELECT DISTINCT cache_organismos.organismo_id,
                            cache_organismos.organismo
                           FROM indicadores.cache_organismos
                          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE periodo.anio = cache_organismos.anio) AND cache_organismos.organismo_id IS NOT NULL
                        UNION
                         SELECT DISTINCT cache_filtro_adjudicaciones.organismo_id,
                            cache_filtro_adjudicaciones.organismo
                           FROM indicadores.cache_filtro_adjudicaciones
                          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE cache_filtro_adjudicaciones.fecha >= periodo.inicio AND cache_filtro_adjudicaciones.fecha < periodo.fin) AND cache_filtro_adjudicaciones.organismo_id IS NOT NULL) t), 'modalidades', ( SELECT COALESCE(jsonb_agg(to_jsonb(t.*) ORDER BY t.modalidad_detalle), '[]'::jsonb) AS "coalesce"
                   FROM ( SELECT DISTINCT cache_modalidades.modalidad_detalle
                           FROM indicadores.cache_modalidades
                          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE periodo.anio = cache_modalidades.anio) AND NULLIF(TRIM(BOTH FROM cache_modalidades.modalidad_detalle), ''::text) IS NOT NULL
                        UNION
                         SELECT DISTINCT cache_filtro_adjudicaciones.modalidad_detalle
                           FROM indicadores.cache_filtro_adjudicaciones
                          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE cache_filtro_adjudicaciones.fecha >= periodo.inicio AND cache_filtro_adjudicaciones.fecha < periodo.fin) AND NULLIF(TRIM(BOTH FROM cache_filtro_adjudicaciones.modalidad_detalle), ''::text) IS NOT NULL) t)) AS jsonb_build_object) AS opciones;

ALTER MATERIALIZED VIEW indicadores.cache_opciones_globales OWNER TO compradata_bootstrap;
REVOKE ALL ON indicadores.cache_opciones_globales FROM PUBLIC, authenticated;
GRANT SELECT ON indicadores.cache_opciones_globales TO anon, compras_publicas_uy_backend;
ANALYZE indicadores.cache_opciones_globales;

DROP MATERIALIZED VIEW indicadores.cache_indicadores_amplios RESTRICT;
CREATE MATERIALIZED VIEW indicadores.cache_indicadores_amplios AS
WITH l AS MATERIALIZED (
         SELECT EXTRACT(year FROM c.fecha)::integer AS anio,
            f.fam,
            m.mod,
            c.fecha,
            c.organismo_id,
            c.organismo,
            c.modalidad_detalle
           FROM indicadores.cache_busqueda_llamados c
             CROSS JOIN LATERAL ( SELECT '-1'::integer AS fam
                UNION ALL
                 SELECT unnest(c.familias) AS unnest) f
             CROSS JOIN LATERAL ( SELECT ''::text AS mod
                UNION ALL
                 SELECT c.modalidad_detalle
                  WHERE NULLIF(TRIM(BOTH FROM c.modalidad_detalle), ''::text) IS NOT NULL) m
          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE c.fecha >= periodo.inicio AND c.fecha < periodo.fin)
        ), a AS MATERIALIZED (
         SELECT EXTRACT(year FROM c.fecha)::integer AS anio,
            f.fam,
            m.mod,
            c.fecha,
            c.modalidad_detalle,
            cardinality(c.familias) > 0 AS con_catalogo
           FROM indicadores.cache_filtro_adjudicaciones c
             CROSS JOIN LATERAL ( SELECT '-1'::integer AS fam
                UNION ALL
                 SELECT unnest(c.familias) AS unnest) f
             CROSS JOIN LATERAL ( SELECT ''::text AS mod
                UNION ALL
                 SELECT c.modalidad_detalle
                  WHERE NULLIF(TRIM(BOTH FROM c.modalidad_detalle), ''::text) IS NOT NULL) m
          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE c.fecha >= periodo.inicio AND c.fecha < periodo.fin)
        ), p AS MATERIALIZED (
         SELECT EXTRACT(year FROM c.fecha)::integer AS anio,
            f.fam,
            m.mod,
            c.proveedor_id,
            c.proveedor,
            count(*) AS adjudicaciones,
            max(c.fecha) AS fecha
           FROM indicadores.cache_filtro_proveedores_dim c
             CROSS JOIN LATERAL ( SELECT '-1'::integer AS fam
                UNION ALL
                 SELECT unnest(c.familias) AS unnest) f
             CROSS JOIN LATERAL ( SELECT ''::text AS mod
                UNION ALL
                 SELECT c.modalidad_detalle
                  WHERE NULLIF(TRIM(BOTH FROM c.modalidad_detalle), ''::text) IS NOT NULL) m
          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE c.fecha >= periodo.inicio AND c.fecha < periodo.fin)
          GROUP BY (EXTRACT(year FROM c.fecha)::integer), f.fam, m.mod, c.proveedor_id, c.proveedor
        ), cm AS MATERIALIZED (
         SELECT EXTRACT(year FROM c.fecha)::integer AS anio,
            f.fam,
            m.mod,
            c.familia_codigo,
            c.familia,
            COALESCE(NULLIF(TRIM(BOTH FROM c.modalidad_detalle), ''::text), 'Sin modalidad registrada'::text) AS modalidad,
            count(DISTINCT c.ocid) AS llamados,
            max(c.fecha) AS ultima_fecha
           FROM indicadores.cache_filtro_categorias c
             CROSS JOIN LATERAL ( SELECT '-1'::integer AS fam
                UNION ALL
                 SELECT c.familia_codigo
                  WHERE c.familia_codigo IS NOT NULL) f
             CROSS JOIN LATERAL ( SELECT ''::text AS mod
                UNION ALL
                 SELECT c.modalidad_detalle
                  WHERE NULLIF(TRIM(BOTH FROM c.modalidad_detalle), ''::text) IS NOT NULL) m
          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE c.fecha >= periodo.inicio AND c.fecha < periodo.fin)
          GROUP BY (EXTRACT(year FROM c.fecha)::integer), f.fam, m.mod, c.familia_codigo, c.familia, (COALESCE(NULLIF(TRIM(BOTH FROM c.modalidad_detalle), ''::text), 'Sin modalidad registrada'::text))
        ), ls AS (
         SELECT l.anio,
            l.fam,
            l.mod,
            count(*) AS llamados,
            count(DISTINCT l.organismo_id) AS organismos,
            max(l.fecha) AS ultimo_llamado
           FROM l
          GROUP BY l.anio, l.fam, l.mod
        ), asu AS (
         SELECT a.anio,
            a.fam,
            a.mod,
            count(*) AS adjudicaciones,
            max(a.fecha) AS ultima_adjudicacion,
            count(*) FILTER (WHERE a.con_catalogo) AS con_catalogo,
            count(*) FILTER (WHERE NULLIF(TRIM(BOTH FROM a.modalidad_detalle), ''::text) IS NULL) AS sin_modalidad,
            max(a.fecha) FILTER (WHERE a.con_catalogo) AS ultima_fecha
           FROM a
          GROUP BY a.anio, a.fam, a.mod
        ), ps AS (
         SELECT p.anio,
            p.fam,
            p.mod,
            count(DISTINCT p.proveedor_id) AS proveedores,
            max(p.fecha) AS ultima_adjudicacion_proveedor
           FROM p
          GROUP BY p.anio, p.fam, p.mod
        ), scope AS (
         SELECT ls_1.anio,
            ls_1.fam,
            ls_1.mod
           FROM ls ls_1
        UNION
         SELECT asu_1.anio,
            asu_1.fam,
            asu_1.mod
           FROM asu asu_1
        ), lm AS (
         SELECT l.anio,
            l.fam,
            l.mod,
            EXTRACT(month FROM l.fecha)::integer AS mes,
            count(*) AS llamados
           FROM l
          GROUP BY l.anio, l.fam, l.mod, (EXTRACT(month FROM l.fecha)::integer)
        ), am AS (
         SELECT a.anio,
            a.fam,
            a.mod,
            EXTRACT(month FROM a.fecha)::integer AS mes,
            count(*) AS adjudicaciones
           FROM a
          GROUP BY a.anio, a.fam, a.mod, (EXTRACT(month FROM a.fecha)::integer)
        ), monthly AS (
         SELECT s_1.anio,
            s_1.fam,
            s_1.mod,
            jsonb_agg(jsonb_build_object('mes', make_date(s_1.anio, m.m, 1), 'llamados', COALESCE(lm.llamados, 0::bigint), 'adjudicaciones', COALESCE(am.adjudicaciones, 0::bigint)) ORDER BY m.m) AS datos
           FROM scope s_1
             CROSS JOIN generate_series(1, 12) m(m)
             LEFT JOIN lm ON lm.anio = s_1.anio AND lm.fam = s_1.fam AND lm.mod = s_1.mod AND lm.mes = m.m
             LEFT JOIN am ON am.anio = s_1.anio AND am.fam = s_1.fam AND am.mod = s_1.mod AND am.mes = m.m
          GROUP BY s_1.anio, s_1.fam, s_1.mod
        ), br AS (
         SELECT l.anio,
            l.fam,
            l.mod,
            l.organismo_id,
            l.organismo,
            count(*) AS llamados,
            row_number() OVER (PARTITION BY l.anio, l.fam, l.mod ORDER BY (count(*)) DESC, (l.organismo_id COLLATE "C"), (l.organismo COLLATE "C")) AS rn
           FROM l
          GROUP BY l.anio, l.fam, l.mod, l.organismo_id, l.organismo
        ), buyers AS (
         SELECT br.anio,
            br.fam,
            br.mod,
            jsonb_agg(jsonb_build_object('organismo_id', br.organismo_id, 'organismo', br.organismo, 'llamados', br.llamados) ORDER BY br.rn) AS datos
           FROM br
          WHERE br.rn <= 10
          GROUP BY br.anio, br.fam, br.mod
        ), pr AS (
         SELECT p.anio,
            p.fam,
            p.mod,
            p.proveedor_id,
            p.proveedor,
            p.adjudicaciones,
            p.fecha,
            row_number() OVER (PARTITION BY p.anio, p.fam, p.mod ORDER BY p.adjudicaciones DESC, p.proveedor_id) AS rn
           FROM p
        ), suppliers AS (
         SELECT pr.anio,
            pr.fam,
            pr.mod,
            jsonb_agg(jsonb_build_object('proveedor_id', pr.proveedor_id, 'proveedor', pr.proveedor, 'adjudicaciones', pr.adjudicaciones) ORDER BY pr.rn) AS datos
           FROM pr
          WHERE pr.rn <= 10
          GROUP BY pr.anio, pr.fam, pr.mod
        ), ca AS (
         SELECT cm.anio,
            cm.fam,
            cm.mod,
            cm.familia_codigo,
            cm.familia,
            sum(cm.llamados) AS llamados
           FROM cm
          GROUP BY cm.anio, cm.fam, cm.mod, cm.familia_codigo, cm.familia
        ), categories AS (
         SELECT ca.anio,
            ca.fam,
            ca.mod,
            jsonb_agg(jsonb_build_object('familia_codigo', ca.familia_codigo, 'familia', ca.familia, 'llamados', ca.llamados) ORDER BY ca.llamados DESC) AS datos
           FROM ca
          GROUP BY ca.anio, ca.fam, ca.mod
        ), cmod AS (
         SELECT cm.anio,
            cm.fam,
            cm.mod,
            max(cm.ultima_fecha) AS ultimo_rubro,
            jsonb_agg(jsonb_build_object('familia_codigo', cm.familia_codigo, 'familia', cm.familia, 'modalidad', cm.modalidad, 'llamados', cm.llamados, 'ultima_fecha', cm.ultima_fecha) ORDER BY cm.familia_codigo, cm.modalidad) AS datos
           FROM cm
          GROUP BY cm.anio, cm.fam, cm.mod
        ), mo AS (
         SELECT l.anio,
            l.fam,
            l.mod,
            l.modalidad_detalle,
            count(*) AS llamados
           FROM l
          GROUP BY l.anio, l.fam, l.mod, l.modalidad_detalle
        ), modalities AS (
         SELECT mo.anio,
            mo.fam,
            mo.mod,
            jsonb_agg(jsonb_build_object('modalidad_detalle', mo.modalidad_detalle, 'llamados', mo.llamados) ORDER BY mo.llamados DESC) AS datos
           FROM mo
          GROUP BY mo.anio, mo.fam, mo.mod
        )
 SELECT s.anio,
    s.fam,
    s.mod,
    jsonb_build_object('summary', jsonb_build_object('llamados', COALESCE(ls.llamados, 0::bigint), 'adjudicaciones', COALESCE(asu.adjudicaciones, 0::bigint), 'organismos', COALESCE(ls.organismos, 0::bigint), 'proveedores', COALESCE(ps.proveedores, 0::bigint), 'ultimo_llamado', ls.ultimo_llamado, 'ultima_adjudicacion', asu.ultima_adjudicacion, 'ultimo_rubro', cmod.ultimo_rubro, 'ultima_adjudicacion_proveedor', ps.ultima_adjudicacion_proveedor, 'actualizacion_fuente', indicadores.corte_publicado()), 'monthly', monthly.datos, 'buyers', COALESCE(buyers.datos, '[]'::jsonb), 'suppliers', COALESCE(suppliers.datos, '[]'::jsonb), 'categories', COALESCE(categories.datos, '[]'::jsonb), 'modalities', COALESCE(modalities.datos, '[]'::jsonb), 'categoryModalities', COALESCE(cmod.datos, '[]'::jsonb)) AS datos,
    COALESCE(asu.con_catalogo, 0::bigint) AS con_catalogo,
    COALESCE(asu.sin_modalidad, 0::bigint) AS sin_modalidad,
    asu.ultima_fecha
   FROM scope s
     LEFT JOIN ls USING (anio, fam, mod)
     LEFT JOIN asu USING (anio, fam, mod)
     LEFT JOIN ps USING (anio, fam, mod)
     LEFT JOIN monthly USING (anio, fam, mod)
     LEFT JOIN buyers USING (anio, fam, mod)
     LEFT JOIN suppliers USING (anio, fam, mod)
     LEFT JOIN categories USING (anio, fam, mod)
     LEFT JOIN cmod USING (anio, fam, mod)
     LEFT JOIN modalities USING (anio, fam, mod);
CREATE UNIQUE INDEX cache_indicadores_amplios_idx ON indicadores.cache_indicadores_amplios USING btree (anio, fam, mod);
ALTER MATERIALIZED VIEW indicadores.cache_indicadores_amplios OWNER TO compradata_bootstrap;
REVOKE ALL ON indicadores.cache_indicadores_amplios FROM PUBLIC, authenticated;
GRANT SELECT ON indicadores.cache_indicadores_amplios TO anon, compras_publicas_uy_backend;
ANALYZE indicadores.cache_indicadores_amplios;

DROP MATERIALIZED VIEW indicadores.cache_busqueda_organismos RESTRICT;
CREATE MATERIALIZED VIEW indicadores.cache_busqueda_organismos AS
WITH events AS (
         SELECT EXTRACT(year FROM cache_busqueda_llamados.fecha)::integer AS anio,
            cache_busqueda_llamados.organismo_id,
            cache_busqueda_llamados.familias,
            cache_busqueda_llamados.modalidad_detalle,
            1 AS l,
            0 AS a
           FROM indicadores.cache_busqueda_llamados
          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE cache_busqueda_llamados.fecha >= periodo.inicio AND cache_busqueda_llamados.fecha < periodo.fin) AND cache_busqueda_llamados.organismo_id IS NOT NULL
        UNION ALL
         SELECT EXTRACT(year FROM cache_filtro_adjudicaciones.fecha)::integer AS anio,
            cache_filtro_adjudicaciones.organismo_id,
            cache_filtro_adjudicaciones.familias,
            cache_filtro_adjudicaciones.modalidad_detalle,
            0,
            1
           FROM indicadores.cache_filtro_adjudicaciones
          WHERE EXISTS (SELECT FROM publicacion.periodos_activos periodo WHERE cache_filtro_adjudicaciones.fecha >= periodo.inicio AND cache_filtro_adjudicaciones.fecha < periodo.fin) AND cache_filtro_adjudicaciones.organismo_id IS NOT NULL
        )
 SELECT events.anio,
    events.organismo_id,
    fam.fam,
    mod.mod,
    sum(events.l) AS llamados,
    sum(events.a) AS adjudicaciones
   FROM events
     CROSS JOIN LATERAL unnest(array_prepend('-1'::integer, array_remove(events.familias, NULL::integer))) fam(fam)
     CROSS JOIN LATERAL unnest(
        CASE
            WHEN COALESCE(events.modalidad_detalle, ''::text) = ''::text THEN ARRAY[''::text]
            ELSE ARRAY[''::text, events.modalidad_detalle]
        END) mod(mod)
  GROUP BY events.anio, events.organismo_id, fam.fam, mod.mod;
CREATE UNIQUE INDEX cache_busqueda_organismos_scope ON indicadores.cache_busqueda_organismos USING btree (anio, fam, mod, organismo_id);
ALTER MATERIALIZED VIEW indicadores.cache_busqueda_organismos OWNER TO compradata_bootstrap;
REVOKE ALL ON indicadores.cache_busqueda_organismos FROM PUBLIC, authenticated;
GRANT SELECT ON indicadores.cache_busqueda_organismos TO anon, compras_publicas_uy_backend;
ANALYZE indicadores.cache_busqueda_organismos;

CREATE OR REPLACE FUNCTION indicadores.obtener_indicadores_directos(p_anio integer, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text, p_mes_desde integer DEFAULT 1, p_mes_hasta integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
WITH limites AS (SELECT make_date(p_anio,p_mes_desde,1) inicio,(make_date(p_anio,p_mes_hasta,1)+interval '1 month')::date fin),
 l AS MATERIALIZED (SELECT c.ocid,c.fecha,c.organismo_id,c.organismo,c.modalidad_detalle FROM indicadores.cache_busqueda_llamados c, limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 a AS MATERIALIZED (SELECT c.fecha FROM indicadores.cache_filtro_adjudicaciones c, limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(c.familias)) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 p AS MATERIALIZED (SELECT v.proveedor_id,v.proveedor,count(*) AS adjudicaciones,max(v.fecha) AS fecha FROM indicadores.cache_filtro_proveedores_dim v,limites d WHERE v.fecha>=d.inicio AND v.fecha<d.fin AND (p_familia IS NULL OR p_familia=ANY(v.familias)) AND (p_organismo IS NULL OR v.organismo_id=p_organismo) AND (p_modalidad IS NULL OR v.modalidad_detalle=p_modalidad) GROUP BY 1,2),
 cats AS MATERIALIZED (SELECT c.ocid,c.fecha,c.familia_codigo,c.familia,c.modalidad_detalle FROM indicadores.cache_filtro_categorias c,limites d WHERE c.fecha>=d.inicio AND c.fecha<d.fin AND (p_familia IS NULL OR c.familia_codigo=p_familia) AND (p_organismo IS NULL OR c.organismo_id=p_organismo) AND (p_modalidad IS NULL OR c.modalidad_detalle=p_modalidad)),
 cm AS (SELECT familia_codigo,familia,coalesce(nullif(trim(modalidad_detalle),''),'Sin modalidad registrada') modalidad,count(DISTINCT ocid) llamados,max(fecha) ultima_fecha FROM cats GROUP BY 1,2,3)
SELECT jsonb_build_object(
 'summary',jsonb_build_object('llamados',(SELECT count(*) FROM l),'adjudicaciones',(SELECT count(*) FROM a),'organismos',(SELECT count(DISTINCT organismo_id) FROM l),'proveedores',(SELECT count(DISTINCT proveedor_id) FROM p),'ultimo_llamado',(SELECT max(fecha) FROM l),'ultima_adjudicacion',(SELECT max(fecha) FROM a),'ultimo_rubro',(SELECT max(fecha) FROM cats),'ultima_adjudicacion_proveedor',(SELECT max(fecha) FROM p),'actualizacion_fuente',indicadores.corte_publicado()),
 'monthly',(SELECT coalesce(jsonb_agg(jsonb_build_object('mes',m::date,'llamados',coalesce(lm.n,0),'adjudicaciones',coalesce(am.n,0)) ORDER BY m),'[]') FROM limites d CROSS JOIN LATERAL generate_series(d.inicio::timestamp,(d.fin-interval '1 month')::timestamp,interval '1 month') m LEFT JOIN (SELECT date_trunc('month',fecha)::date mes,count(*) n FROM l GROUP BY 1) lm ON lm.mes=m::date LEFT JOIN (SELECT date_trunc('month',fecha)::date mes,count(*) n FROM a GROUP BY 1) am ON am.mes=m::date),
 'categories',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC),'[]') FROM (SELECT familia_codigo,familia,count(DISTINCT ocid) llamados FROM cats GROUP BY 1,2)t),
 'modalities',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC),'[]') FROM (SELECT modalidad_detalle,count(*) llamados FROM l GROUP BY 1)t),
 'buyers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY llamados DESC,organismo_id COLLATE "C",organismo COLLATE "C"),'[]') FROM (SELECT organismo_id,organismo,count(*) llamados FROM l GROUP BY 1,2 ORDER BY count(*) DESC,organismo_id COLLATE "C",organismo COLLATE "C" LIMIT 10)t),
 'suppliers',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]') FROM (SELECT proveedor_id,proveedor,adjudicaciones FROM p ORDER BY 3 DESC,1 LIMIT 10)t),
 'categoryModalities',(SELECT coalesce(jsonb_agg(to_jsonb(cm) ORDER BY familia_codigo,modalidad),'[]') FROM cm)
)
$function$;

CREATE OR REPLACE FUNCTION public.buscar_llamados_explorador(p_anio integer, p_texto text DEFAULT NULL::text, p_organismo text DEFAULT NULL::text, p_familia integer DEFAULT NULL::integer, p_modalidad text DEFAULT NULL::text, p_plazo boolean DEFAULT false, p_limite integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 WITH page AS MATERIALIZED (
 SELECT c.ocid,c.titulo,c.estado,c.modalidad_detalle,c.organismo_id,c.organismo,c.fecha,
 (c.fecha_fin AT TIME ZONE 'UTC')::date fecha_cierre
 FROM indicadores.cache_busqueda_llamados c
 WHERE c.fecha>=make_date(p_anio,1,1) AND c.fecha<make_date(p_anio+1,1,1)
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
$function$;

CREATE OR REPLACE FUNCTION public.buscar_proveedores_filtrados(p_anio integer, p_texto text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY adjudicaciones DESC,proveedor_id),'[]'::jsonb)
 FROM (SELECT proveedor_id,proveedor,count(*) adjudicaciones
 FROM indicadores.cache_filtro_proveedores_dim
 WHERE fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND length(trim(p_texto))>=2 AND (strpos(lower(proveedor),lower(left(trim(p_texto),120)))>0 OR strpos(lower(proveedor_id),lower(left(trim(p_texto),120)))>0)
 AND (p_familia IS NULL OR p_familia=ANY(familias))
 AND (p_organismo IS NULL OR organismo_id=p_organismo)
 AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 GROUP BY 1,2 ORDER BY 3 DESC,1 LIMIT 25)t
$function$;

CREATE OR REPLACE FUNCTION public.obtener_detalle_llamado(p_anio integer, p_ocid text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 WITH l AS MATERIALIZED (
 SELECT c.ocid,c.titulo,c.estado,c.modalidad_detalle,c.organismo_id,c.organismo,c.fecha,
 (c.fecha_fin AT TIME ZONE 'UTC')::date fecha_cierre,s.id_fuente,left(s.descripcion,10000) descripcion
 FROM indicadores.cache_busqueda_llamados c JOIN public.llamados s USING(ocid)
 WHERE c.ocid=p_ocid AND c.fecha>=make_date(p_anio,1,1) AND c.fecha<make_date(p_anio+1,1,1)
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
 'corte_fuente',indicadores.corte_publicado()
 ) FROM l
$function$;

CREATE OR REPLACE FUNCTION public.obtener_perfil_organismo(p_anio integer, p_perfil text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 WITH l AS MATERIALIZED (
 SELECT fecha,modalidad_detalle,familias FROM indicadores.cache_busqueda_llamados
 WHERE organismo_id=p_perfil AND (p_organismo IS NULL OR p_organismo=p_perfil)
 AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 ), a AS MATERIALIZED (
 SELECT fecha FROM indicadores.cache_filtro_adjudicaciones
 WHERE organismo_id=p_perfil AND (p_organismo IS NULL OR p_organismo=p_perfil)
 AND fecha>=make_date(p_anio,1,1) AND fecha<make_date(p_anio+1,1,1)
 AND (p_familia IS NULL OR p_familia=ANY(familias)) AND (p_modalidad IS NULL OR modalidad_detalle=p_modalidad)
 ), p AS MATERIALIZED (
 SELECT proveedor_id,proveedor,count(*) adjudicaciones
 FROM indicadores.cache_filtro_proveedores_dim
 WHERE organismo_id=p_perfil AND (p_organismo IS NULL OR p_organismo=p_perfil)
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
$function$;

CREATE OR REPLACE FUNCTION public.obtener_perfil_proveedor(p_anio integer, p_proveedor text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 WITH a AS MATERIALIZED (
 SELECT fecha,organismo_id,modalidad_detalle,familias
 FROM indicadores.cache_filtro_proveedores_dim
 WHERE proveedor_id=p_proveedor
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
$function$;

CREATE OR REPLACE FUNCTION public.obtener_resumen(p_anio integer DEFAULT 2026)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT to_jsonb(r) || indicadores.fechas_periodo(make_date(p_anio,1,1),make_date(p_anio+1,1,1))
   || jsonb_build_object('actualizacion_fuente',indicadores.corte_publicado())
 FROM indicadores.cache_resumen_anual r WHERE anio=p_anio
$function$;

CREATE OR REPLACE FUNCTION compradata_api.buscar_llamados_explorador(p_anio integer, p_texto text DEFAULT NULL::text, p_organismo text DEFAULT NULL::text, p_familia integer DEFAULT NULL::integer, p_modalidad text DEFAULT NULL::text, p_plazo boolean DEFAULT false, p_limite integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.buscar_llamados_explorador(p_anio, p_texto, p_organismo, p_familia, p_modalidad, p_plazo, p_limite, p_offset)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.buscar_organismos_filtrados(p_anio integer, p_texto text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.buscar_organismos_filtrados(p_anio, p_texto, p_familia, p_organismo, p_modalidad)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.buscar_proveedores_filtrados(p_anio integer, p_texto text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.buscar_proveedores_filtrados(p_anio, p_texto, p_familia, p_organismo, p_modalidad)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_articulos_adjudicados(p_anio integer DEFAULT 2026, p_modalidad text DEFAULT NULL::text, p_texto text DEFAULT NULL::text, p_limite integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_articulos_adjudicados(p_anio, p_modalidad, p_texto, p_limite, p_offset)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_articulos_filtrados(p_anio integer, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text, p_texto text DEFAULT NULL::text, p_limite integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_articulos_filtrados(p_anio, p_familia, p_organismo, p_modalidad, p_texto, p_limite, p_offset)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_detalle_llamado(p_anio integer, p_ocid text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_detalle_llamado(p_anio, p_ocid)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_evolucion_mensual(p_anio integer DEFAULT 2026)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_evolucion_mensual(p_anio)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_indicadores_filtrados(p_anio integer, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text, p_mes_desde integer DEFAULT 1, p_mes_hasta integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_indicadores_filtrados(p_anio, p_familia, p_organismo, p_modalidad, p_mes_desde, p_mes_hasta)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_modalidades(p_anio integer DEFAULT 2026)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_modalidades(p_anio)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_modalidades_por_rubro(p_anio integer DEFAULT 2026)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_modalidades_por_rubro(p_anio)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_perfil_organismo(p_anio integer, p_perfil text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_perfil_organismo(p_anio, p_perfil, p_familia, p_organismo, p_modalidad)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_perfil_proveedor(p_anio integer, p_proveedor text, p_familia integer DEFAULT NULL::integer, p_organismo text DEFAULT NULL::text, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_perfil_proveedor(p_anio, p_proveedor, p_familia, p_organismo, p_modalidad)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_ranking_organismos(p_anio integer DEFAULT 2026, p_limite integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_ranking_organismos(p_anio, p_limite)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_ranking_proveedores(p_anio integer DEFAULT 2026, p_limite integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_ranking_proveedores(p_anio, p_limite)
            ELSE indicadores.rechazar_periodo() END;

CREATE OR REPLACE FUNCTION compradata_api.obtener_resumen(p_anio integer DEFAULT 2026)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
RETURN CASE WHEN indicadores.periodo_publicado(p_anio)
            THEN public.obtener_resumen(p_anio)
            ELSE indicadores.rechazar_periodo() END;

\if :apply
    COMMIT;
\else
    ROLLBACK;
\endif
