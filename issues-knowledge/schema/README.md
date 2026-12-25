# Esquema de referencia

[issues_schema.sql](issues_schema.sql) es un modelo de datos de referencia para PostgreSQL 15+ del
módulo de gestión de issues: núcleo genérico, workflow como datos, dos plantillas, relaciones,
comentarios, aprobaciones, SLA, planificación y la extensión de releases. No es una migración de un
producto: sirve para entender, discutir y probar el modelo. Las reglas que hace cumplir están
explicadas en [../patrones.md](../patrones.md) y [../workflow.md](../workflow.md).

Depende de la parte B (tenant) del esquema de plataforma
([../../plataforma-knowledge/schema/](../../plataforma-knowledge/schema/README.md)): miembros, roles,
permisos, outbox y audit log viven allí. Un tenant tiene su propia base; no hay `tenant_id`.

## Secciones

| # | Sección | Tablas y funciones principales | Fase |
|---|---|---|---|
| 0 | Registro en la plataforma | Módulo `issues`, alcance `issues.team`, 22 permisos, roles `team_lead`, `team_member`, `guest`, `issues_agent` | Mínimo |
| 1 | Catálogos y plantillas | `template`, `issue_type`, `priority`, `severity`, `resolution`, `label`, `policy`, `work_calendar`, `calendar_holiday` | Mínimo |
| 2 | Equipos y workflows | `team`, `team_issue_type`, `workflow`, `workflow_version`, `status`, `transition`, `policy_setting` | Mínimo |
| 3 | Planificación por resultado | `initiative`, `project`, `project_team`, `project_update`, `milestone` | F2 |
| 4 | Issue | `issue`, `issue_key_alias`, `issue_label`, `issue_watcher`, `issue_relation`, `comment`, `attachment`, `approval`, `issue_activity`, `command_request` | Mínimo |
| 5 | SLA | `sla_policy`, `sla_timer` | Mínimo |
| 6 | Ciclos | `cycle`, `cycle_issue`, `team_daily_snapshot` | Mínimo / F2 |
| 7 | Automatización e IA | `automation_rule`, `automation_run`, `ai_suggestion` | F2 |
| 8 | Extensión de releases (schema `issues_releases`) | `product`, `component`, `release`, `release_issue` | Solo software |
| 9–15 | Lógica | Utilidades (`fn_rank_between`, `fn_custom_fields_error`), autorización (`fn_can`, `fn_can_read`), garantías del issue, plantillas (`fn_apply_template`, `fn_publish_workflow_version`), motor (`fn_transition`, `fn_available_transitions`), comandos (`fn_create_issue`, `fn_assign`, `fn_set_reviewer`, `fn_comment`, `fn_relate`, `fn_issue_relations`, `fn_search`, `fn_move_to_team`), ciclos (`fn_start_cycle`, `fn_close_cycle`) | — |
| 16b | Proyectos | `fn_can_read_team`, `fn_can_read_project`; al menos un equipo por proyecto; un issue suma su equipo al proyecto | F2 |
| 16c | Vistas del motor común | Registro de `issues.issue` e `issues.project` en el catálogo de plataforma; campos configurables como `cf.<clave>` (`trg_issue_type_view_fields`); `platform.view.publish` para líderes | F2 |
| 16 | Vistas | `v_issue`, `v_blocked_issue`, `v_category_interval`, `v_issue_flow_time`, `v_team_cycle_time`, `v_cycle_summary` | — |
| 17 | Plantillas de referencia | `software` (T01–T14) e `internal_request` (R01–R09), como datos | — |

`[F2]` en el SQL marca tablas que existen desde el inicio aunque su pantalla llegue después
([patrones.md › 19](../patrones.md#19-el-mínimo-viable-es-un-subconjunto-del-modelo-completo)).

## Diagrama entidad-relación (núcleo)

```mermaid
erDiagram
  template ||--o{ team : "nace de"
  team ||--o{ team_issue_type : ""
  issue_type ||--o{ team_issue_type : ""
  team ||--|| workflow : ""
  workflow ||--o{ workflow_version : "versiones inmutables"
  workflow_version ||--o{ status : ""
  workflow_version ||--o{ transition : ""
  status ||--o{ transition : "de / a"
  team ||--o{ issue : "dueño"
  workflow_version ||--o{ issue : "sigue"
  status ||--o{ issue : "está en"
  issue_type ||--o{ issue : ""
  priority ||--o{ issue : ""
  resolution ||--o{ issue : ""
  issue ||--o{ issue : "sub-issue (un nivel)"
  issue ||--o{ issue_relation : "origen / destino"
  issue ||--o{ comment : ""
  issue ||--o{ attachment : ""
  issue ||--o{ approval : ""
  issue ||--o{ issue_activity : ""
  issue ||--o{ issue_key_alias : "claves anteriores"
  issue ||--o{ sla_timer : ""
  sla_policy ||--o{ sla_timer : ""
  team ||--o{ cycle : ""
  cycle ||--o{ cycle_issue : ""
  issue ||--o{ cycle_issue : ""
  project ||--o{ issue : ""
  project ||--o{ milestone : ""
  milestone ||--o{ issue : ""
  initiative }o--o{ project : "initiative_project"
  member ||--o{ issue : "reporter / assignee / reviewer"
  release ||--o{ release_issue : "extensión"
  issue ||--o{ release_issue : ""
```

`member` es `platform.member`. La extensión de releases referencia al issue; el núcleo no la conoce.

## Cargarlo y probarlo

```bash
createdb is_ref
psql -v ON_ERROR_STOP=1 -d is_ref -f ../../plataforma-knowledge/schema/plataforma_schema.sql
psql -v ON_ERROR_STOP=1 -d is_ref -f issues_schema.sql
psql -d is_ref -f pruebas/datos.sql       # equipos SOP (software), RH (solicitudes), LEG (software, privado) y sus miembros
psql -d is_ref -f pruebas/smoke.sql       # dos plantillas, un issue de punta a punta, solicitud con aprobación, backlog, ciclo, métricas, guardas
psql -d is_ref -f pruebas/workflow.sql    # reglas del motor, reviewer, resoluciones, reapertura, sistema, agentes, versiones, mover, releases
psql -d is_ref -f pruebas/relaciones.sql  # bloqueos y ciclos, acceso indirecto, búsqueda, menciones, acceso excepcional, invitados
```

Resultado esperado (verificado el 2026-12-22 en PostgreSQL 16):

- `smoke.sql`: SOP y LEG con 7 estados y 14 transiciones, RH con 6 y 9 y vocabulario «solicitud»;
  SOP-1 nace en Triage (backlog, versión 1); `CUSTOM_FIELD_INVALID`, `SEVERITY_NOT_APPLICABLE`,
  `CLASSIFICATION_REQUIRED`, `ACCEPTANCE_CRITERIA_REQUIRED` y `RESOLUTION_NOT_FOR_TYPE`; SOP-1 en
  Hecho con versión 6, actividad y 5 eventos en el outbox; RH-1 Atendida con resolución `fulfilled`
  aprobada por Eva; backlog SOP-4 (P0), SOP-5 (P1), SOP-2 y SOP-3 (P3); un solo ciclo activo; ciclo 1
  cerrado con comprometido 2, agregado 1, completado 1, arrastrado 2 y el ciclo 2 recibe 2;
  intervalos backlog, unstarted, started, started, completed y lead ≥ cycle; guardas
  `ASSIGNEE_NOT_IN_TEAM`, `TEMPLATE_FIELDS_REQUIRED`, `CYCLE_ISSUE_ALREADY_PLANNED`, `CYCLE_CLOSED`,
  `CYCLE_TEAM_MISMATCH` y `MILESTONE_PROJECT_MISMATCH`; proyectos: `PROJECT_TEAM_REQUIRED` al crear
  sin equipo y al quitar el único; un issue de RH suma RH a «Cierre contable» (equipos RH, SOP) con 1
  aviso; Max no ve «Auditoría interna» (solo LEG, privado) y sí «Cierre contable»; Pia ve ambos.
  Vistas: los campos configurables quedan en el catálogo (`cf.copies` número sumable, `cf.purpose`
  selección agrupable, el resto texto); son válidos el tablero por estado, el calendario por fecha
  límite, la línea de tiempo de proyectos, el gráfico de estimación por prioridad y la tabla agrupada
  por `cf.purpose`; `VIEW_LAYOUT_REQUIRES_FIELD` (tablero por etiquetas), `VIEW_LAYOUT_NOT_ALLOWED`
  (línea de tiempo de issues), `VIEW_FIELD_NOT_FILTERABLE` (orden manual); Max no publica para SOP
  (`VIEW_PERMISSION_DENIED`); el tablero de SOP lo abren Max y Eva (equipo público) y no Gus (externo);
  la vista de LEG no la abre ninguno de los tres.
- `workflow.sql`: `TRANSITION_NOT_ALLOWED`, `ISSUE_STATE_REQUIRES_TRANSITION`,
  `TRANSITION_FORBIDDEN`, `ISSUE_VERSION_CONFLICT`; Lia ve «accept, cancel, reject, request_info» y
  Max ninguna; el mismo `request_id` dos veces deja una versión y un evento; `REVIEWER_REQUIRED`,
  `REVIEWER_IS_ASSIGNEE`, `REVIEWER_MUST_BE_PERSON`, `REVIEWER_WITHOUT_PERMISSION`,
  `EVIDENCE_REQUIRED`; rechazo de revisión con 1 rechazo contado; `RESOLUTION_REQUIRED`,
  `RESOLUTION_CLASS_MISMATCH`, `DUPLICATE_OF_REQUIRED`; duplicado con relación creada;
  `ISSUE_CLOSED_IMMUTABLE`; reapertura a Triage sin resolución y con 1 reapertura;
  `PARENT_DEPTH_EXCEEDED`, `OPEN_CHILDREN`; el sistema no puede aceptar y sí cerrar por falta de
  respuesta (`obsolete`); el flujo del agente queda con actor member, agent, agent, member;
  `WORKFLOW_VERSION_IMMUTABLE`, `WORKFLOW_INVALID`; mover de equipo: `PERMISSION_DENIED`,
  `TYPE_NOT_IN_TEAM`, y LEG-1 en Por hacer con la clave vieja redirigiendo; releases:
  `RELEASE_ISSUE_NOT_DONE`, `RELEASE_APPROVAL_DENIED`, `RELEASE_IMMUTABLE` y 2.4.0 en producción
  aprobado por el admin.
- `relaciones.sql`: SOP-15 bloqueado por SOP-14 con motivo; `RELATION_SELF`, `RELATION_DUPLICATE`,
  `RELATION_CYCLE` (directo y A→B→C→A); al cancelar el bloqueante el bloqueado se libera; 5 eventos
  `RelacionCreada`; Max ve «Issue sin acceso» para la relación con LEG; búsqueda «tipo de cambio»:
  Max 3, Pia 4, admin 3; `ISSUE_NOT_FOUND` para Max y el admin en LEG; la mención a Max se informa
  como sin acceso; acceso excepcional del admin con 1 registro de auditoría; el invitado ve el suyo,
  no otro, y su búsqueda devuelve 0.

Ninguna línea de la salida debe decir `MAL`. Las pruebas usan datos ficticios y se corren en ese
orden sobre una base limpia.

## Qué hace cumplir la base

| Código | Regla |
|---|---|
| `ISSUE_STATE_REQUIRES_TRANSITION`, `TRANSITION_NOT_ALLOWED` | El estado solo cambia por una transición declarada |
| `TRANSITION_FORBIDDEN`, `PERMISSION_DENIED`, `ASSIGN_FORBIDDEN`, `REVIEWER_CHANGE_FORBIDDEN` | Condición: permiso en el alcance del equipo y relación con el issue |
| `ISSUE_NOT_FOUND` | Lo que no se puede leer no existe (404), también al relacionar, mover o comentar |
| `ISSUE_VERSION_CONFLICT` | Bloqueo optimista con la versión esperada |
| `CLASSIFICATION_REQUIRED`, `TEMPLATE_FIELDS_REQUIRED`, `COMMENT_REQUIRED`, `REASON_REQUIRED`, `ASSIGNEE_REQUIRED`, `ACCEPTANCE_CRITERIA_REQUIRED`, `EVIDENCE_REQUIRED`, `REVIEWER_REQUIRED`, `OPEN_CHILDREN` | Validadores del catálogo |
| `RESOLUTION_REQUIRED`, `RESOLUTION_NOT_FOUND`, `RESOLUTION_CLASS_MISMATCH`, `RESOLUTION_NOT_FOR_TYPE`, `DUPLICATE_OF_REQUIRED` | Resolución obligatoria al cerrar, de la clase y el tipo correctos |
| `SUCCESS_REQUIRES_VALIDATION` | El éxito solo por un paso de revisión o aprobación |
| `REVIEWER_IS_ASSIGNEE`, `SELF_REVIEW_FORBIDDEN`, `REVIEWER_MUST_BE_PERSON`, `REVIEWER_WITHOUT_PERMISSION` | Nadie aprueba su propio trabajo; el reviewer es una persona con permiso |
| `ISSUE_CLOSED_IMMUTABLE`, `ISSUE_ARCHIVED`, `ISSUE_DELETE_FORBIDDEN` | Cerrado no se edita; nada se borra |
| `CUSTOM_FIELD_INVALID`, `SEVERITY_NOT_APPLICABLE`, `TYPE_NOT_IN_TEAM` | Datos según el tipo y el equipo |
| `ASSIGNEE_NOT_IN_TEAM`, `PARENT_DEPTH_EXCEEDED`, `MILESTONE_PROJECT_MISMATCH` | Coherencia del issue |
| `RELATION_SELF`, `RELATION_DUPLICATE`, `RELATION_CYCLE` | Relaciones sin autorreferencia, duplicados ni ciclos |
| `COMMENT_DELETE_FORBIDDEN`, `COMMENT_IMMUTABLE_FIELDS`, `COMMENT_AUTHOR_ONLY` | Solo el autor edita; no se borra |
| `WORKFLOW_VERSION_IMMUTABLE`, `WORKFLOW_INVALID`, `VALIDATOR_UNKNOWN` | Versiones publicadas inmutables; workflow válido; solo catálogo |
| `CYCLE_ISSUE_ALREADY_PLANNED`, `CYCLE_TEAM_MISMATCH`, `CYCLE_CLOSED`, `CYCLE_NOT_PLANNED`, `CYCLE_NOT_ACTIVE` | Un ciclo abierto por issue; ciclos del equipo; ciclo cerrado inmutable |
| `RELEASE_ISSUE_NOT_DONE`, `RELEASE_IMMUTABLE`, `RELEASE_APPROVAL_DENIED`, `RELEASE_NOT_APPROVED` | Releases solo con issues terminados, liberados con permiso, inmutables después |
| `PROJECT_TEAM_REQUIRED` | Un proyecto pertenece al menos a un equipo (restricción diferida) |
| `TEAM_NOT_FOUND`, `TEMPLATE_NOT_FOUND`, `RANK_ORDER` | Referencias y orden fraccional |

Los códigos de plataforma (`AUDIT_APPEND_ONLY`, `ROLE_NOT_ALLOWED_FOR_EXTERNAL`, …) están en
[su README](../../plataforma-knowledge/schema/README.md#qué-hace-cumplir-la-base).

## Qué tablas lee y escribe cada proceso

| Proceso | Lee | Escribe |
|---|---|---|
| Crear equipo desde plantilla | `template` | `team`, `issue_type`, `resolution`, `workflow`, `workflow_version`, `status`, `transition`, `team_issue_type` |
| Reportar | `team`, `issue_type`, `status` inicial, permisos | `issue`, `issue_activity`, `platform.outbox` |
| Transicionar | `transition`, `status`, `resolution`, `approval`, `issue_relation` (hijos, duplicado), permisos, `command_request` | `issue`, `approval`, `comment`, `issue_relation` (duplicado), `issue_activity`, `command_request`, `platform.outbox` |
| Ofrecer acciones a la interfaz | `transition`, permisos, relación con el issue | — |
| Relacionar | `issue_relation` (grafo), `fn_can_read` | `issue_relation`, `platform.outbox` |
| Buscar | `issue.search_vector`, `fn_can_read` | — |
| Mover de equipo | `team_issue_type`, `status` del destino | `issue`, `issue_key_alias`, `platform.outbox` |
| Iniciar y cerrar ciclo | `cycle`, `cycle_issue`, `issue` | `cycle`, `cycle_issue` (compromiso, arrastre) |
| Métricas | `issue_activity` (transiciones) | Vistas; `team_daily_snapshot` por consumidor |
| Liberar un release | `release_issue`, `issue`, permisos | `release` |

## Lo que el esquema todavía no tiene

- **Consumidores:** la actividad se escribe en la misma transacción para que las pruebas la vean; en
  producción la construye un consumidor del outbox. Tampoco están las políticas ejecutándose (avisos,
  cierre por plazo), el reloj de SLA (minutos laborables con calendario y feriados) ni la foto diaria.
- **Migración de workflow:** publicar una versión que retira estados no mapea ni migra los issues.
- **Producto en el issue** fuera de los releases, **jerarquía de equipos** e **issues recurrentes**.
- **Proyecto en curso automático** al iniciar su primer issue, y avance de proyectos e iniciativas.
- **Búsqueda:** usa la configuración `spanish` sin `unaccent` y no indexa comentarios.
- **Reglas, IA y agentes:** las tablas existen; el motor de reglas, los embeddings y los límites de
  ejecución no.
- **Notificaciones e inbox** y adjuntos en almacenamiento externo. Las vistas guardadas ya son del
  motor de plataforma; falta la consulta que el módulo entrega al motor para cada entidad.
