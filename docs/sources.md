# Fuentes de información

| Fuente | Uso previsto | Material de referencia | Verificaciones pendientes |
|---|---|---|---|
| ARCE / OCDS | Procedimientos, llamados y adjudicaciones | Archivo de trabajo `2026.jsonl` provisto para auditoría | Cobertura temporal, actualización, licencia y campos disponibles |
| Catálogo ARCE | Jerarquía de productos, servicios y obras | Archivo `imp_catalogo.tgz` y manual de WS | Versionado, integridad y correspondencia con OCDS |
| RSS Compras Estatales | Publicaciones y oportunidades | `https://www.comprasestatales.gub.uy/consultas/rss` | Frecuencia, cambios, bajas y correspondencia de IDs |
| Observatorio ARCE | Referencia de nomenclatura y validación | Manual de uso del Observatorio, actualización indicada 28/06/2024 | Comparabilidad de universos y estado actual del portal |

## Documentación oficial local

El manual del catálogo describe una **carga inicial masiva** mediante scripts SQL y un servicio SOAP para actualizaciones posteriores. La operación documentada es `findActualizacionesCatalogo`; su parámetro de fecha tiene una ventana máxima de 30 días hacia atrás. El manual presenta una revisión de mayo de 2021: es indispensable comprobar vigencia y funcionamiento real antes de automatizar.

Las fuentes originales no se almacenarán en el repositorio. Se deben documentar fecha de descarga, procedencia, hash SHA-256 y esquema/versiones en los futuros registros de ingesta.
