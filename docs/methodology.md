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

Se distinguen tres conceptos:

- **Actualización informada de la fuente:** `actualizacion_fuente` de `obtener_periodos_habilitados`. Es un metadato registrado al publicar, que puede ser compartido entre períodos. Para 2025 y 2026 se inicializó con la fecha civil de Montevideo del release más reciente de toda la base; en las publicaciones posteriores la informa el operador, o es nula. Las cargas no la actualizan: requiere ejecutar `configurar_periodo`. El aviso indica si es posterior o no al 31 de diciembre del período, sin usar la fecha del sistema. Si falta o es inválida, se indica que no está informada.
- **Cobertura temporal observada:** se describe con las fechas de los eventos incluidos. `ultimo_llamado` y `ultima_adjudicacion` son las últimas fechas dentro del año y los filtros seleccionados. No prueban continuidad ni ausencia de eventos posteriores.
- **Completitud:** no la acredita ninguna de las fechas anteriores. Requiere contrastar los datos con una referencia oficial comparable.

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
