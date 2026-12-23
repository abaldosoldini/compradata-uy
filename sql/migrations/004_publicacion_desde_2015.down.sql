\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
SELECT pg_advisory_xact_lock(496843206);

-- La validación y la publicación siguen siendo operaciones privadas.
-- La reversión exige que no existan filas de autorización de 2015 o 2016.
ALTER TABLE publicacion.periodos
    DROP CONSTRAINT periodos_anio_check,
    ADD CONSTRAINT periodos_anio_check CHECK (anio BETWEEN 2017 AND 9998);

CREATE OR REPLACE PROCEDURE publicacion.configurar_periodo(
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
COMMIT;
