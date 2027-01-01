# Compras Públicas UY

**Observatorio informativo de las contrataciones públicas de Uruguay.**

Compras Públicas UY (antes CompraData UY) recopila, procesa, organiza y presenta los datos disponibles sobre las contrataciones públicas de Uruguay. Es un proyecto abierto, independiente y gratuito; no es un sitio oficial. Al 01/01/2027 publica los períodos **2015–2026**; la lista vigente es la que muestra la aplicación. Permite consultar llamados y adjudicaciones por organismo, modalidad, proveedor y categorías oficiales de productos, servicios y obras.

> **Estado:** observatorio público en versión piloto. La auditoría publicada de reconciliación de claves corresponde a los archivos oficiales 2025 y 2026. La cobertura histórica 2015–2024 está pendiente de validación y la cobertura nacional no está verificada. Publicar un período no acredita que esté completo ni que sea comparable con otros años. [Abrir aplicación](https://compras-publicas-uy.pages.dev/).

## Propósito

Facilitar el acceso a la información pública sobre contrataciones, con indicadores comprensibles y trazables para la ciudadanía y quienes analizan datos. Como objetivo secundario, ayuda a empresas y proveedores a conocer qué compra el Estado, qué organismos compran y con qué modalidades.

El observatorio presenta los registros disponibles en las fuentes, cuya cobertura puede variar entre años, meses y organismos. No estima el total de las compras del Estado ni publica montos.

El proyecto también documenta el proceso técnico de construcción de un sistema reproducible.

## Fuentes identificadas

- **ARCE / OCDS:** datos estructurados de procedimientos y adjudicaciones; base de análisis inicial.
- **Catálogo de artículos, servicios y obras de ARCE:** clasificación oficial por familia, subfamilia, clase, subclase y artículo.
- **RSS de Compras Estatales:** publicaciones de llamados y actualizaciones; fuente complementaria.
- **Observatorio de Compras Públicas de ARCE:** referencia metodológica para contrastar definiciones e indicadores.

La cobertura efectiva, la periodicidad y las condiciones de reutilización de cada descarga se documentan y siguen sujetas a verificación.

## Alcance inicial

Plan de partida del proyecto, definido el 20/12/2026. Se conserva como referencia histórica y no describe el alcance actual, resumido al comienzo de este documento.

1. Auditar la estructura y calidad de los datos de 2026.
2. Comprobar la correspondencia de identificadores OCDS ↔ catálogo ARCE.
3. Definir universos y fechas de referencia de cada indicador.
4. Calcular series temporales, distribución por modalidad, organismos y categorías.
5. Evaluar rankings de adjudicatarios y montos, evitando duplicaciones y sumas entre monedas incompatibles.
6. Publicar un explorador web gratuito, sin registro ni IA en producción, una vez validados los indicadores.

## Principios metodológicos

- Diferenciar **procedimiento**, **convocatoria**, **adjudicación**, **contrato** y **artículo**.
- No interpretar automáticamente todos los registros de un archivo denominado `2026` como procedimientos iniciados en ese año.
- Evitar sumas de importes en monedas distintas sin una conversión documentada.
- Conservar trazabilidad hasta los identificadores y documentos de origen.
- Hacer explícitas las limitaciones de cobertura y las fechas de actualización.
- Priorizar las clasificaciones oficiales de ARCE frente a categorías inferidas.

## Documentación

- [Fuentes de información](docs/sources.md)
- [Metodología](docs/methodology.md)
- [Auditoría de completitud y valores ausentes](docs/completitud_archivos.md)
- [Productos y servicios adjudicados](docs/articulos_adjudicados.md)
- [Modalidades por rubro solicitado](docs/modalidades_por_rubro.md)
- [Calidad de datos](docs/data_quality.md)
- [Carga histórica de 2025 y metodología de comparación](docs/initial_load_2025.md)
- [Actualización manual con snapshots OCDS](docs/actualizacion_manual_ocds.md)
- [Decisiones](docs/decisions.md)
- [Hoja de ruta](docs/roadmap.md)
- [Obtención de datos](data/README.md)

## Stack previsto

Python para leer y validar snapshots locales, PostgreSQL para almacenamiento y agregación, y React, TypeScript y Apache ECharts para la interfaz. La actualización se inicia manualmente y requiere revisar una simulación antes de aplicar cambios. La salida JSON permite integrar monitoreo en n8n más adelante.

## Datos y reproducibilidad

Los archivos masivos originales **no se versionan** en Git. Consultá [data/README.md](data/README.md) para las fuentes y convenciones. No se publican credenciales ni configuraciones secretas.

## Licencias y atribución

El código del repositorio se distribuye conforme a [LICENSE](LICENSE). **Las fuentes de datos tienen sus propias condiciones de uso**, que se deben verificar y respetar; la licencia de este repositorio no sustituye las de ARCE u otros publicadores.

