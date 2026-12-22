\set ON_ERROR_STOP on
\if :{?test_year}
\else
    \set test_year 2024
\endif
\if :{?published}
\else
    \set published false
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '60s';
SELECT set_config('compradata.test_year', :'test_year', true),
       set_config('compradata.test_published', :'published', true);
SET LOCAL ROLE anon;

DO $$
DECLARE
    anio integer := current_setting('compradata.test_year')::integer;
    publicado boolean := current_setting('compradata.test_published')::boolean;
    llamada text;
    catalogo jsonb;
BEGIN
    catalogo := compradata_api.obtener_periodos_habilitados();
    IF EXISTS (SELECT FROM jsonb_array_elements(catalogo) p WHERE (p->>'anio')::integer = anio)
       IS DISTINCT FROM publicado THEN
        RAISE EXCEPTION 'El catálogo no refleja el estado esperado para %', anio;
    END IF;

    FOREACH llamada IN ARRAY ARRAY[
        'buscar_llamados_explorador($1, p_limite => 1)',
        'buscar_organismos_filtrados($1, ''__fixture_vacio__'')',
        'buscar_proveedores_filtrados($1, ''__fixture_vacio__'')',
        'obtener_articulos_adjudicados($1, p_limite => 1)',
        'obtener_articulos_filtrados($1, p_limite => 1)',
        'obtener_articulos_filtrados($1, p_organismo => ''__fixture_vacio__'')',
        'obtener_detalle_llamado($1, ''__fixture_vacio__'')',
        'obtener_evolucion_mensual($1)',
        'obtener_indicadores_filtrados($1)',
        'obtener_indicadores_filtrados($1, p_mes_hasta => 1)',
        'obtener_modalidades($1)', 'obtener_modalidades_por_rubro($1)',
        'obtener_perfil_organismo($1, ''__fixture_vacio__'')',
        'obtener_perfil_proveedor($1, ''__fixture_vacio__'')',
        'obtener_ranking_organismos($1, 1)', 'obtener_ranking_proveedores($1, 1)',
        'obtener_resumen($1)'
    ] LOOP
        BEGIN
            EXECUTE 'SELECT compradata_api.' || llamada USING anio;
            IF NOT publicado THEN
                RAISE EXCEPTION 'Se aceptó una consulta a un período sin publicar: %', llamada;
            END IF;
        EXCEPTION WHEN SQLSTATE 'PT403' THEN
            IF publicado THEN
                RAISE EXCEPTION 'Se rechazó una consulta a un período publicado: %', llamada;
            END IF;
        END;
    END LOOP;
END;
$$;

SELECT 'Autorización comprobada' AS resultado;
ROLLBACK;
