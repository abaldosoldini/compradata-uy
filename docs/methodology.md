# Metodología — borrador

## Unidad de análisis

No confundir un procedimiento con sus llamados, adjudicaciones, contratos o líneas de artículos. Cada indicador debe especificar **qué entidad cuenta**, su identificador de deduplicación y su universo de referencia.

## Dimensión temporal

Distinguir fecha de publicación, comienzo de llamado, resolución/adjudicación y actualización del registro. La pertenencia al archivo de extracción 2026 no basta para definir un evento como ocurrido en 2026.

## Clasificación oficial

Usar, cuando el dato lo permita, la jerarquía ARCE: **familia → subfamilia → clase → subclase → artículo/servicio/obra**. En dimensión institucional, respetar grupo, inciso y unidad ejecutora. La tipología de procedimientos se vinculará a códigos oficiales vigentes.

## Importes

No sumar diferentes monedas directamente; documentar cotización, fecha de conversión, unidad, impuestos y eventuales ajustes. Distinguir importe a nivel de adjudicación de suma de líneas para evitar doble contabilización.

## Indicadores candidatos (aún no publicados)

Conteos de procedimientos/convocatorias/adjudicaciones, distribución por modalidad, actividad por organismo, demanda por categoría, montos por moneda y ranking de adjudicatarios. Mediana, cuartiles y concentración de mercado quedan sujetos a validación de completitud y comparabilidad.

## Validación

Contrastar totales, filtros y fechas de corte con fuentes oficiales cuando los universos sean comparables. Publicar definiciones y exclusiones junto a cada gráfico.

## General: lectura histórica de los indicadores publicados

Los cuatro indicadores se calculan para el año del evento y la selección de
filtros, no para el estado operativo de las oportunidades al momento de consultar.

| Indicador | Unidad y criterio |
| --- | --- |
| Llamados | Llamados registrados por fecha de inicio. |
| Adjudicaciones | Decisiones por fecha de adjudicación, limitadas a las de estado activo según la fuente normalizada. No equivale a contratos vigentes. |
| Organismos compradores | Identificadores distintos de organismos con llamados iniciados. No incluye automáticamente organismos que solo adjudicaron llamados de otros períodos. |
| Proveedores adjudicatarios | Identificadores distintos de proveedores vinculados a las adjudicaciones incluidas. |

Sin filtros, General consulta `obtener_resumen` y `obtener_evolucion_mensual`;
con filtros, `obtener_indicadores_filtrados` usa los agregados anuales o
`obtener_indicadores_directos` según el alcance. Las consultas filtradas
agrupan llamados y adjudicaciones por sus respectivas fechas y cuentan
organismos y proveedores distintos, sin sumar totales únicos mensuales.
Los rubros de llamados y adjudicaciones corresponden a sus propios ítems.

El cambio de presentación no modifica el universo de las consultas existentes.
Contar también decisiones canceladas, pendientes u otros estados requeriría
definir otro indicador, validar la cobertura de esos estados y revisar
coherentemente las vistas dependientes, las series temporales y los perfiles.
Las correcciones posteriores de la fuente pueden revisar los resultados
históricos. Un cero de una consulta válida representa ausencia de registros
que cumplen sus criterios, no prueba ausencia del fenómeno en todo el país.
