-- Ejecutar como administrador de la base después de una importación exitosa.
-- Las vistas originales se recalculan a una fecha coherente dentro de la transacción.
-- Ejemplo: PGSSLMODE=require psql -X --set ON_ERROR_STOP=1 --file sql/refresh_indicadores.sql
-- Configurar conexión de forma segura en la sesión (sin guardar credenciales en Git).
BEGIN ISOLATION LEVEL REPEATABLE READ;
REFRESH MATERIALIZED VIEW indicadores.cache_resumen_anual;
REFRESH MATERIALIZED VIEW indicadores.cache_evolucion_mensual;
REFRESH MATERIALIZED VIEW indicadores.cache_categorias;
REFRESH MATERIALIZED VIEW indicadores.cache_modalidades;
REFRESH MATERIALIZED VIEW indicadores.cache_organismos;
REFRESH MATERIALIZED VIEW indicadores.cache_proveedores;
REFRESH MATERIALIZED VIEW indicadores.cache_busqueda_llamados;
REFRESH MATERIALIZED VIEW indicadores.cache_comparacion_mensual;
REFRESH MATERIALIZED VIEW indicadores.cache_corte_comparacion;
REFRESH MATERIALIZED VIEW indicadores.cache_fechas_mensuales;
REFRESH MATERIALIZED VIEW indicadores.cache_articulos_adjudicados;
REFRESH MATERIALIZED VIEW indicadores.cache_modalidades_por_rubro;
REFRESH MATERIALIZED VIEW indicadores.cache_filtro_adjudicaciones;
REFRESH MATERIALIZED VIEW indicadores.cache_filtro_articulos;
REFRESH MATERIALIZED VIEW indicadores.cache_filtro_proveedores;
REFRESH MATERIALIZED VIEW indicadores.cache_filtro_categorias;
REFRESH MATERIALIZED VIEW indicadores.cache_opciones_globales;
REFRESH MATERIALIZED VIEW indicadores.cache_filtro_proveedores_dim;
REFRESH MATERIALIZED VIEW indicadores.cache_indicadores_amplios;
REFRESH MATERIALIZED VIEW indicadores.cache_catalogo_familias;
REFRESH MATERIALIZED VIEW indicadores.cache_busqueda_organismos;
COMMIT;

