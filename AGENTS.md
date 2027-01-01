# Compras Públicas UY

Guía operativa común para los asistentes de desarrollo. Mantené las reglas compartidas en este archivo y los criterios técnicos y procedimientos en `docs/`. Reservá `CLAUDE.md` para la importación y las particularidades de Claude Code.

Observatorio público, gratuito e independiente de las contrataciones estatales de Uruguay, sin registro ni IA como dependencia del producto en producción. Priorizá datos oficiales verificables, accesibilidad, bajo costo y soluciones que una sola persona pueda mantener. Evitá dependencias, automatizaciones y abstracciones innecesarias.

## Alcance y preservación del trabajo

1. Respondé en español. Identificá objetivo, criterios de aceptación, restricciones y entorno. Una auditoría o consulta es de solo lectura salvo autorización expresa para editar. Una Issue, un plan o un procedimiento documentado por sí solos no autorizan implementar.
2. Antes de editar, revisá `git status --short --branch -uall`, `git branch -vv`, `git diff` y `git diff --cached` en las rutas pertinentes. Identificá cambios locales, archivos sin seguimiento y trabajo en otras ramas que afecte la tarea. Evitá exponer contenido sensible.
3. Trabajá sobre el estado encontrado. Preservá el índice, los archivos locales y las ramas pendientes. Si hay solapamiento, aislá tu cambio y consultá si existe riesgo de sobrescritura. No limpies, reformatees ni reviertas trabajo ajeno.
4. Implementá el cambio mínimo autorizado. Consultá solo los archivos pertinentes. Si una guía difiere del código o del entorno observado, indicá la discrepancia y su impacto antes de tomar una decisión que dependa de ella.

## Autorizaciones y seguridad

- Requerí autorización explícita para crear o cambiar de rama, usar stash, hacer commits, push, abrir o integrar PR, realizar operaciones destructivas, desplegar o modificar producción. Confirmá el destino y los efectos indirectos, incluidos despliegues automáticos por push. La aprobación de una operación cubre solo su alcance.
- Separá desarrollo, pruebas aisladas y producción. Verificá destino, base, rol, volúmenes y API antes de conectar o ejecutar scripts. Un nombre como `staging` puede identificar recursos activos. Ante un destino incierto, detené la operación. Usá datos de prueba o copias autorizadas y aisladas.
- Aplicá mínimo privilegio, validá entradas y archivos externos, respetá permisos y RLS donde corresponda. Mantené secretos, dumps, snapshots masivos, datos privados y detalles sensibles fuera de Git, prompts, registros compartidos, capturas, Issues y PR. Redactá las salidas antes de compartirlas.
- Para infraestructura, consultá `infra/vps/` y la guía de migración, endurecimiento o publicación correspondiente en `docs/`. Verificá qué servicios están activos en el destino autorizado. Los procedimientos de Supabase, VPS y Cloudflare Pages describen etapas distintas.

## Datos y responsabilidades por capa

Usá estas capas como límites de responsabilidad. Verificá los objetos reales en `scripts/`, `sql/` y `frontend/` antes de proponer cambios. Los nombres son conceptuales y pueden compartir infraestructura.

| Capa | Responsabilidad |
| --- | --- |
| Bronze | Conservar el original inmutable, su procedencia, fecha de obtención y SHA-256. |
| Silver | Normalizar entidades, claves y fechas. Preservar valores fuente y registrar anomalías y conflictos. |
| Gold | Calcular indicadores y agregados reproducibles con definiciones y exclusiones documentadas. |
| Auditoría | Conciliar capas, conservar evidencia por lote y explicar diferencias. Restringir el acceso a bitácoras privadas. |
| API | Exponer mediante RPC de PostgREST solo contratos, campos y períodos autorizados. Validar parámetros y permisos. |
| Presentación | Consumir la API, representar filtros, unidades y limitaciones. Mantener la lógica estadística en la capa de datos. |

- Para cargas, revisá [fuentes](docs/sources.md), [convenciones de datos](data/README.md) y [actualización manual](docs/actualizacion_manual_ocds.md). Simulá primero, revisá el plan y vinculá la aprobación al archivo, destino y catálogo concretos. Si cambian, repetí la simulación. Verificá conciliación y reintentos sin duplicación.
- Separá ingestión, validación y publicación. Comprobá los períodos habilitados en `publicacion.periodos` y el catálogo de la API del entorno correspondiente. Una carga exitosa no habilita publicar. No automatices actualizaciones sin autorización ni presentes oportunidades como vigentes sin comprobarlo.

## Indicadores y evidencia

Antes de modificar indicadores, consultá [metodología](docs/methodology.md), [calidad de datos](docs/data_quality.md) y la guía temática aplicable. Si el alcance permite documentar cambios, actualizá la definición en su lugar de origen.

- Definí universo, unidad, clave de deduplicación, numerador, denominador cuando corresponda, filtros y exclusiones. Distinguí procedimientos, llamados, adjudicaciones, contratos, proveedores e ítems. Revisá cardinalidades y multiplicación de filas en los cruces.
- Distinguí nulos, ceros y ausencia de registros. Priorizá clasificaciones oficiales de ARCE. Separá monedas salvo conversión documentada y evitá contar simultáneamente totales y líneas.
- Diferenciá año del archivo, fecha del evento, actualización de la fuente, procesamiento y publicación. Verificá calendario, zona horaria y corte por indicador. Compará intervalos equivalentes, advertí períodos parciales y explicitá lagunas de cobertura. No presupongas cobertura nacional ni tiempo real.
- Reproducí resultados con fuente, hash, versión del código, parámetros, consulta o script y fecha de ejecución. Contrastá totales y casos individuales con el origen y referencias oficiales comparables. Cuantificá diferencias frente a la línea base y explicá las pendientes antes de recomendar publicación.

## Migraciones

- Agregá cambios versionados en `sql/migrations/` con la siguiente numeración libre y pares `.up.sql` y `.down.sql`. Revisá colisiones entre ramas. Preservá las migraciones ya aplicadas y las comprobaciones de destino.
- Documentá precondiciones, impacto y reversión. Ensayá aplicación, reversión y reaplicación en una copia aislada. Verificá datos, permisos, contratos RPC e indicadores frente a la línea base. Cuando la reversión requiera recuperar datos, probá la restauración del respaldo antes de aplicar el cambio al destino.

## Organización y especialistas

**Alessandro** dirige el proyecto, define prioridades y alcance, autoriza las operaciones que lo requieren y conserva la aprobación final.

El **asistente principal** (Codex o Claude Code) coordina el trabajo técnico bajo su dirección. Planifica, delega, integra los aportes dentro del alcance autorizado y responde por la verificación final.

Los roles siguientes rigen para cualquier herramienta. Los identificadores de los encabezados corresponden a los perfiles de Codex en `.codex/agents/`. Comprobá su disponibilidad efectiva y respetá los límites de `.codex/config.toml` antes de delegar en Codex CLI.

### frontend

**Frontend** implementa la interfaz con React, TypeScript y ECharts. Se ocupa de UX, accesibilidad, diseño adaptable y presentación de datos. Verifica que filtros, gráficos, etiquetas y unidades reflejen la definición aprobada. Coordina con Backend los cambios de contrato y con Estadística los de interpretación.

### backend_data

**Backend** implementa PostgreSQL, SQL, Python, ETL, migraciones, PostgREST y RPC. Se ocupa del rendimiento, la seguridad y la infraestructura. Prueba el efecto de los cambios sobre datos, contratos, permisos y consumidores.

### statistics_audit

**Estadística** trabaja en **solo lectura**. Evalúa metodología, calidad e integridad de datos, relaciones, consultas SQL, indicadores, denominadores, cobertura temporal y reproducibilidad. Contrasta resultados con evidencia empírica y fuentes oficiales comparables. Documenta hallazgos, discrepancias y pruebas pendientes. Limita la revisión técnica a lo que afecte la integridad de datos o la validez estadística.

### Coordinación y validación independiente

1. Identificá las áreas afectadas y el riesgo al planificar. Resolvé directamente las tareas sencillas de bajo riesgo. Delegá en los especialistas correspondientes cuando la complejidad o el riesgo lo justifiquen. La validación independiente de indicadores es obligatoria incluso para cambios pequeños.
2. En tareas multidisciplinarias, acordá primero la definición del indicador y el contrato de datos cuando correspondan. Asigná a cada especialista objetivo, entradas, rutas, permisos, dependencias y evidencia esperada. Evitá escrituras simultáneas en las mismas rutas. Escaloná los encargos según la capacidad disponible.
3. Para cambios de datos, consultas, esquemas, metodología o indicadores, solicitá validación de Estadística proporcional al riesgo. Todo cambio que afecte un indicador, incluidos filtros y presentación, requiere que **alguien distinto de quien lo implementó** contraste la versión resultante con la definición y una referencia reproducible. Registrá quién validó, qué versión, con qué evidencia y qué diferencias encontró.
4. Quien implementó corrige los hallazgos confirmados y repite las pruebas. Pedí una nueva validación independiente de los resultados afectados. Si falta el especialista, informá a Alessandro qué revisión queda pendiente. Mantené el indicador pendiente de validación hasta obtener una revisión independiente. La autoverificación del implementador es una prueba técnica.
5. Como asistente principal, conciliá discrepancias entre especialistas, verificá los contratos entre capas y ejecutá las pruebas de integración pertinentes. Informá a Alessandro las decisiones que requieran su aprobación y el estado real de cada revisión.

### CodeRabbit y aprobación

CodeRabbit es el revisor técnico automatizado principal del código en PR, incluido SQL. Contrastá sus hallazgos con el código y las pruebas. Si falta la revisión automática, solicitá la manual cuando esté autorizado publicar en el PR. Evitá duplicar revisiones generales y verificá los controles disponibles de GitHub Actions para la versión revisada.

Registrá por separado la revisión técnica, la validación estadística y la autorización de Alessandro para integrar o desplegar.

## GitHub Issues y Projects

Aplicá este flujo cuando la tarea incluya GitHub. Respetá las restricciones de trabajo local. Separá el permiso para implementar del permiso para publicar comentarios o editar el tablero.

1. Identificá la Issue y leé descripción, criterios, restricciones y comentarios con `gh issue view <número> --repo <propietario>/<repositorio> --json title,body,comments`. Verificá el repositorio de origen antes de sustituir los parámetros.
2. Antes de editar el proyecto, consultá `gh project view 1`, `gh project field-list 1` y `gh project item-list 1`, cada uno con `--owner <propietario> --format json`. Cubrí todas las páginas según la CLI disponible y contrastá el total. Verificá repositorio y número de Issue. Obtené de esas respuestas los IDs del proyecto, tarjeta, campo Status y opción.
3. Con autorización explícita para el seguimiento, comentá el inicio y pasá la tarjeta a `Trabajando`. Registrá hitos o bloqueos materiales. Cuando el cambio esté listo para revisión, resumí archivos, pruebas, resultados, limitaciones y pendientes en la Issue y pasá a `En revisión`. Verificá cada escritura.
4. Si falta la tarjeta, hay permisos insuficientes o falla un comando, comunicá el error sin secretos y el estado real al usuario y, si está autorizado y es posible, en la Issue. Marcar `Hecho` y cerrar la Issue requieren aprobación explícita para cada acción.

## Verificación y entrega

Elegí pruebas proporcionales al riesgo y al alcance autorizado. Revisá sus efectos antes de ejecutarlas. Desde la raíz, según el cambio y con las dependencias disponibles:

- **Documentación**. Verificá rutas, enlaces locales, instrucciones, coherencia con la configuración y formato.
- **Frontend**. Ejecutá `npm run build --prefix frontend` para TypeScript y Vite. Para períodos, usá `node --test frontend/tests/periods.test.mjs`. Comprobá filtros globales, carga, error, ausencia de resultados, móvil y accesibilidad cuando se vean afectados.
- **ETL**. Ejecutá las pruebas pertinentes de `python -B -m unittest discover -s scripts -p 'test_*.py'`. Incluí entradas inválidas, conflictos y reintentos cuando corresponda.
- **SQL y API**. Para períodos, ejecutá `node --test scripts/check-periods-sql.test.mjs`. Usá los casos de `sql/tests/` en un entorno aislado y comprobá RPC con y sin filtros, límites temporales, denegaciones y regresiones en indicadores existentes.

Antes de dar por completada la tarea, revisá el diff final, `git diff --check`, los archivos nuevos y el estado de Git contra el inicial. Contrastá el resultado con los criterios de aceptación. Si falta una verificación necesaria, dejala pendiente e indicá el motivo.

Informá archivos afectados, decisiones, comandos ejecutados, resultados y limitaciones. En auditorías, separá **hechos comprobados** con evidencia reproducible, **hipótesis** con la prueba que falta y **recomendaciones** con impacto y aprobación requerida. Proponé la alternativa más sencilla cuando reduzca costo o riesgo.
