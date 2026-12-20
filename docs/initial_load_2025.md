# Histórico de 2025 y comparación anual

> **Actualización:** esta documentación describe la validación inicial, previa a la reconciliación integral. Consultá la [auditoría de completitud](completitud_archivos.md) para los totales posteriores.

Carga ejecutada el 20/12/2026. Fuente: Agencia Reguladora de Compras Estatales (ARCE), formato OCDS, archivo anual compilado distribuido por el [Registro de Datos de Open Contracting Partnership](https://data.open-contracting.org/es/publication/43). Licencia de Datos Abiertos – Uruguay versión 0.1. El observatorio transforma, normaliza y agrega los datos. La cobertura no incluye necesariamente todas las compras públicas (ver política de publicación de ARCE y notas del registro).

Archivo de entrada: `uruguay_releases_2025.jsonl(1).gz` (aportado por el responsable del proyecto). SHA-256: `e861c27472315a5758e99bbdca8b88c25f741bd66beec2b1aed1155f0e3174d1`.

## Criterio de inclusión y resultado de la carga

- 82.875 releases compilados, 82.875 OCID distintos; todos con actualización de 2025.
- Se incorporaron los procedimientos con al menos un llamado iniciado en 2025 (fecha local de Montevideo) o una adjudicación fechada en 2025; se conservaron únicamente las entidades de evento correspondientes a 2025.
- 79.595 procedimientos, 25.955 llamados, 101.723 adjudicaciones (101.613 activas), 101.723 relaciones adjudicación-proveedor, 130.182 ítems de llamado y 248.651 ítems de adjudicación. Los conteos de origen y PostgreSQL coincidieron.
- Los 130.182 ítems de llamado se vincularon al catálogo ARCE existente. No se modificaron registros anteriores: `ON CONFLICT DO NOTHING`, prioridad de los procedimientos de releases posteriores.
- El año de archivo no equivale al año del evento. La base ya contenía 1.293 llamados de 2025 en procedimientos actualizados en 2026. Se incluyen en el indicador de 2025, obteniendo 27.248 llamados, 101.613 adjudicaciones activas, 267 organismos compradores y 7.950 proveedores adjudicatarios únicos.
- Se conservaron los 74.470 procedimientos ya cargados de 2026 y todos sus indicadores: 23.195 llamados, 91.578 adjudicaciones activas, 274 organismos, 8.055 proveedores. Tamaño de base tras carga: 310 MB (antes 167 MB).

## Reproducibilidad

El archivo bruto no se versiona. Generar lotes SQL con el catálogo existente, conservar los identificadores originales, validar y cargar en orden:

```bash
python scripts/prepare_2025.py data/raw/uruguay_releases_2025.jsonl.gz --out data/processed/2025
# Conectar a la base correcta con DATABASE_URL de forma segura; no versionar claves.
# Cada lote tiene su propia transacción: ejecutar secuencialmente con psql -X -v ON_ERROR_STOP=1 -f ...
# Después de reconciliar el resultado:
psql -X -v ON_ERROR_STOP=1 -f sql/refresh_indicadores.sql
```

Esta importación es aditiva y reanudable para la misma fuente, no una sincronización de versiones. Las nuevas dimensiones conservan nombres existentes; las nuevas filas no actualizan snapshots anteriores. No se insertan eventos de años fuera de 2025.

## Interpretación en la interfaz

- El selector global cambia el universo de todas las secciones, incluido el explorador.
- La vista Comparar permite elegir un intervalo inclusivo de meses calendario idéntico para 2025 y 2026. El valor inicial comprende enero hasta el mes anterior a la última actualización de los registros (enero–noviembre con corte 15/12/2026). Los meses parciales se excluyen de ambos años. Conteos de organismos y proveedores distintos se calculan como unión de identificadores del rango, no como suma de únicos mensuales. Todos los gráficos y distribuciones se filtran por el mismo intervalo; la comparación de períodos equivalentes no elimina sesgos de cobertura.
- La cobertura de 2026 es parcial (74.470 procedimientos que se habían cargado de los 78.179 del archivo auditado originalmente; última actualización almacenada 15/12/2026). Diciembre de 2026 está incompleto. La cobertura 2025 también es limitada por el universo publicado y las fechas de actualización.
- No se publican porcentajes de variación interanual, estimaciones nacionales ni conclusiones de crecimiento. Un llamado puede pertenecer a varias familias; los conteos por categoría no son aditivos.
- Los conteos por proveedor representan adjudicaciones activas, no gasto o facturación.

## Comparación por período (20/12/2026)

La migración `sql/comparacion_periodo.sql` crea agregados mensuales privados por organismo, proveedor, rubro y modalidad, y un corte de actualización basado en `fecha_release`. La RPC de lectura `obtener_comparacion_periodo(p_mes_desde,p_mes_hasta)` usa esos agregados y la evolución mensual existente. Las fechas se agrupan conforme a los criterios originales. Los dos años se devuelven en una sola respuesta; parámetros fuera de los meses comparables no devuelven indicadores. Tras cada carga, ejecutar `sql/refresh_indicadores.sql` para actualizar todas las cachés.

Validación con el rol público: de enero a noviembre, 2025 registra 25.785 llamados, 93.679 adjudicaciones activas, 266 organismos y 7.595 proveedores; 2026 registra 22.325, 87.840, 272 y 7.893 respectivamente. Marzo–junio fue contrastado contra las vistas fuente y coincidió en los cuatro indicadores para ambos años. La suma por modalidad coincide con los llamados del rango.

El explorador utiliza una caché privada de llamados (sql/cache_busqueda.sql) con descripciones y familias de artículos preagrupadas. Conserva la firma y los filtros de búsqueda existentes. Las consultas públicas sin texto y con «papel» fueron validadas con 25 resultados dentro del límite de 3 segundos. La caché se refresca junto a los indicadores.
