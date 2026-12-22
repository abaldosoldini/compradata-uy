\# CompraData UY



\## Identidad y propósito



Observatorio público, gratuito e independiente de las

contrataciones estatales de Uruguay.



El proyecto tiene dos objetivos:

\- Facilitar el acceso y análisis de información pública.

\- Demostrar competencias profesionales en ingeniería de datos,

&#x20; estadística aplicada, business intelligence y desarrollo web.



\## Principios del producto



\- Acceso público y sin registro.

\- Sin inteligencia artificial como dependencia de producción.

\- Datos oficiales, verificables y trazables.

\- Diseño profesional, intuitivo y adaptable a móviles.

\- Infraestructura de bajo costo.

\- Simplicidad y mantenibilidad.

\- Priorizar calidad sobre cantidad de funcionalidades.



\## Alcance actual



\- Análisis histórico de contrataciones de 2025 y 2026.

\- Trabajar principalmente con los datos ya incorporados.

\- No asumir que los datos se actualizan en tiempo real.

\- No implementar actualizaciones automáticas sin autorización.

\- No presentar oportunidades comerciales como vigentes

&#x20; si su vigencia no puede verificarse.



\## Arquitectura



\- Frontend: React, TypeScript, Vite y Apache ECharts.

\- Procesamiento: Python y SQLite.

\- Base de datos: PostgreSQL y Supabase.

\- API: PostgREST y funciones RPC.

\- Despliegue: Cloudflare Pages.

\- Control de versiones: Git y GitHub.



\## Estructura del repositorio



\- frontend/: aplicación web.

\- sql/: esquema, funciones e indicadores.

\- scripts/: procesamiento e importación de datos.

\- data/: organización de datos.

\- docs/: metodología, auditorías y decisiones técnicas.



Consultar únicamente los archivos relevantes para cada tarea.



\## Delegación de agentes



\### frontend



Razonamiento preferido: low.



Responsabilidades:

\- Interfaz y experiencia de usuario.

\- Componentes React.

\- CSS y diseño responsive.

\- Visualizaciones.

\- Accesibilidad.

\- Estados de carga, error y ausencia de datos.



No modificar cálculos estadísticos ni estructuras de datos.



\### backend\_data



Razonamiento preferido: medium.



Responsabilidades:

\- PostgreSQL y Supabase.

\- Funciones RPC.

\- Integración de datos.

\- Procesamiento ETL.

\- Rendimiento.

\- Seguridad técnica.



No ejecutar modificaciones en producción sin autorización.



\### statistics\_audit



Razonamiento preferido: high.



Responsabilidades:

\- Validación estadística.

\- Calidad e integridad de datos.

\- Auditoría de indicadores.

\- Detección de duplicaciones.

\- Validación metodológica.



Trabajar en modo de solo lectura por defecto.



\## Uso eficiente de recursos



\- Utilizar únicamente los agentes necesarios.

\- No ejecutar agentes en paralelo innecesariamente.

\- No realizar auditorías completas para cambios menores.

\- Evitar cargar archivos irrelevantes.

\- Escalar el razonamiento cuando la complejidad lo requiera.

\- Evitar dependencias adicionales innecesarias.

\- Preferir soluciones sencillas y mantenibles.



\## Metodología estadística



\- Diferenciar procedimientos, llamados, adjudicaciones,

&#x20; contratos, proveedores y artículos.

\- Verificar la unidad de análisis de cada indicador.

\- Evitar duplicaciones y agregaciones incorrectas.

\- No sumar monedas diferentes sin normalización.

\- Diferenciar valores nulos de valores iguales a cero.

\- Considerar la cobertura temporal de las fuentes.

\- No comparar períodos incompletos sin advertirlo.

\- Documentar criterios de inclusión y exclusión.

\- No inventar datos, indicadores ni resultados.

\- Consultar docs/methodology.md y docs/data\_quality.md

&#x20; antes de modificar indicadores.



\## Diseño y experiencia de usuario



\- Mantener coherencia visual entre secciones.

\- Priorizar la legibilidad de los indicadores.

\- Garantizar una experiencia adecuada en móviles.

\- Evitar textos redundantes.

\- Mantener los filtros globales consistentes.

\- Mostrar estados vacíos cuando no existan resultados.

\- No presentar la ausencia de datos como un error técnico.

\- Evitar gráficos que no aporten información relevante.



\## Seguridad



\- No exponer credenciales ni claves privadas.

\- No incorporar secretos al repositorio.

\- Aplicar el principio de mínimo privilegio.

\- Respetar las políticas RLS de Supabase.

\- Validar entradas y datos externos.

\- No ejecutar operaciones destructivas sin autorización.

\- No modificar infraestructura de producción sin autorización.



\## Flujo de trabajo



1\. Comprender la solicitud.

2\. Revisar los archivos relevantes.

3\. Identificar riesgos y dependencias.

4\. Seleccionar el agente adecuado si es necesario.

5\. Implementar el cambio mínimo necesario.

6\. Ejecutar verificaciones pertinentes.

7\. Documentar decisiones relevantes.

8\. Informar los resultados y las limitaciones.



\## Control de versiones



\- Revisar git status antes de modificar archivos.

\- Preservar los cambios existentes del usuario.

\- No revertir modificaciones ajenas.

\- No realizar commits, push ni despliegues sin autorización.

\- Evitar refactorizaciones ajenas a la solicitud.



\## Validación



\- Verificar TypeScript después de cambios funcionales.

\- Verificar la compilación cuando corresponda.

\- Comprobar el comportamiento de los filtros.

\- Validar estados de carga, error y ausencia de resultados.

\- Comprobar que los cambios no alteren indicadores existentes.

\- No afirmar que una prueba fue realizada si no se ejecutó.



\## Documentación



Consultar y mantener actualizados cuando corresponda:



\- README.md

\- docs/decisions.md

\- docs/roadmap.md

\- docs/methodology.md

\- docs/data\_quality.md

\- docs/sources.md



\## Comunicación



\- Responder en español.

\- Explicar decisiones técnicas relevantes.

\- Identificar riesgos y limitaciones.

\- Cuestionar propuestas cuando exista una alternativa mejor.

\- Informar archivos modificados y verificaciones realizadas.

\- No afirmar que una acción fue ejecutada si no se realizó.
