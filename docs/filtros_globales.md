# Filtros globales

Período, rubro (familia ARCE), organismo y modalidad de contratación. Las selecciones se conservan localmente, sin cuenta. Las opciones se basan en datos de 2025 y 2026; combinaciones sin coincidencias muestran cero o listas vacías.

Los llamados se filtran por artículos solicitados y fecha de inicio; adjudicaciones por artículos adjudicados de cada decisión activa y fecha de adjudicación. Una decisión con varios artículos de la misma familia se cuenta una sola vez. El proveedor se cuenta por decisión y proveedor; los organismos y proveedores distintos se deduplican en el período completo. Las modalidades se vinculan al llamado, sin imputar faltantes. En el ranking de artículos se muestran únicamente artículos de la familia seleccionada. El comparador aplica los filtros a ambos años y conserva el criterio de meses equivalentes. Sin filtros se mantienen los RPC originales.

Aplicar sql/filter_global.sql antes de desplegar el frontend. Refrescar los cuatro caches nuevos después de cada importación (sql/refresh_indicadores.sql). No se modifica la información de origen ni se otorgan permisos sobre tablas fuente.
