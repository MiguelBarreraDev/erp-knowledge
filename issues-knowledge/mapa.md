# Mapa de gestión de issues

Las piezas de un sistema de gestión de issues (núcleo, plantillas, planificación, métricas,
automatización), en orden de dependencia, con su contenido, sus menús y su equivalente en el mercado.
Es la puerta de entrada al resto de esta base.

- **Regla de lectura:** no hay workflow sin issue, no hay métricas sin categorías y eventos, y no hay
  automatización sin comandos con permisos. Se estudia y se construye en ese orden.
- **Modelo de datos:** las tablas citadas están en [schema/issues_schema.sql](schema/issues_schema.sql).
- **La identidad y el acceso no están aquí:** tenants, miembros, roles, permisos, invitaciones,
  outbox y audit log son de la plataforma: [plataforma-knowledge](../plataforma-knowledge/README.md).

## Índice

1. [Mapa en capas (orden de dependencia)](#1-mapa-en-capas-orden-de-dependencia)
2. [Cada capa en detalle](#2-cada-capa-en-detalle)
3. [Cómo se traduce a menús](#3-cómo-se-traduce-a-menús)
4. [Equivalencias con el mercado](#4-equivalencias-con-el-mercado)
5. [Orden de estudio y de construcción](#5-orden-de-estudio-y-de-construcción)
6. [Por profundizar](#6-por-profundizar)

---

## 1. Mapa en capas (orden de dependencia)

| Nivel | Capa | Pregunta que responde | Depende de |
|---|---|---|---|
| 0 | Plataforma | ¿Quién es, en qué tenant, qué puede hacer y qué quedó registrado? | — |
| 1 | Catálogos y plantillas | ¿Qué tipos, prioridades, resoluciones y workflows existen? | 0 |
| 2 | Equipos y workflows | ¿Quién es dueño del trabajo y por qué pasos pasa? | 1 |
| 3 | **Issue y motor de transiciones** | ¿Qué se pide, en qué estado está y quién lo tiene? | 2 |
| 4 | Relaciones, comentarios, adjuntos | ¿Con qué se conecta y qué se dijo? | 3 |
| 5 | Planificación | ¿Cuándo se hace y para qué resultado? | 3 |
| 6 | SLA y políticas | ¿A tiempo? ¿Qué reacciona solo? | 3 |
| 7 | Métricas | ¿Cómo fluye el trabajo? | 3, 5, 6 |
| 8 | Automatización, IA y agentes | ¿Qué se puede delegar sin perder control? | Todo |
| Extensión | Releases, Git y CI/CD | ¿Qué llegó a producción? | 3 (solo software) |

---

## 2. Cada capa en detalle

### Nivel 0. Plataforma

- **Contenido:** identidad global, tenant (BD por tenant), miembros internos, externos y agentes,
  permisos `módulo.recurso.acción`, roles con alcance, invitaciones, acceso excepcional, outbox,
  audit log, configuración por capas.
- **Detalle:** [plataforma-knowledge](../plataforma-knowledge/README.md). El módulo registra en ella
  su alcance `issues.team`, su catálogo de permisos y sus roles por defecto.

### Nivel 1. Catálogos y plantillas

- **Conceptos:** plantilla, arquetipo, tipo con campos (JSON Schema), prioridad, severidad,
  resolución con clase, etiqueta, política, calendario laboral.
- **Detalle:** [plantillas.md](plantillas.md).
- **Tablas:** `template`, `issue_type`, `priority`, `severity`, `resolution`, `label`, `policy`,
  `work_calendar`, `calendar_holiday`.

### Nivel 2. Equipos y workflows

- **Conceptos:** equipo con clave y visibilidad, workflow versionado, estado con categoría,
  transición con condiciones, validadores y acciones.
- **Detalle:** [workflow.md](workflow.md), [dominio.md › Permisos](dominio.md#permisos-del-módulo-y-visibilidad).
- **Tablas:** `team`, `team_issue_type`, `workflow`, `workflow_version`, `status`, `transition`,
  `policy_setting`.

### Nivel 3. Issue y motor de transiciones

- **Conceptos:** issue, clave, assignee, reviewer, criterios de aceptación, resolución, fechas
  derivadas, versión, idempotencia, aprobación, actividad.
- **Detalle:** [dominio.md](dominio.md), [workflow.md](workflow.md).
- **Tablas:** `issue`, `issue_key_alias`, `issue_label`, `issue_watcher`, `approval`,
  `issue_activity`, `command_request`.
- **Funciones:** `fn_create_issue`, `fn_transition`, `fn_available_transitions`, `fn_assign`,
  `fn_set_reviewer`, `fn_move_to_team`.

### Nivel 4. Relaciones, comentarios, adjuntos

- **Conceptos:** bloquea, duplica, causa, relacionado; bloqueo derivado; menciones; acceso indirecto.
- **Tablas:** `issue_relation`, `comment`, `attachment`; vista `v_blocked_issue`.
- **Funciones:** `fn_relate`, `fn_issue_relations`, `fn_comment`, `fn_search`.

### Nivel 5. Planificación

- **Conceptos:** backlog ordenado, ciclo, proyecto, hito, iniciativa, estimación.
- **Detalle:** [planificacion.md](planificacion.md).
- **Tablas:** `cycle`, `cycle_issue`, `project`, `project_team`, `project_update`, `milestone`,
  `initiative`, `initiative_project`.

### Nivel 6. SLA y políticas

- **Detalle:** [metricas-y-sla.md › SLA](metricas-y-sla.md#sla), [workflow.md › Políticas](workflow.md#políticas).
- **Tablas:** `sla_policy`, `sla_timer`, `policy`, `policy_setting`.

### Nivel 7. Métricas

- **Detalle:** [metricas-y-sla.md](metricas-y-sla.md).
- **Vistas y tablas:** `v_category_interval`, `v_issue_flow_time`, `v_team_cycle_time`,
  `v_cycle_summary`, `team_daily_snapshot`.

### Nivel 8. Automatización, IA y agentes

- **Detalle:** [automatizacion-e-ia.md](automatizacion-e-ia.md).
- **Tablas:** `automation_rule`, `automation_run`, `ai_suggestion`.

### Extensión. Releases

- **Detalle:** [planificacion.md › Releases](planificacion.md#releases).
- **Tablas (schema `issues_releases`):** `product`, `component`, `release`, `release_issue`.

---

## 3. Cómo se traduce a menús

```
Siempre: Crear · Buscar · Paleta de comandos · Notificaciones
Lo mío
  ├─ Inbox
  ├─ Mis issues
  └─ Mis revisiones / Mis aprobaciones
Mi equipo (uno por equipo)
  ├─ Triage
  ├─ Lista · Tablero
  ├─ Ciclos
  └─ Vistas del equipo
Organización
  ├─ Proyectos · Iniciativas
  ├─ Releases (si la extensión está activa)
  ├─ Métricas
  └─ Administración: equipos, miembros y roles, catálogos, plantillas, políticas, SLA, audit log
```

Detalle de cada pantalla en [ux.md](ux.md#pantallas).

---

## 4. Equivalencias con el mercado

| Capa | Jira | Linear | GitHub | ServiceNow |
|---|---|---|---|---|
| Plantillas | Project templates; Software / Work Management / Service Management | — | Issue templates y forms | Aplicaciones ITSM, HRSD, Legal |
| Workflow | Workflow schemes, transitions, conditions, validators, post functions | Workflow states por equipo | Open / closed con state reason | State model, flows |
| Issue | Issue | Issue | Issue | Incident, Request item, Task |
| Planificación | Sprints, epics, versions, Plans | Cycles, projects, initiatives | Projects (iterations, milestones) | Agile, PPM |
| SLA | SLA (JSM) | SLA | — | SLA definitions |
| Métricas | Reports, control chart | Insights | Insights (Projects) | Performance Analytics |
| Automatización | Automation | Automations, agents | Actions | Flow Designer |

Vocabulario término a término en [glosario.md](glosario.md#equivalencias).

---

## 5. Orden de estudio y de construcción

1. [patrones.md](patrones.md): las decisiones que son caras de deshacer.
2. [dominio.md](dominio.md): aggregates, invariantes, eventos, permisos.
3. [workflow.md](workflow.md) y [plantillas.md](plantillas.md): el motor y sus dos configuraciones.
4. [schema/](schema/README.md): cargarlo y correr las pruebas.
5. [ux.md](ux.md), [planificacion.md](planificacion.md), [metricas-y-sla.md](metricas-y-sla.md).
6. [automatizacion-e-ia.md](automatizacion-e-ia.md) al final.

**Fases de producto** (cada una valida algo antes de abrir la siguiente):

| Fase | Qué entra | Qué valida |
|---|---|---|
| Mínimo viable | Núcleo, dos plantillas de arquetipos distintos (software y solicitudes), triage, lista, tablero, detalle, permisos por equipo, historial | Que dos equipos distintos trabajan todo su flujo sin código propio |
| 2 | Ciclos y métricas de flujo; mesa de ayuda con SLA y colas | Políticas de SLA, cadencias |
| 3 | Proyectos e iniciativas; plantillas propias de la organización; workflow editable | Configurabilidad sin código |
| 4 | Portal para externos; flujos entre áreas | Trabajo que cruza áreas |
| 5 | Reglas, IA y agentes | Automatización con control |

El mínimo viable es un subconjunto del modelo completo
([patrones.md › 19](patrones.md#19-el-mínimo-viable-es-un-subconjunto-del-modelo-completo)): las
tablas marcadas `[F2]` en el esquema existen desde el inicio aunque la pantalla llegue después.

---

## 6. Por profundizar

- **Jerarquía de equipos** (un área con subequipos): herencia de miembros, vistas y métricas.
- **Issues recurrentes:** generar un issue por período con su fecha.
- **Producto en el issue:** clasificar por producto o componente fuera de los releases, y que la
  plantilla de software lo exija.
- **Flujos entre áreas:** ¿una solicitud que genera trabajo en otro equipo es una relación o un
  sub-issue en otro equipo?
- **Plantillas de incidente y cambio:** workflows de referencia con sus validadores.
- **Migración de issues al publicar un workflow que retira estados:** función de mapeo y migración en
  lote (el esquema solo impide editar versiones publicadas).
- **Reloj de SLA:** cálculo de minutos laborables con calendario y feriados (el esquema tiene las
  tablas, no el consumidor).
- **Visibilidad por issue** (además de por equipo), si un caso real la pide.
- **Exportación de métricas** (CSV, API).
- **Brief de proyecto** y roadmap en línea de tiempo.
- **Campos excluidos de la IA** por plantilla (RRHH, legal).
