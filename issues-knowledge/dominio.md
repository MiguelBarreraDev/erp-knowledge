# Dominio

El modelo de dominio de la gestión de issues: actores, contextos, aggregates, reglas, casos de uso,
eventos y permisos del módulo. Es la base de todo lo demás: el workflow, la planificación y el esquema
implementan lo que aquí se define. El vocabulario está en [glosario.md](glosario.md).

## Índice

1. [Actores y roles](#actores-y-roles)
2. [Context map](#context-map)
3. [Aggregates y límites transaccionales](#aggregates-y-límites-transaccionales)
4. [Invariantes y políticas](#invariantes-y-políticas)
5. [Casos de uso](#casos-de-uso)
6. [Eventos de dominio](#eventos-de-dominio)
7. [Permisos del módulo y visibilidad](#permisos-del-módulo-y-visibilidad)
8. [Referentes y fuentes](#referentes-y-fuentes)

---

## Actores y roles

Un rol en el dominio es lo que alguien hace con un issue, no quién es: la misma persona es reporter
en un issue y assignee en otro. Por eso «triager» y «reviewer» no son roles otorgados sino funciones
que ejerce quien tiene el permiso ([Permisos](#permisos-del-módulo-y-visibilidad)).

| Rol | Qué hace | Cómo se obtiene |
|---|---|---|
| Reporter | Crea el issue y aporta contexto | Relacional: quien lo creó |
| Triager | Clasifica, prioriza, acepta, rechaza, deriva | Tener `issues.issue.triage` en el equipo |
| Assignee | Trabaja el issue; uno solo a la vez | Relacional: asignado |
| Reviewer | Valida el resultado; nunca es el assignee | Relacional, elegido entre quienes tienen `issues.issue.review` |
| Aprobador | Autoriza una solicitud o un cambio antes de hacerlo | Tener `issues.issue.approve` (por regla: rol, jefe, monto) |
| Watcher | Sigue el issue sin actuar | Relacional: se suscribe |
| Sistema | Ejecuta políticas | Actor `system`, con las mismas reglas |
| Regla | Ejecuta una automatización configurada | Actor `rule`, con los permisos de quien la creó |
| Agente | Software que trabaja issues | Miembro de tipo `agent` ([automatizacion-e-ia.md](automatizacion-e-ia.md#agentes)) |

---

## Context map

Solo el seguimiento de issues es núcleo; los demás contextos lo rodean y se pueden posponer,
simplificar o comprar hechos. Un bounded context no exige un microservicio: en un monolito modular
cada contexto es un módulo con sus tablas.

```mermaid
flowchart LR
  ID[Identidad y acceso] -->|conformista| SEG[Seguimiento de issues — núcleo]
  SEG -->|customer / supplier| PLAN[Planificación]
  SEG -->|published language: eventos| NOT[Notificaciones]
  SEG -->|published language: eventos| REP[Reportes y métricas]
  INT[Integraciones Git / CI] -->|anti-corruption layer: comandos| SEG
  SEG -.->|referencia por ID| ARCH[Archivos]
```

| Relación | Patrón | Qué viaja | Regla |
|---|---|---|---|
| Identidad → Seguimiento | Conformista | Miembros, roles, permisos | El núcleo guarda solo IDs de miembros; la identidad es de la plataforma ([plataforma-knowledge](../plataforma-knowledge/identidad-y-tenants.md)) |
| Seguimiento → Planificación | Customer / supplier | IDs de issues y sus cambios de estado | Planificación referencia issues; nunca cambia su estado |
| Seguimiento → Notificaciones, Reportes | Published language | Eventos de dominio versionados | El evento es el contrato; el consumidor no lee el modelo interno |
| Integraciones → Seguimiento | Anti-corruption layer | Commits, PR, despliegues traducidos a comandos | El lenguaje de Git o CI no entra al núcleo sin traducir; un PR fusionado envía un comando, nunca escribe un estado |
| Seguimiento ↔ Archivos | Referencia por ID | IDs de adjuntos | El adjunto hereda los permisos del issue |

**Fuera del alcance de esta base:** registro de horas, facturación de horas y CRM de clientes.

---

## Aggregates y límites transaccionales

Aggregates pequeños, que se referencian por ID y se coordinan por eventos
([patrones.md › 8](patrones.md#8-aggregates-pequeños-lo-que-cruza-aggregates-va-por-eventos)).

| Aggregate | Contiene | Protege | Referencia por ID a |
|---|---|---|---|
| Issue | Clave, título, descripción, tipo, estado y categoría, resolución, prioridad, severidad, assignee, reviewer, criterios de aceptación, campos configurables, fechas derivadas, versión | Transiciones válidas, un assignee, criterios antes de revisión, reviewer distinto del assignee, cierre con resolución | Equipo, proyecto, workflow, miembros |
| Relación | Origen, destino, tipo, motivo, autor, fecha | Sin duplicados, sin autorreferencia, sin ciclos en bloqueos ni en duplicados | Issues |
| Comentario | Autor, cuerpo, menciones, fecha, edición | Solo el autor edita; un issue cerrado acepta comentarios | Issue, miembros |
| Workflow | Versiones con estados (categoría) y transiciones | Un estado inicial, estados terminales, todo alcanzable, cancelar siempre posible; versión publicada inmutable | Equipo |

**Fuera del núcleo, también aggregates:** proyecto, iniciativa, ciclo y equipo (planificación e
identidad), y release (extensión de software). Guardan IDs de issues.

**Read models (no son aggregates):** actividad del issue, bloqueo derivado, backlog, tablero, intervalos
para métricas. Se construyen desde los eventos y se pueden reconstruir.

**Límites transaccionales:**

- Una transacción modifica un solo aggregate y guarda su evento en el outbox
  ([plataforma › eventos](../plataforma-knowledge/eventos-y-operacion.md#outbox-e-inbox)).
- Lo que cruza aggregates es eventualmente consistente: cerrar el último hijo no cierra al padre; una
  política avisa al assignee del padre.
- Excepción: crear una relación lee el grafo para detectar ciclos; se hace en la misma transacción con
  bloqueo sobre los dos issues, en orden fijo para no generar interbloqueos.
- Excepción: rechazar como duplicado crea la relación «duplica» en la misma transacción que la
  transición, porque la resolución sin el original sería inválida.
- La concurrencia se controla con la versión del aggregate (bloqueo optimista).

---

## Invariantes y políticas

**Invariantes:** las protege el aggregate en cada comando; si una falla, no hay cambio ni evento.

1. Un issue solo cambia de estado por una transición declarada en su workflow.
2. A lo sumo un assignee a la vez.
3. No se inicia trabajo sin assignee.
4. En la plantilla de software, no se envía a revisión sin criterios de aceptación, evidencia y reviewer.
5. Quien trabajó el issue no aprueba su propia revisión.
6. Un issue cerrado no acepta cambios, salvo comentarios, archivarlo y reabrirlo.
7. Rechazar, detener, cancelar y reabrir exigen motivo o resolución.
8. Un issue no se bloquea a sí mismo ni forma un ciclo de bloqueos o de duplicados.
9. Un issue padre no se resuelve con éxito si tiene hijos abiertos; hay un solo nivel de sub-issues.
10. Entrar a terminado o cancelado exige resolución de la clase correcta; el éxito pasa por revisión o
    aprobación.

**Políticas:** viven fuera del aggregate, escuchan eventos o el paso del tiempo y actúan con comandos.
El catálogo, sus disparadores y plazos están en [workflow.md › Políticas](workflow.md#políticas).

---

## Casos de uso

Cada caso de uso es un comando: valida permiso y precondiciones, cambia el aggregate y emite un evento.
Los comandos del ciclo de vida están en la [matriz de transiciones](workflow.md#matriz-de-transiciones);
estos son los demás.

| Actor | Caso de uso | Precondiciones | Evento |
|---|---|---|---|
| Reporter | Reportar issue | Título, tipo y equipo; obligatorios del formulario del tipo | `IssueReportado` |
| Triager | Asignar o reasignar | El assignee puede trabajar issues del equipo; no es el reviewer | `IssueAsignado` |
| Miembro | Autoasignarse | Sin assignee; el issue no empezó | `IssueAsignado` |
| Triager | Cambiar prioridad | Motivo si baja la de un issue en curso | `PrioridadCambiada` |
| Assignee o triager | Elegir o cambiar reviewer | El assignee lo elige la primera vez; cambiarlo es del triager | `ReviewerCambiado` |
| Con permiso | Comentar y mencionar | Issue visible; mencionar no da acceso | `ComentarioAgregado` |
| Con permiso | Relacionar issues | Ambos visibles; sin duplicado ni ciclo | `RelacionCreada` / `RelacionEliminada` |
| Cualquiera | Seguir un issue | Issue visible | `WatcherAgregado` |
| Triager | Mover a otro equipo | Triage en el origen y permiso de crear en el destino; el destino usa el tipo | `IssueMovidoDeEquipo` |
| Con permiso | Archivar o restaurar | `issues.issue.delete` | `IssueArchivado` / `IssueRestaurado` |

---

## Eventos de dominio

Hechos pasados que le importan al negocio, en participio. Son la base del historial, de las
notificaciones y de las métricas. El contrato común (identificador, versión, actor, correlación) está
en [plataforma › eventos](../plataforma-knowledge/eventos-y-operacion.md#contrato-de-un-evento).

| Evento | Aggregate | Qué cambia | Quién reacciona |
|---|---|---|---|
| `IssueReportado` | Issue | Nace en el estado inicial | Triager, watchers, SLA |
| `IssueAceptado` | Issue | Backlog → sin iniciar | Assignee, métricas |
| `InformacionSolicitada` / `InformacionAportada` | Issue | Entra y sale de la espera | Reporter / triager; el reloj de SLA se pausa y reanuda |
| `IssueDevueltoATriage` | Issue | Sin iniciar → backlog, con motivo | Assignee |
| `IssueAsignado` | Issue | Nuevo assignee | Assignee anterior y nuevo |
| `PrioridadCambiada` | Issue | Prioridad, con motivo | Assignee; SLA recalcula el objetivo |
| `TrabajoIniciado` / `TrabajoDetenido` | Issue | Entra y sale de «en curso» | Watchers, métricas |
| `EnviadoARevision` | Issue | A revisión, con evidencia | Reviewer |
| `RevisionRechazada` | Issue | Vuelve a en curso, con motivo | Assignee |
| `SolicitudEnviadaAAprobacion` | Issue | Al paso de aprobación | Aprobador |
| `AprobacionOtorgada` / `AprobacionRechazada` | Issue | Sigue a atención, o se cancela con motivo | Reporter, assignee |
| `IssueResuelto` | Issue | Terminado, con resolución de éxito | Reporter, watchers, política de padre, SLA |
| `IssueCancelado` | Issue | Cancelado, con resolución de no éxito | Reporter, ciclo activo |
| `IssueReabierto` | Issue | Vuelve al estado inicial, con justificación | Triager, SLA |
| `IssueMovidoDeEquipo` | Issue | Equipo, clave y estado mapeado | Ambos triagers |
| `RelacionCreada` / `RelacionEliminada` | Relación | Vínculo; si es bloqueo, bloquea o desbloquea | Assignee del bloqueado |
| `ComentarioAgregado` | Comentario | Comentario o mención | Participantes, mencionados con acceso |
| `WatcherAgregado` | Issue | Nuevo seguidor | — |
| `EquipoSumadoAProyecto` | Proyecto (planificación) | Un issue de otro equipo entró al proyecto | Responsable del proyecto, líder del equipo sumado |

Los eventos con motivo lo guardan siempre: es lo que explica el historial seis meses después. Los
despliegues son eventos de la extensión de releases, no del issue.

---

## Permisos del módulo y visibilidad

El modelo general (permisos `módulo.recurso.acción`, roles con alcance, orden de decisión, acceso
indirecto, acceso excepcional) es de la plataforma:
[autorizacion.md](../plataforma-knowledge/autorizacion.md). El módulo registra el alcance
`issues.team` y este catálogo. Qué permiso exige cada transición está en la
[matriz](workflow.md#matriz-de-transiciones).

| Permiso | Qué permite |
|---|---|
| `issues.issue.read` | Ver el issue, su actividad, comentarios y adjuntos |
| `issues.issue.read_own` | Ver solo lo que reportó o sigue (invitados) |
| `issues.issue.create` | Reportar en el equipo |
| `issues.issue.update` / `update_own` | Editar título, descripción, tipo, etiquetas y campos / solo lo que reportó |
| `issues.issue.triage` | Aceptar, rechazar, pedir información, devolver, priorizar, reordenar el backlog |
| `issues.issue.assign` / `assign_self` | Asignar a otros / solo autoasignarse lo que no empezó |
| `issues.issue.work` | Iniciar, detener y entregar lo propio |
| `issues.issue.review` | Ser reviewer y aprobar o rechazar revisiones |
| `issues.issue.approve` | Aprobar o rechazar pasos de aprobación |
| `issues.issue.reopen` / `reopen_own` | Reabrir / solo lo que reportó |
| `issues.issue.cancel` | Cancelar desde cualquier estado no terminal |
| `issues.issue.delete` | Archivar y restaurar |
| `issues.issue.comment`, `attach`, `relate` | Comentar, adjuntar, relacionar |
| `issues.team.manage` | Miembros y roles del equipo, plazos de políticas, vistas del equipo |
| `issues.workflow.manage` | Editar el workflow del equipo (cuando sea configurable) |
| `issues.config.manage` | Equipos y catálogos de la organización |
| `issues.release.approve` | Liberar un release a producción (solo con la extensión) |

Las variantes «_own» expresan «solo lo propio» como permiso aparte, en lugar de una excepción al rol.

**Roles por defecto** (plantillas editables; la organización crea los suyos con el catálogo):

| Permiso | Admin de organización | Líder de equipo | Miembro | Invitado | Agente |
|---|---|---|---|---|---|
| read | Sí | Sí | Sí | Solo lo propio | Sí |
| create | Sí | Sí | Sí | Sí | Sí |
| update | Sí | Sí | Sí | Solo lo propio | Sí |
| triage, assign, cancel, delete, approve | Sí | Sí | No (triage se puede otorgar) | No | No |
| assign_self | Sí | Sí | Sí | No | No |
| work | Sí | Sí | Sí | No | Sí |
| review | Sí | Sí | Sí | No | No |
| reopen | Sí | Sí | Solo lo propio | Solo lo propio | No |
| comment, attach | Sí | Sí | Sí | Sí | Sí |
| relate | Sí | Sí | Sí | No | Sí |
| team.manage, workflow.manage | Sí | Su equipo | No | No | No |
| config.manage | Sí | No | No | No | No |
| release.approve | Sí | Sí | No | No | No |

En equipos chicos es común otorgar `issues.issue.triage` a todos los miembros.

**Visibilidad por equipo.** Un equipo es público (lo ven todos los miembros internos de la
organización) o privado (solo quienes tienen un rol en ese equipo). En un equipo privado no cuentan los
roles de alcance tenant: el admin entra con acceso excepcional. La visibilidad por issue queda fuera
hasta que un caso real la pida.

**Acceso indirecto en este módulo:**

| Canal | Regla |
|---|---|
| Búsqueda y filtros | El filtro de visibilidad va dentro de la consulta, antes de contar y paginar |
| Relaciones | Se muestra que la relación existe; el issue sin acceso aparece como «Issue sin acceso», sin clave ni título |
| Menciones | Mencionar no da acceso; se avisa al autor quién no podrá verlo |
| Notificaciones | El acceso se evalúa al enviar, no al suscribirse |
| Adjuntos | URL prefirmada de vida corta, emitida tras verificar lectura |
| Métricas de un equipo privado | Solo para quien puede leer ese equipo |

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| Domain-Driven Design (Evans) y *Implementing DDD* (Vernon) | Lenguaje ubicuo, context map, aggregates pequeños, consistencia eventual entre aggregates |
| Linear | Modelo conceptual: issue, equipo, ciclo, proyecto, iniciativa |
| Jira | Estados, prioridades y resoluciones como conceptos separados |
| GitHub Issues | Relaciones, motivo de cierre, plantillas por tipo |
| ITIL 4 | Prioridad como impacto × urgencia |

- [Linear: modelo conceptual](https://linear.app/docs/conceptual-model)
- [Atlassian: estados, prioridades y resoluciones](https://support.atlassian.com/jira-cloud-administration/docs/what-are-issue-statuses-priorities-and-resolutions/)
- [GitHub: About Issues](https://docs.github.com/en/issues/tracking-your-work-with-issues/learning-about-issues/about-issues)
