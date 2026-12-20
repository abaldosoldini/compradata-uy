# Productos y servicios adjudicados

> **Actualización:** esta documentación describe la validación inicial, previa a la reconciliación integral. Consultá la [auditoría de completitud](completitud_archivos.md) para los totales posteriores.

La sección Mercado distingue las decisiones de adjudicación activas de los llamados publicados. Los productos y servicios se identifican mediante el código del catálogo ARCE registrado en cada artículo de una adjudicación.

- Unidad de conteo: una decisión de adjudicación distinta (OCID e identificador de adjudicación) por código de artículo.
- Período: año de la fecha de adjudicación, no de publicación del llamado.
- Modalidad: modalidad registrada en el llamado del mismo OCID. Las decisiones sin correspondencia o modalidad se conservan como «Sin modalidad registrada».
- Los artículos no identificados mediante código de catálogo no integran el ranking. Su exclusión se informa mediante el recuento de decisiones con código.
- Un procedimiento puede tener varias adjudicaciones; una adjudicación puede tener varios artículos. Los conteos por artículo no son aditivos ni representan unidades físicas, contratos ejecutados, entregas o pagos.
- La última fecha en los resultados corresponde a la fecha máxima de adjudicación para los artículos que cumplen los filtros, no a la fecha de consulta.

La vista materializada privada y la función pública de lectura se definen en `sql/articulos_adjudicados.sql`. Aplicar la migración una única vez y refrescar el agregado tras nuevas importaciones con `sql/refresh_indicadores.sql`. La función devuelve páginas acotadas y no expone registros individuales.

## Validación inicial (20/12/2026)

| Año | Decisiones activas | Con código de catálogo | Códigos distintos | Sin modalidad registrada | Última fecha |
| --- | ---: | ---: | ---: | ---: | --- |
| 2025 | 101.613 | 101.613 | 21.242 | 59.955 | 31/12/2025 |
| 2026 | 91.578 | 91.573 | 20.453 | 55.636 | 15/12/2026 |

Los totales se refieren a los registros integrados, no al universo de contratación pública nacional. Las cifras de 2026 corresponden a un año todavía en curso. La elevada proporción de modalidades no vinculadas limita cualquier análisis por modalidad.
