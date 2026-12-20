# Modalidades por rubro solicitado

> **Actualización:** esta documentación describe la validación inicial, previa a la reconciliación integral. Consultá la [auditoría de completitud](completitud_archivos.md) para los totales posteriores.

El gráfico de Mercado representa la participación de cada modalidad dentro de la familia oficial del catálogo de ARCE en los llamados publicados. El denominador es el número de OCID distintos con artículos asociados a la familia, según el año de inicio del llamado. Un llamado con varios artículos del mismo rubro cuenta una vez; si pertenece a varias familias, cuenta una vez en cada una.

Se mantienen cinco modalidades principales con colores constantes por año; las demás se agrupan visualmente en «Otras modalidades», con detalle completo al seleccionar un rubro. La ausencia de familia o modalidad se identifica explícitamente. La participación no mide gasto, cantidad física ni adjudicaciones. La suma de llamados entre rubros no constituye el total nacional.

La nueva vista y función de lectura se instalan con `sql/modalidades_por_rubro.sql` y se recalculan con `sql/refresh_indicadores.sql`. Verificación inicial: al 20/12/2026, todas las sumas por familia coinciden con los totales del agregado de categorías para 2025 y 2026; no se identificaron OCID con más de una modalidad dentro de una familia.

Ejemplo validado: Materiales y suministros, 2026: 9.737 llamados de Compra Directa entre 12.715 llamados con ese rubro (76,6 %). Último llamado con ese rubro: 15/12/2026. El año en curso conserva su cobertura parcial.
