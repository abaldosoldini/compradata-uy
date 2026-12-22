# Actualización manual con snapshots OCDS

El observatorio importa un compilado anual OCDS que el operador descarga y coloca en `data/incoming/`. El importador usa Python estándar, `psql` y PostgreSQL. Puede ejecutarse desde Windows PowerShell o Linux. El piloto RSS/REST sigue disponible por separado.

## Fuente y cobertura

Descargá el **JSON compilado por año** del [Registro de Datos de Open Contracting Partnership](https://data.open-contracting.org/es/publication/43). El 21/12/2026, el registro ofrecía los archivos 2025 y 2026 e informaba una última obtención el 17/12 mediante descarga mensual. La indicación de tiempo real en la ficha corresponde al origen. Revisá la fecha de obtención y la huella del archivo al buscar novedades. La fecha de un release no determina el año de sus llamados o adjudicaciones.

El [Catálogo Nacional de Datos Abiertos](https://catalogodatos.gub.uy/es/dataset/arce-datos-historicos-de-compras) ofrece ZIP oficiales de ARCE por año con paquetes mensuales de releases. Al revisar el catálogo, el último archivo anual era el de 2025, publicado el 19/01/2026. Ese ZIP tiene una estructura distinta del compilado JSONL que necesita `update.py`. Puede utilizarse con el conciliador del piloto. [Política de publicación de ARCE](https://www.gub.uy/agencia-reguladora-compras-estatales/sites/agencia-reguladora-compras-estatales/files/2025-03/politica-de-publicacion-ocds.pdf)

## Operación

1. Usá Python 3.11 o posterior y un `psql` compatible con la base. Configurá `PGSERVICE` o `PGHOST` y `PGDATABASE`. Usá `PGUSER`, un archivo de contraseñas libpq fuera de Git y la configuración TLS correspondiente. Para Windows, guardá esa configuración siguiendo las rutas de libpq o mediante `PGPASSFILE` y `PGSERVICEFILE`. `COMPRADATA_PSQL` permite indicar la ruta del ejecutable. Los comandos e informes no incluyen contraseñas.
2. Colocá un `.jsonl.gz` o `.jsonl` de un único año en `data/incoming/`. El original se valida por contenido. Si el nombre tiene un único año reconocible, también debe coincidir. `data/archive/` y `data/reports/` se crean si faltan, y Git ignora su contenido.
3. Ejecutá `--dry-run` y revisá `data/reports/plan-<sha256>.json`, en especial los rechazos, modificaciones y ausencias. La simulación toma una lectura coherente de las tablas y solo escribe en tablas temporales de sesión que se descartan al hacer `ROLLBACK`. `--apply` aprueba explícitamente el informe generado para esa huella y vuelve a calcularlo antes de cualquier escritura duradera. Para varios archivos, procesá uno por vez con `--file` y repetí la simulación después de cada carga.
4. Confirmá el resultado con `--status`. La salida de los tres comandos es JSON por línea, apta para llamar desde n8n en el futuro. El código devuelve un estado distinto de cero ante errores de validación, conexión o transacción.

```text
python scripts/update.py --status
python scripts/update.py --dry-run
python scripts/update.py --apply
```

`--file uruguay-2026.jsonl.gz` selecciona una entrada concreta. `--data-dir RUTA` permite ensayar con otro directorio. Los comandos requieren una conexión explícita, y la ejecución de `--apply` en producción requiere autorización operativa. El rol debe poder leer las tablas base, usar tablas temporales y, para aplicar, escribir en las tablas, registrar la auditoría y refrescar las 21 vistas. Conviene aprovisionar el esquema `etl` por separado para limitar los permisos de DDL si se va a delegar la operación.

## Criterio de actualización

- La huella SHA-256 identifica los bytes originales. Un archivo ya registrado en `etl.etl_runs` se salta aunque tenga otro nombre. Otra compresión de idéntico contenido se compara por OCID y estado normalizado.
- La huella por OCID se calcula sobre las filas tipadas en PostgreSQL, con orden estable de claves y de entidades. El orden de archivo, de adjudicaciones y de ítems queda fuera de la comparación. La comparación usa las filas actuales, incluidas sus relaciones. La huella del plan también cubre el archivo, el destino, los OCID del año u OCID solapados y el catálogo vigente.
- Un OCID nuevo pasa a carga si su estructura es válida. Un OCID existente cambia cuando trae una fecha de release **estrictamente posterior**, conserva las claves ya conocidas y aporta un contenido normalizado distinto. Si falta una relación, un ítem identificable o un valor anterior se vuelve nulo o vacío, el OCID queda rechazado para revisión. Un cambio de nombre de proveedor u organismo requiere tratar por separado esa dimensión compartida. Los vínculos sí se concilian. Un estado de cancelación explícito puede actualizarse cuando satisface las mismas comprobaciones.
- Un OCID ausente queda registrado por el año UTC de la última actualización almacenada. Las ausencias se conservan en la base. Un archivo que contiene algunos rechazos puede importarse después de revisar el informe, para aplicar sus OCID válidos. Si ninguno supera la validación, la aplicación falla. Los registros históricos, duplicados y valores ambiguos se pueden investigar a partir del original y las huellas por OCID de `etl.etl_changes`.
- La aplicación toma bloqueos de escritura sobre las tablas base y verifica el mismo plan desde PostgreSQL. Las escrituras de entidades y vínculos, sus restricciones referenciales, la comparación exacta del resultado para todos los OCID cambiados, el refresco de cachés y la auditoría se confirman en una sola transacción. Los indicadores se refrescan si cambió alguna proyección. La importación admite 2027 y años posteriores mediante el año del contenido. La interfaz y algunas vistas históricas aún tienen años fijos y requieren una adaptación aparte para exponer nuevos períodos.

## Respaldo y recuperación

Antes de la primera carga real, verificá un dump lógico completo en una base aislada. Usá `pg_dump --format=custom --file=RUTA_DUMP` con la conexión correcta, `pg_restore --list RUTA_DUMP` para inventariarlo y `pg_restore --exit-on-error --single-transaction --dbname=BASE_AISLADA RUTA_DUMP` para ensayar la recuperación. Revisá también roles, permisos, RLS, extensiones y los datos originales retenidos. Confirmá las vistas base `indicadores.*`, las cachés, las funciones RPC y el resultado de un refresco en la copia. El DDL de varias vistas base de producción no está versionado en el repositorio.

Si la carga falla antes de confirmar, conservá el archivo en `incoming`, revisá el informe de error, corregí la causa y repetí `--dry-run`. Si la base confirma y el archivo sigue en `incoming` por un fallo de disco, permisos o interrupción, `--apply` consulta la auditoría y reintenta únicamente el archivado. El destino conserva la fecha UTC de confirmación y la huella. Mantené `incoming` y `archive` en el mismo volumen para permitir el movimiento atómico del original.

Si una carga confirmada requiere reversión, detené nuevas cargas y ensayá en una base separada la restauración del respaldo previo y la repetición de los snapshots aceptados. `etl.etl_changes` permite identificar los OCID y comparar sus huellas. La bitácora guarda huellas, por lo que la recuperación de atributos anteriores requiere el respaldo o la reproducción desde los originales. Una intervención en producción requiere autorización.

## Alcance de la validación local

Los archivos públicos de 2025 y 2026 descargados para la prueba coincidieron con las huellas de la [reconciliación histórica](completitud_archivos.md). Se probaron primero 60 OCID del histórico 2025. La prueba PostgreSQL adicional usó datos controlados de 2027 para verificar cambios en relaciones, preservación de ausencias, rechazo de relaciones omitidas, invalidación de una simulación tras un cambio externo y reversión completa ante un fallo deliberado de refresco. El clúster aislado ejecuta el esquema base del repositorio y 21 vistas de prueba. La validación de las definiciones reales de las vistas sigue pendiente del respaldo existente.

| Snapshot | Resultado de la aplicación | Simulación | Aplicación |
|---|---|---:|---:|
| 2025, 82.875 OCID | 82.815 nuevos y 60 sin cambios, cargados en la prueba inicial | 78,7 s | 134,4 s |
| 2026, 78.179 OCID | 78.179 nuevos y cero rechazos | 74,9 s | 117,8 s |
| Copia idéntica del archivo 2026, con otro nombre | `ya_procesado`, cero modificaciones y sin otra ejecución persistida | — | — |

El resultado acumulado fue de **161.054 procedimientos, 55.030 llamados, 203.310 adjudicaciones, 203.310 vínculos con proveedores, 298.551 ítems de llamado y 507.431 de adjudicación**. Las seis huellas de claves coincidieron con la reconciliación documentada. También coincidieron los llamados y las adjudicaciones activas de 2025 (28.738 y 105.810) y 2026 (23.195 y 91.578). La base aislada ocupó 379.369.151 B, con las tablas y la bitácora local. Los informes y originales de prueba están en `data/processed/manual-full/`, fuera de Git.
