# Carga inicial de datos 2026

> **Actualización:** esta documentación describe la validación inicial, previa a la reconciliación integral. Consultá la [auditoría de completitud](completitud_archivos.md) para los totales posteriores.

Fuentes: `2026.jsonl` (OCDS compilado, procedimientos publicados/actualizados en 2026) y `imp_catalogo.tgz` (catálogo ARCE). No subir archivos originales ni lotes generados al repositorio.

## Estado comprobado (20/12/2026)

- 9 tablas creadas en el proyecto Supabase CompraData UY y protegidas con RLS y revocación de acceso de anon/authenticated.
- Catálogo completo: 91.931 artículos, 9 familias.
- Piloto no aleatorio: 599 procedimientos, 581 llamados (100 con inicio en 2026), 1.303 adjudicaciones (1.297 fechadas en 2026), 5.703 ítems de llamado y 5.431 de adjudicación. Ningún ítem piloto sin categoría.
- Tamaño PostgreSQL de la base tras la prueba: 39 MB.
- Carga completa pendiente; el piloto no es representativo ni debe publicarse como indicador anual.

## Ejecutar el resto

Requisitos: Python 3 y cliente PostgreSQL psql. Guardar archivos originales en data/raw (fuera del control de versiones). La estructura ya está aplicada en el proyecto de producción; no ejecutar nuevamente el esquema.

```bash
python scripts/prepare_2026.py --source data/raw/2026.jsonl --catalog data/raw/imp_catalogo.tgz --out data/processed/sql_batches
# Configurar DATABASE_URL con el connection string de Supabase de CompraData UY
# desde Connect > Session pooler o conexión directa; no pegar credenciales en chat ni Git.
bash scripts/load_initial.sh data/processed/sql_batches
```

El generador comprobó 78.179 procedimientos, 26.241 llamados, 96.659 adjudicaciones, 147.517 ítems de llamado y 244.892 ítems de adjudicación. Los lotes se escriben en orden de dependencias y la carga inicial es reanudable (ON CONFLICT DO NOTHING); no reemplaza registros ya existentes y no constituye aún una ETL incremental de actualizaciones.

La fecha de release no equivale a la de llamado o adjudicación. Filtrar por fecha del evento, conservar el texto original de fechas y no agregar importes de monedas diferentes. El importe de ítem corresponde al precio unitario declarado; no es gasto ejecutado. Los resultados de 2026 son provisionales hasta validar cobertura y fechas del archivo. El histórico y la conversión BCU quedan fuera de esta fase.

