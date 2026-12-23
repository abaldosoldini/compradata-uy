# CompraData UY

## Identidad y propósito

Observatorio público, gratuito e independiente de las contrataciones estatales de Uruguay.

El proyecto busca facilitar el acceso y análisis de información pública y demostrar competencias profesionales en ingeniería de datos, estadística aplicada, business intelligence y desarrollo web.

## Principios del producto

- Acceso público y sin registro.
- Sin inteligencia artificial como dependencia de producción.
- Datos oficiales, verificables y trazables.
- Diseño profesional, intuitivo y adaptable a móviles.
- Infraestructura de bajo costo, simplicidad y mantenibilidad.
- Priorizar calidad sobre cantidad de funcionalidades.

## Alcance actual

- Análisis histórico según la cobertura que determinen los datos disponibles, validados y autorizados para publicación.
- Trabajar principalmente con los datos ya incorporados; no asumir actualizaciones en tiempo real.
- No implementar actualizaciones automáticas sin autorización.
- No presentar oportunidades comerciales como vigentes si su vigencia no puede verificarse.

## Arquitectura

- Frontend: React, TypeScript, Vite y Apache ECharts.
- Procesamiento: Python y SQLite.
- Base de datos: PostgreSQL y Supabase.
- API: PostgREST y funciones RPC.
- Despliegue: Cloudflare Pages.
- Control de versiones y gestión de tareas: Git y GitHub.

## Estructura del repositorio

- `frontend/`: aplicación web.
- `sql/`: esquema, funciones e indicadores.
- `scripts/`: procesamiento e importación de datos.
- `data/`: organización de datos.
- `docs/`: metodología, auditorías y decisiones técnicas.

Consultar únicamente los archivos relevantes para cada tarea.

## Delegación de agentes

Usar agentes solo cuando aporten valor y evitar trabajo paralelo innecesario.

### frontend

- Razonamiento preferido: low; ajustarlo cuando la complejidad lo justifique.
- Responsabilidades: interfaz, experiencia, componentes React, CSS responsive, visualizaciones, accesibilidad y estados de carga, error y ausencia de datos.
- No modificar cálculos estadísticos ni estructuras de datos.

### backend_data

- Razonamiento preferido: medium; ajustarlo cuando la complejidad lo justifique.
- Responsabilidades: PostgreSQL, Supabase, funciones RPC, integración de datos, ETL, rendimiento y seguridad técnica.
- No ejecutar modificaciones en producción sin autorización.

### statistics_audit

- Razonamiento preferido: medium; ajustarlo cuando la complejidad lo justifique.
- Responsabilidades: auditoría estadística y metodológica, calidad e integridad de datos, estructura y relaciones de la base de datos, consultas SQL y sus resultados, unidades de análisis, denominadores, duplicaciones, cobertura y reproducibilidad. Contrastar resultados con fuentes oficiales y pruebas empíricas cuando sea posible.
- Solo lectura por defecto. No realizar auditorías genéricas de código, estilo, seguridad o mantenibilidad, salvo cuando afecten directamente la integridad de datos o la validez estadística.

### CodeRabbit

- Responsable principal de la revisión técnica de todos los cambios de código mediante pull requests: calidad, arquitectura de software, seguridad, regresiones y mantenibilidad, incluido SQL desde la perspectiva técnica.
- Solicitar revisión manual cuando la automática no esté disponible. Evaluar los hallazgos contra el código antes de corregirlos; no asumir que son correctos ni exhaustivos.
- Los agentes frontend y backend_data implementan y corrigen hallazgos confirmados y ejecutan las pruebas pertinentes. Evitar repetir auditorías generales ya realizadas por CodeRabbit.
- Los cambios que afecten datos, consultas, esquema o indicadores requieren además validación de statistics_audit proporcional al riesgo. CodeRabbit no sustituye la validación empírica.
- GitHub Actions ejecuta los controles automatizados disponibles; no asumir que existen o que pasaron sin evidencia.
- Alessandro conserva la aprobación final. No integrar ni desplegar sin autorización explícita. La revisión de CodeRabbit no constituye autorización.

## Uso eficiente de recursos

- No realizar auditorías completas para cambios menores ni cargar archivos irrelevantes. Priorizar CodeRabbit para revisión técnica y reservar statistics_audit para cambios con impacto en datos o metodología.
- Escalar el razonamiento cuando la complejidad lo requiera.
- Evitar dependencias adicionales innecesarias y preferir soluciones sencillas y mantenibles.

## Metodología estadística

- Diferenciar procedimientos, llamados, adjudicaciones, contratos, proveedores y artículos.
- Verificar la unidad de análisis de cada indicador; evitar duplicaciones y agregaciones incorrectas.
- No sumar monedas diferentes sin normalización.
- Diferenciar valores nulos de valores iguales a cero.
- Considerar la cobertura temporal de las fuentes y advertir al comparar períodos incompletos.
- Documentar criterios de inclusión y exclusión; no inventar datos, indicadores ni resultados.
- Consultar `docs/methodology.md` y `docs/data_quality.md` antes de modificar indicadores.

## Diseño y experiencia de usuario

- Mantener coherencia visual entre secciones, legibilidad y experiencia adecuada en móviles.
- Evitar textos redundantes y mantener consistentes los filtros globales.
- Mostrar estados vacíos cuando no haya resultados, sin presentar la ausencia de datos como error técnico.
- Evitar gráficos que no aporten información relevante.

## Seguridad

- No publicar credenciales, secretos, datos privados ni información sensible de infraestructura en Issues, comentarios, commits o Pull Requests.
- No exponer credenciales ni claves privadas ni incorporar secretos al repositorio.
- Aplicar mínimo privilegio, respetar RLS de Supabase y validar entradas y datos externos.
- No ejecutar operaciones destructivas ni modificar infraestructura de producción sin autorización.

## Flujo de trabajo con GitHub Issues y Projects

1. Identificar la Issue que representa el trabajo. La existencia de una Issue no autoriza su implementación: el usuario debe autorizar explícitamente el inicio de la implementación. Consultar descripción, criterios de aceptación, restricciones, contexto y comentarios con `gh issue view <número> --repo abaldosoldini/compradata-uy --comments`.
2. Revisar `git status` y el estado de la rama antes de editar. Preservar cambios existentes. Usar una rama independiente cuando corresponda y no cambiar de rama si eso pone en riesgo trabajo del usuario.
3. Consultar dinámicamente el proyecto y sus campos antes de editar el tablero: `gh project view 1 --owner abaldosoldini --format json`, `gh project field-list 1 --owner abaldosoldini --format json` y `gh project item-list 1 --owner abaldosoldini --format json`. Considerar la paginación al listar tarjetas; recorrer todas las páginas mediante las opciones de paginación disponibles en la versión instalada de GitHub CLI y comprobar que la tarjeta objetivo se localizó antes de editarla. No asumir IDs de proyecto, tarjeta, campo ni opción; obtenerlos de estas respuestas.
4. Solo tras autorización explícita del usuario, publicar un comentario breve en la Issue con el trabajo iniciado y cambiar el campo Status de su tarjeta a `Trabajando` usando el ID de opción obtenido dinámicamente. Codex puede pasar una tarea autorizada a `Trabajando` y, al dejar el cambio listo para revisión, a `En revisión`. Si la Issue no está en el proyecto o los permisos lo impiden, informar el bloqueo en la Issue cuando sea posible y al usuario.
5. Mantener comentarios de avance cuando haya hitos, bloqueos o cambios materiales. Comunicar bloqueos concretos y el dato o permiso que falta; no atribuir al usuario acciones que no realizó.
6. Implementar el cambio mínimo que cumpla los criterios. Respetar principios, restricciones de seguridad y las reglas específicas por área.
7. Ejecutar verificaciones necesarias y proporcionales al riesgo y alcance del cambio. Informar comandos y resultados reales, incluyendo fallos y limitaciones, sin declarar verificaciones no ejecutadas.
8. Registrar en la Issue el resumen del cambio, archivos afectados, verificaciones y resultados, limitaciones y tareas pendientes. El estado `Hecho` y el cierre de la Issue requieren aprobación explícita del usuario; no inferirla del estado de los criterios ni de la existencia de la Issue.
9. No hacer commits, push, merge, cierres de Issues ni despliegues sin autorización explícita. No realizar modificaciones destructivas o en producción sin autorización.

### Comandos de referencia

- Issue y comentarios: `gh issue view <número> --repo abaldosoldini/compradata-uy --comments`; `gh issue comment <número> --repo abaldosoldini/compradata-uy --body "..."`.
- Proyecto: `gh project view 1 --owner abaldosoldini --format json`; `gh project field-list 1 --owner abaldosoldini --format json`; `gh project item-list 1 --owner abaldosoldini --format json`.
- Tras localizar la tarjeta por su número de Issue y obtener IDs de campo y opción de Status en la consulta actual: `gh project item-edit --id <item-id> --project-id <project-id> --field-id <status-field-id> --single-select-option-id <option-id>`.
- Si un comando de lectura o escritura falla, conservar y comunicar el error; no fingir que el cambio remoto se aplicó.

## Control de versiones

- Revisar `git status` antes de modificar archivos y preservar cambios ajenos.
- No revertir modificaciones ajenas ni hacer commits, push o despliegues sin autorización.
- Evitar refactorizaciones ajenas a la solicitud.

## Validación

- Verificar TypeScript después de cambios funcionales y la compilación cuando corresponda.
- Comprobar comportamiento de filtros y estados de carga, error y ausencia de resultados cuando el cambio los afecte.
- Comprobar que los cambios no alteren indicadores existentes cuando corresponda.
- No afirmar que una prueba fue realizada si no se ejecutó.

## Documentación

Consultar y mantener actualizados cuando corresponda: `README.md`, `docs/decisions.md`, `docs/roadmap.md`, `docs/methodology.md`, `docs/data_quality.md` y `docs/sources.md`.

## Comunicación

- Responder en español.
- Explicar decisiones técnicas relevantes, identificar riesgos y limitaciones.
- Informar archivos modificados y verificaciones realizadas.
- Cuestionar propuestas cuando exista una alternativa mejor.
- No afirmar que una acción fue ejecutada si no se realizó.
