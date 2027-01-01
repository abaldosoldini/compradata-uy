# Reconciliación completa de las descargas 2025–2026

**20/12/2026**. Los archivos originales son los OCDS compilados proporcionados por el responsable del proyecto. Se preservan fuera de Git.

| Archivo | SHA-256 | OCID únicos |
|---|---|---:|
| uruguay_releases_2025.jsonl(2).gz | e861c27472315a5758e99bbdca8b88c25f741bd66beec2b1aed1155f0e3174d1 | 82.875 |
| uruguay_releases_2026.jsonl (1).gz | 7d290e6098a1f8140d1b1c4192a13377635092d7f7ba54732c7822e576785b43 | 78.179 |

No existen OCID duplicados dentro de los archivos ni entre ambos. El archivo 2025 es idéntico a la descarga cargada anteriormente (mismo SHA-256). La fecha máxima de release es 31/12/2025 para la descarga 2025 y 15/12/2026 para la de 2026. La fecha de actualización no es la fecha del evento.

## Verificación de integridad

Se añadieron 6.989 procedimientos que faltaban y se completaron eventos anteriores al año de actualización del archivo. No se eliminaron ni sobrescribieron registros. La comparación del número de claves únicas y de la huella MD5 de todas las claves ordenadas (separadas por coma, orden binario) de cada entidad en origen y PostgreSQL resultó idéntica:

| Entidad | Archivo normalizado | PostgreSQL | Huella de claves |
|---|---:|---:|---|
| Procedimientos | 161.054 | 161.054 | 041b5daa765c25eba30de4e10d25c67a |
| Llamados | 55.030 | 55.030 | 2ed78a487d3c901c0059af3aef46a3a3 |
| Adjudicaciones | 203.310 | 203.310 | e8af4f71c24d70c3061a17483da54409 |
| Relaciones adjudicación-proveedor | 203.310 | 203.310 | 2e384d023d0d9c599c7a2deb11c2e172 |
| Ítems de llamado | 298.551 | 298.551 | 40d549f15278a8c8c080b5aae435d636 |
| Ítems de adjudicación | 507.431 | 507.431 | f39de745e2eab4f49e88ee7d0f0c1738 |

Claves: OCID en procedimientos/llamados; OCID + ID de adjudicación en adjudicaciones; OCID + ID de adjudicación + ID de proveedor en relaciones; OCID y ordinal de ítem (más ID de adjudicación cuando corresponda) en artículos. El separador de componentes es `|`. Las huellas verifican identidad de claves, no equivalencia de todos los atributos.

## Nulos, valores inválidos y límites

- Se conservaron 1.262 adjudicaciones sin fecha ni estado informado y 46 adjudicaciones con fecha fuera del rango válido del procesamiento (2017–2027). La fecha fuente original se conserva; la fecha normalizada es NULL. Ninguna computa en indicadores anuales.
- Dos llamados tienen fecha y modalidad ausentes; se conservan, pero no se asignan a un año.
- 145 ítems de adjudicación tienen moneda vacía en origen, aunque presentan precio. Se conserva la cadena fuente; cualquier cálculo monetario futuro deberá tratar `NULLIF(TRIM(moneda), '')` como ausencia y excluirlos de agregados monetarios. No se asignan monedas ni se publican montos.
- 12 ítems de llamado y 10 de adjudicación no tienen código coincidente en el catálogo disponible. Se conservan los códigos fuente, con la referencia a catálogo en NULL; no se les inventa clasificación.
- Los procedimientos sin llamado en el release no tienen una modalidad inferible. Se conserva explícitamente la categoría «Sin modalidad registrada» en adjudicaciones.
- Se cubre el 100 % de las claves de las entidades normalizadas en estas dos descargas, no todos los posibles campos del estándar OCDS ni el 100 % de las compras públicas nacionales. Los registros históricos de años previos proceden únicamente de estos archivos y no constituyen una serie completa para esos años.

## Indicadores validados

| Año del evento | Llamados | Adjudicaciones totales fechadas | Adjudicaciones activas |
|---|---:|---:|---:|
| 2025 | 28.738 | 105.933 | 105.810 |
| 2026 | 23.195 | 91.671 | 91.578 |

Al 20/12/2026, el año 2026 no estaba cerrado. El comparador disponible entonces conservaba intervalos equivalentes y excluía el mes incompleto; después se retiró de la aplicación pública. Reconciliación aditiva: `scripts/complete_archives.py`, con opción `--skip-reconciled` específica de los cohortes certificados previamente; únicamente usarla con los archivos verificados y los grupos ya certificados. Recalcular las cachés usando `sql/refresh_indicadores.sql`.
