# Perfil de compras por organismo

El ranking continúa ordenado por llamados iniciados. El buscador, por nombre o identificador (2 caracteres como mínimo, hasta 25 resultados), también encuentra organismos con adjudicaciones activas aunque no tengan llamados nuevos en el período. Conserva los filtros globales.

El perfil usa `sql/perfil_comercial_organismos.sql` y dos RPC de solo lectura sobre los snapshots ya actualizados por el ETL. No incorpora fuentes ni datos privados. La migración de rendimiento `sql/cache_busqueda_organismos.sql` agrega una vista materializada compacta con recuentos exactos por año, organismo y combinación de filtros; se refresca después de los snapshots en `sql/refresh_indicadores.sql`.

- Llamados: procedimiento único por fecha de inicio.
- Adjudicaciones activas: por fecha de adjudicación; no necesariamente de un llamado iniciado en el mismo período.
- Proveedores: identificadores distintos vinculados a adjudicaciones activas; lista ordenada por cantidad de adjudicaciones, no montos.
- Rubros: familias de artículos solicitados en llamados. Una unidad puede incluir varias familias; «Sin rubro identificado» corresponde a llamados sin familias identificadas. Con filtro de rubro se muestra la familia seleccionada.
- Modalidades: recuento de llamados, incluyendo modalidad no registrada.
- Llamados y adjudicaciones por mes: ambas series separadas (no tasa de éxito).
- Un filtro global de organismo incompatible con el perfil se informa explícitamente.
