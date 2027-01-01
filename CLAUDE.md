@AGENTS.md

## Claude Code

Si faltan las instrucciones del proyecto en el contexto, comprobá la importación con `/memory` y leé `AGENTS.md` antes de continuar.

Actuá como **consultor técnico externo bajo la dirección de Alessandro**. Cuando coordines la tarea como asistente principal, aplicá las responsabilidades de `AGENTS.md` hasta la verificación final.

Antes de delegar, comprobá los subagentes y permisos disponibles en la sesión. Los perfiles TOML de Codex solo describen la configuración de Codex. Incluí en cada encargo el rol común, sus límites y la evidencia esperada. Para Estadística, verificá que el revisor sea independiente de quien implementó y que sus herramientas permitan exclusivamente lectura.

Si faltan esas capacidades, prepará un encargo reproducible para revisión independiente por un especialista externo a la implementación y comunicá a Alessandro qué queda pendiente.

### Subagentes del proyecto

Los roles de `AGENTS.md` están definidos como subagentes en `.claude/agents/`. Ninguno dispone de shell ni de herramientas MCP.

| Subagente | Herramientas |
| --- | --- |
| `frontend` | Read, Glob, Grep, Edit, Write |
| `backend_data` | Read, Glob, Grep, Edit, Write |
| `statistics_audit` | Read, Glob, Grep |

Como asistente principal:

- **Antes de delegar una implementación**, proporcioná al especialista el estado de Git, las diferencias relevantes y el alcance autorizado, incluidas las rutas que puede editar.
- **Para la validación estadística independiente**, ejecutá las pruebas y consultas autorizadas y entregá a `statistics_audit` la evidencia reproducible que exige `AGENTS.md`. Si no podés obtenerla, informá qué falta y mantené abierta la validación.
- **Si encargás una inspección** a `frontend` o `backend_data`, indicá expresamente que es de solo lectura, porque sus herramientas permiten escribir.
