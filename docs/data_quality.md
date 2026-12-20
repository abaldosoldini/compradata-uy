# Calidad de datos — auditoría en curso

## Archivos disponibles para trabajo local

- `2026.jsonl`: exportación OCDS recibida para análisis.
- `imp_catalogo.tgz`: paquete SQL del catálogo ARCE recibido para análisis.
- Manual del Observatorio y manual del web service del catálogo.

**No se publican aquí cifras definitivas.** Se deben reproducir los conteos y porcentajes mediante scripts versionados antes de incorporarlos al README o al portal.

## Pruebas pendientes

- Parseo completo JSONL, número de líneas y errores.
- Unicidad de identificadores de procedimientos y releases.
- Fechas de publicación, inicio, resolución y actualizaciones; fechas imposibles.
- Presencia y cardinalidad de compradores, proveedores, adjudicaciones e ítems.
- Importes, monedas, unidades y base impositiva.
- Integridad del SQL de catálogo y claves compuestas de la jerarquía.
- Unión OCDS–Catálogo por código de artículo; cobertura y códigos no emparejados.
- Comparación metodológica con el Observatorio ARCE.

Cada futura auditoría debe consignar archivo, hash, fecha de ejecución, script, criterios y resultado.
