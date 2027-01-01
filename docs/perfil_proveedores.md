# Perfil de proveedores

El ranking y el buscador (mínimo dos caracteres, hasta 25 coincidencias por nombre o identificador) abren una ficha por identificador de proveedor. La ficha conserva el período y los filtros globales de rubro, organismo y modalidad, y se recalcula al modificarlos.

La migración `sql/perfil_comercial_proveedores.sql` añade dos RPC de solo lectura y un índice por proveedor y fecha sobre la vista materializada existente. No requiere una nueva fuente ni modificar el ETL; la actualización de `cache_filtro_proveedores_dim` alimenta las dos consultas.

- Unidad: adjudicación activa con proveedor informado. En los archivos analizados (2015 a 2026), cada una corresponde a un solo proveedor.
- Organismos: identificadores distintos no nulos; principales diez ordenados por recuento.
- Modalidades: una por adjudicación, incluyendo las no registradas.
- Rubros: familias identificadas en los artículos de la adjudicación; no se atribuyen artículos a proveedores particulares. Una adjudicación puede estar en varias familias. Con filtro de rubro, se muestra la familia seleccionada.
- Adjudicaciones activas por mes: recuento por fecha de adjudicación en el año seleccionado.
- No equivale a facturación, contratos en ejecución, ni participación monetaria de mercado.
