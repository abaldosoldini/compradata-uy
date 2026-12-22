# Piloto incremental OCDS · diciembre de 2026

El piloto usa Python estándar y PostgreSQL local. Conserva capturas ARCE comprimidas, versiones de releases y una proyección aislada por OCID. Reutiliza los campos y normalización de la reconciliación histórica. Las tablas públicas, las RPC y las vistas del observatorio quedan fuera de la prueba.

## Corrida de referencia

La captura `20261222T005425Z-84815a87` está en `data/processed/pilot-december/` en el equipo donde se ejecutó. Corresponde al 21/12/2026, hora de Montevideo. El feed contenía 9.397 entradas, con diciembre aún abierto. Se seleccionaron las primeras 12 compras del orden del RSS. La muestra no representa el universo mensual.

| Medición | Resultado |
|---|---:|
| Respuestas preservadas y verificadas por SHA-256 | 37 de 37, todas HTTP 200 |
| Contenido recibido y contenido gzip | 3.768.225 B y 202.200 B |
| Tiempo entre inicio y fin de captura | 4,65 s |
| Carga inicial solo con feed | 12 releases, 12 proyecciones, 0,828 s |
| Ampliación con historial | 12 releases nuevos, 12 repetidos, 2 proyecciones actualizadas, 0,691 s |
| Diferencias de la ampliación | 52 altas de elementos y 35 cambios de campo asociados a tags de ajuste |
| Repetición del lote completo | 24 releases reconocidos, cero escrituras de proyección y cero diferencias nuevas |
| Repetición tras acotar lectura gzip al tamaño declarado | 0,675 s, 0,344 s de CPU de Python y 931.360 B de pico trazado por `tracemalloc` |
| PostgreSQL tras tres aplicaciones | 24 releases, 12 proyecciones, 99 diferencias, 8.681.151 B del total de la base, incluidos sus catálogos |

El historial añadió cinco `tenderUpdate`, cinco `tenderAmendment` y dos `tender`. No se observó una anulación real en la muestra. El caso de cancelación se verificó con fixtures. Los 35 cambios se clasifican por evidencia del conjunto de releases nuevos de cada OCID. La clasificación por campo es orientativa cuando varios releases llegan en un mismo lote.

El dump local `data/processed/pilot-pg/pilot-schema-and-data.dump` pesa 28.965 B. Se restauró en una segunda base del mismo clúster. Ambas devolvieron 24 releases, 12 proyecciones, 99 diferencias, 4 ejecuciones, 25 restricciones catalogadas y cero permisos de tabla otorgados a `PUBLIC` en el esquema del piloto. Coincidió la huella de proyecciones normalizadas `ca489b4601a29ef92ecd24715d614aef`.

Una segunda descarga independiente (`20261222T010157Z-ef91087d`) volvió a reconocer los mismos 24 releases. La carga tardó 0,658 s y dejó en cero las escrituras de proyección y las diferencias nuevas.

## Reproducción

Mantener originales y manifiestos en `data/processed/`, excluido de Git. Los comandos requieren Python 3.11 o posterior y `psql` para aplicar. El período explícito permite repetir diciembre. Si se omiten año y mes juntos, la extracción usa el mes de Montevideo del sistema. En Windows, el comando explícito también funciona donde Python carece de la base de zonas IANA.

```powershell
python -B -m unittest discover -s scripts -p 'test_pilot_*.py' -v
python -B scripts/pilot_extract.py --year 2026 --month 12 --out data/processed/pilot-december --limit 12 --max-releases 100 --history
```

Crear un clúster PostgreSQL temporal, con escucha solo en `127.0.0.1`, y la base `compradata_pilot` con el rol local `pilot_owner`. Guardar su contraseña en un archivo local fuera de Git. `pilot_apply.py` verifica `data_directory` antes de ejecutar SQL y usa credenciales explícitas para el clúster aislado.

```powershell
python -B scripts/pilot_apply.py --cluster RUTA_CLUSTER --password-file ARCHIVO_LOCAL --manifest RUTA_MANIFIESTO --feed-only
python -B scripts/pilot_apply.py --cluster RUTA_CLUSTER --password-file ARCHIVO_LOCAL --manifest RUTA_MANIFIESTO
python -B scripts/pilot_apply.py --cluster RUTA_CLUSTER --password-file ARCHIVO_LOCAL --manifest RUTA_MANIFIESTO
python -B scripts/pilot_reconcile.py --manifest RUTA_MANIFIESTO --archive ZIP_ANUAL_ARCE
```

Se puede agregar `--baseline ARCHIVO.jsonl.gz` por cada compilado certificado. El piloto incorpora solamente el solapamiento de OCID con el lote y conserva el hash del archivo. Un release anterior a la fecha del compilado se archiva y se cuenta para conciliación sin sobrescribir el compilado. Los archivos certificados de 2025–2026 no estaban disponibles en la copia de trabajo, por lo que la protección de la línea base se probó con datos de prueba. El ZIP oficial 2026 se espera después de cierre. El comparador se probó con un ZIP de prueba y genera un informe sin escrituras. `archive_only` puede reflejar el muestreo o la distinta cobertura de los canales.

Los casos OCDS ensayados cubren orden temporal con offsets, campos ausentes, nulos, arrays identificados por ID, cambios de estado y republicaciones conflictivas. La proyección conservadora retiene un valor histórico ante un nulo o lista vacía ambiguos. El modo estricto compara los casos de borrado explícito por `null`. El piloto conserva el release original y cuenta las divergencias entre ambas políticas. Una lista `awards` vacía se conserva como evidencia y no se traduce en una anulación. La muestra no aporta compilados del endpoint `record` para verificar equivalencia independiente. Quedan por validar las reglas especiales del esquema OCDS, incluyendo `wholeListMerge` y `omitWhenMerged`, antes de generalizar la implementación. [Reglas de compilación OCDS](https://standard.open-contracting.org/latest/en/schema/merging/)

## Verificación pendiente del respaldo del observatorio

La copia probada corresponde al esquema `pilot_ocds`. Para calificar el respaldo existente del observatorio, se precisa su ruta y formato. Restaurarlo en una base aislada designada para esa prueba, con los roles y extensiones requeridos. Para formato custom, inventariar primero con `pg_restore --list` y restaurar con `--exit-on-error --single-transaction`. Para SQL plano, inspeccionar conexiones, roles y extensiones antes de usar `psql -X -v ON_ERROR_STOP=1`. Verificar luego:

- Las nueve tablas base, sus PK y FK, índices, RLS y permisos de `anon` y `authenticated`.
- El esquema `indicadores`, sus vistas base, las 21 vistas materializadas enumeradas en `sql/refresh_indicadores.sql` y las RPC. El DDL de varias vistas base falta en el repositorio.
- Conteos y huellas de claves contra la línea base, atributos críticos y un refresco completo de cachés en la copia. Probar las RPC con su rol de consumo y verificar que el público no tenga acceso directo a las tablas base.

Antes de producción quedan la restauración del respaldo existente, la paridad de atributos con el compilado histórico, la conciliación real del cierre de 2026, los ejemplos reales de anulación, el procesamiento recuperable de ventanas mensuales completas y la medición de capacidad con ese volumen. El piloto no activa `systemd` ni despliega servicios.
