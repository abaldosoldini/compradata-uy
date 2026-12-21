# Productos y servicios / Modalidades

Las rutas anteriores #mercado y #articulos se mantienen como alias de #productos-servicios. Modalidades tiene una ruta independiente (#modalidades). Ambas secciones usan el período y los filtros globales.

- Productos y servicios: ranking por número de decisiones activas con cada producto o servicio del catálogo; no representa unidades, montos ni entregas. El total de resultados respeta la búsqueda. Las adjudicaciones con catálogo y su cobertura corresponden a toda la selección global, no solo al texto buscado. Las barras se normalizan al máximo de la página visible.
- Modalidades: distribución general por cantidad de llamados (RPC existente obtener_modalidades o modalidades de obtener_indicadores_filtrados). Participación respecto de todos los llamados de la distribución. Desglose por rubro usando la consulta existente; los llamados pueden pertenecer a varios rubros, por lo que no se suman para estimar totales nacionales.

Validación sobre datos existentes: la suma de llamados por modalidad coincide con el resumen de 2025 (28.738) y 2026 (23.195). En 2026 hay 20.453 productos/servicios distintos y 91.573 de 91.578 adjudicaciones con catálogo. No se alteraron las tablas ni las funciones SQL.
