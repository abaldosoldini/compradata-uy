# Datos de origen

Este directorio documenta las entradas; no almacena archivos oficiales de gran tamaño en Git.

El flujo manual recibe compilados OCDS en `incoming/`, conserva los originales aceptados en `archive/` y registra informes en `reports/`. Consultá el [procedimiento de actualización manual](../docs/actualizacion_manual_ocds.md).

## Archivos de trabajo

- `raw/2026.jsonl` — exportación OCDS de contrataciones de 2026. Confirmar fuente, fecha y cobertura exactas de cada descarga.
- `raw/imp_catalogo.tgz` — exportación SQL del catálogo ARCE. Registrar fecha de generación y validar esquema.

## Flujo previsto

1. Descargar desde la fuente oficial y conservar el original inalterado.
2. Registrar URL, fecha de descarga, tamaño y SHA-256.
3. Ejecutar validaciones de estructura y cobertura.
4. Generar tablas derivadas en `processed/` con scripts versionados.
5. Documentar criterios de exclusión y validación antes de publicar indicadores.

Las rutas `raw/` y `processed/` están excluidas en `.gitignore`. Los datos fuente tienen condiciones de reutilización independientes de la licencia del código.
