# Auditoría del portfolio — 20/12/2026

Alcance: observatorio Compras Públicas UY, su página profesional, navegación y código del frontend; no se auditó el código de otros proyectos nombrados.

## Evaluación previa
| Área | Nota (1–10) | Prioridad | Hallazgo y medida |
|---|---:|---|---|
| Primera impresión | 5 | Crítico | El perfil estaba enterrado bajo metodología; autor y propuesta de valor ahora abren Sobre el proyecto. |
| Contenido y credibilidad | 7 | Importante | Herramientas enumeradas sin evidencias; añadir reconciliación, alcance, decisiones y documentación. |
| Proyectos | 5 | Importante | No se veía el trabajo en IA ni en R; añadir dos proyectos secundarios sin inventar demos ni métricas. |
| Navegación | 6 | Importante | Sin enlaces directos; selector de período irrelevante en metodología; introducir enlaces hash y retirar filtro en perfil. |
| Diseño | 7 | Importante | Identidad editorial valiosa, texto largo en una sola tarjeta; jerarquía con bloques y lectura resumida. |
| Mobile | 6 | Importante | Etiquetas de navegación de 10 px y controles pequeños; menú de tres columnas, controles de 44 px y tarjetas apiladas. |
| Accesibilidad | 6 | Importante | Estado de página no anunciado, gráfico sin tabla en Panorama, foco no uniforme; mejorar semántica, foco, acceso a contenido y alternativas textuales. |
| Rendimiento / SEO | 5 | Importante | ECharts completo, peticiones innecesarias y metadatos sociales básicos; módulos de gráficos diferidos, menos RPC, canonical y metadatos. |
| Errores técnicos / contenido | 7 | Importante | Posible desalineación de series por índice; buscar valores por mes; eliminar rótulos numerados prescindibles. |
| Seguridad / privacidad | 7 | Importante | Configuración pública por variables; no introducir secretos ni información de clientes. La revisión del código no sustituye una auditoría de permisos o historial. |
| Conversión | 4 | Crítico | Contacto al final; LinkedIn destacado arriba y al cierre, GitHub y teléfono visibles. |

## Validación y límites

- Se conserva el producto público, la base y los indicadores. No se introduce IA en producción.
- El 100% reconciliado corresponde a las claves de entidades normalizadas en las descargas, no a cobertura nacional ni a todos los campos.
- TypeScript y Vite compilan correctamente. El módulo de gráficos se carga de forma diferida. La advertencia de tamaño del módulo de gráficos se mantiene.
- La validación local con Chromium no pudo ejecutarse: el binario no estaba instalado. Las reglas responsive se revisaron en código, pero no sustituyen pruebas en teléfonos reales.
- Sin enlaces de demostración verificados para TutorIA y el analizador CCD, se presentan como proyectos independientes sin enlaces inventados.
- Pendiente: comprobar enlaces externos desde un navegador real, probar accesibilidad con lector de pantalla, Lighthouse/SEO social real y revisar permisos de producción por separado.
