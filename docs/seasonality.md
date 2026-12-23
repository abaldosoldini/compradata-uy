# Estacionalidad de los eventos publicados

La herramienta presenta llamados por fecha de inicio y adjudicaciones activas en la fuente por fecha de decisión. No cuenta contratos ni procedimientos como sustitutos de los eventos.

## Consultas y denominadores

- Los años se seleccionan del catálogo `obtener_periodos_habilitados`; inicialmente se muestran los tres más recientes disponibles.
- Sin filtros se consultan `obtener_resumen` y `obtener_evolucion_mensual`. Con filtros se utiliza `obtener_indicadores_filtrados` con el mismo año, rubro, organismo y modalidad. Los filtros de la herramienta son independientes de Consultas.
- Para el indicador elegido, participación mensual = 100 × cantidad del mes / cantidad anual observada. Se exige que los doce conteos sean válidos, que su suma coincida con el resumen anual y que el denominador sea positivo. En otro caso se muestra un valor no disponible.
- El denominador pertenece a los registros publicados del año, no a una proyección del total del año completo. Un año parcial no es comparable directamente con un año completo.
- Las fuentes no certifican cobertura mensual exhaustiva. La fecha de actualización del catálogo solo permite marcar meses posteriores sin registros como no disponibles y advertir sobre el mes de actualización potencialmente parcial. Un registro positivo posterior a esa fecha no se descarta: se advierte cobertura incierta. Si no hay fecha se marca cobertura no acreditada; si falta el conteo, no se imputa cero.
- Un cero devuelto por la consulta indica ausencia de registros coincidentes, no que la actividad no haya existido.

Se cachean resultados por año y combinación de filtros durante la visita; se realizan solicitudes secuenciales por año y se cancelan al cambiar la selección. El selector de indicador o visualización no repite consultas. No hay RPC nuevas ni migraciones.
