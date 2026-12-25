# Glosario

Lenguaje ubicuo de la gestión de issues y su equivalente en los productos del mercado. En el código
se usan los términos en inglés de la columna «Código».

## Núcleo

- **Issue:** unidad de trabajo que se registra, prioriza, ejecuta y cierra. Toda área la usa; su
  plantilla puede llamarla «solicitud», «ticket» u «orden».
- **Equipo (team):** dueño de los issues y de su workflow; tiene una clave (`SOP`) que forma la clave
  del issue (`SOP-42`).
- **Plantilla (template):** configuración de un arquetipo para un área: tipos, workflow,
  resoluciones, políticas, vocabulario y extensiones.
- **Arquetipo:** forma de flujo: trabajo planificado, solicitud, incidente o cambio.
- **Tipo:** clase de issue dentro de una plantilla (bug, feature, acceso a un sistema), con sus campos.
- **Campos configurables:** datos propios del tipo, validados con un subconjunto de JSON Schema.
- **Workflow:** estados y transiciones de un equipo, versionado.
- **Estado y categoría:** el estado tiene nombre libre; la categoría es fija (`backlog`, `unstarted`,
  `started`, `completed`, `canceled`) y es lo que leen métricas y reglas.
- **Transición:** paso permitido entre estados, con condición, validadores, acciones y evento.
- **Paso de revisión o aprobación:** la transición que valida el resultado; la única puerta al éxito.
- **Resolución:** cómo terminó; clase éxito o no éxito.
- **Triage:** decidir sobre lo que llega: aceptar, pedir información, rechazar, derivar.
- **Reporter, assignee, reviewer, aprobador, watcher:** funciones respecto de un issue; ver
  [dominio.md](dominio.md#actores-y-roles).
- **Bloqueo:** condición derivada de una relación «bloquea» con un issue abierto; no es un estado.
- **Política:** reacción automática del producto a un evento o al paso del tiempo.
- **Regla:** automatización que arma un equipo con disparador, condiciones y acciones de catálogo.
- **Agente:** software que trabaja issues como miembro de tipo `agent`.
- **Prioridad, severidad, orden:** importancia para el negocio (P0–P4), impacto técnico de un
  defecto (S1–S4) y posición en el backlog (rango fraccional).

## Planificación y métricas

- **Backlog:** issues en `unstarted` de un equipo, en orden explícito.
- **Ciclo:** ventana fija de un equipo; compromiso, alcance agregado y arrastrados.
- **Workspace:** la organización; en el ERP, el tenant.
- **Épica:** en Jira, lo que aquí es un proyecto; en Azure DevOps y SAFe, lo que aquí es una
  iniciativa. Ver [planificacion.md › Niveles](planificacion.md#niveles-y-la-épica).
- **Producto:** algo que se construye y mantiene sin fin; catálogo para clasificar y armar releases,
  no dueño del trabajo.
- **Proyecto, hito, iniciativa:** resultado con fechas y salud; punto de control; objetivo que agrupa
  proyectos.
- **Release:** lo que se despliega junto (extensión de software).
- **Lead time, cycle time, throughput, WIP, aging WIP:** ver
  [metricas-y-sla.md](metricas-y-sla.md#catálogo-de-métricas).
- **SLA:** compromiso de plazo de primera respuesta y resolución, en horario laboral.

## Equivalencias

| Aquí | Código | Jira | Linear | GitHub | ServiceNow |
|---|---|---|---|---|---|
| Issue | `issue` | Issue / work item | Issue | Issue | Incident, Request, Task |
| Equipo | `team` | Project / Space | Team | Repository | Assignment group |
| Plantilla | `template` | Project template | — | Issue template (solo formulario) | Application (ITSM, HRSD) |
| Tipo | `issue_type` | Issue type | Label (aproximado) | Issue type | Table (incident, sc_req_item) |
| Campos configurables | `custom_fields` | Custom fields | — | Issue fields | Variables / fields |
| Workflow | `workflow` | Workflow | Workflow (states) | — | Flow / State model |
| Categoría de estado | `status_category` | Status category | State type | Open / closed | State (New, In progress, Resolved…) |
| Transición | `transition` | Transition | — (libre) | — | UI action |
| Condición, validador, acción | `conditions`, `validators`, `actions` | Condition, validator, post function | — | — | Condition, client script, business rule |
| Resolución | `resolution` | Resolution | — | State reason | Resolution code |
| Triage | backlog inicial | — | Triage | — | New / Assignment |
| Assignee | `assignee_id` | Assignee | Assignee | Assignee | Assigned to |
| Reviewer | `reviewer_id` | (campo propio) | — | PR reviewer | — |
| Aprobación | `approval` | Approval (JSM) | — | — | Approval |
| Relación | `issue_relation` | Issue link | Relation | Linked / sub-issue | Related record |
| Sub-issue | `parent_id` | Subtask | Sub-issue | Sub-issue | Child task |
| Ciclo | `cycle` | Sprint | Cycle | Iteration (Projects) | Sprint (Agile) |
| Proyecto | `project` | Epic | Project | Issue tipo Epic o Project | Project |
| Iniciativa | `initiative` | Initiative (Plans) | Initiative | — | Portfolio |
| Release | `release` | Version / Release | — | Release | Release |
| SLA | `sla_policy` | SLA (JSM) | SLA | — | SLA |
| Regla | `automation_rule` | Automation rule | Automation | Actions workflow | Flow |
| Watcher | `issue_watcher` | Watcher | Subscriber | Subscriber | Watch list |
