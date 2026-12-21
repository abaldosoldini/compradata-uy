# Filtros globales

Período, rubro (familia ARCE), organismo y modalidad de contratación. Las selecciones se conservan localmente, sin cuenta. Las opciones se basan en datos de 2025 y 2026; combinaciones sin coincidencias muestran cero o listas vacías.

Los llamados se filtran por artículos solicitados y fecha de inicio; adjudicaciones por artículos adjudicados de cada decisión activa y fecha de adjudicación. Una decisión con varios artículos de la misma familia se cuenta una sola vez. El proveedor se cuenta por decisión y proveedor; los organismos y proveedores distintos se deduplican en el período completo. Las modalidades se vinculan al llamado, sin imputar faltantes. En el ranking de artículos se muestran únicamente artículos de la familia seleccionada. El comparador aplica los filtros a ambos años y conserva el criterio de meses equivalentes. Sin filtros se mantienen los RPC originales.

Aplicar sql/filter_global.sql antes de desplegar el frontend. Refrescar los cuatro caches nuevos después de cada importación (sql/refresh_indicadores.sql). No se modifica la información de origen ni se otorgan permisos sobre tablas fuente.

## Selecciones vacías y errores de consulta
Una combinación sin coincidencias devuelve recuentos cero y listas vacías (no constituye un error HTTP). La interfaz distingue el estado de carga, datos confirmados sin resultados y errores reales. Los criterios dependen de la sección: llamados para Modalidades/Explorador, adjudicaciones y catálogo para Productos y servicios, y entidad identificada para los rankings. Restablecer filtros conserva el año. Las búsquedas locales se pueden limpiar independientemente.
Las consultas de indicadores y productos esperan brevemente antes de salir y cancelan la solicitud anterior ante un cambio de selección. Se reintenta una sola vez ante tiempos de espera de PostgreSQL (57014) o fallos transitorios HTTP 502/503/504; nunca se transforman errores en ceros.
Caso de prueba (2026): familia 10, organismo 2-1, modalidad Arrendamiento de Obra. Como rol anon, indicadores = cero llamados, cero adjudicaciones, listas vacías; productos y explorador = listas vacías. Sin cambios a los datos ni a la base de datos.
