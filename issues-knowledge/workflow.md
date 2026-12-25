# Workflow

Cómo se mueve un issue por su ciclo de vida: transiciones, quién las ejecuta, qué se valida, qué
cambia y qué se dispara. Es la especificación del motor que el backend implementa como servicio de
dominio y que el esquema implementa en `fn_transition`. Quién tiene cada permiso está en
[dominio.md](dominio.md#permisos-del-módulo-y-visibilidad); cómo se ve en pantalla, en
[ux.md](ux.md#transiciones-y-permisos-en-la-interfaz).

## Índice

1. [Definiciones](#definiciones)
2. [Anatomía de una transición](#anatomía-de-una-transición)
3. [Matriz de transiciones (plantilla de software)](#matriz-de-transiciones)
4. [Resoluciones y fechas derivadas](#resoluciones-y-fechas-derivadas)
5. [Reglas del motor](#reglas-del-motor)
6. [Políticas](#políticas)
7. [Casos especiales](#casos-especiales)
8. [Configurabilidad y versionado](#configurabilidad-y-versionado)
9. [Referentes y fuentes](#referentes-y-fuentes)

---

## Definiciones

La anatomía sigue la de Jira, la referencia más difundida de workflows configurables.

| Término | Definición |
|---|---|
| Workflow | Estados y transiciones permitidas; pertenece a un equipo y se versiona |
| Estado | Etapa del issue; nombre configurable y categoría fija |
| Categoría | Significado estable: `backlog`, `unstarted`, `started`, `completed`, `canceled` |
| Transición | Paso permitido de un estado a otro, ejecutado por un comando con nombre propio |
| Condición | Decide si un actor puede ver y ejecutar la transición (permiso, relación con el issue) |
| Validador | Revisa los datos al ejecutar (campo obligatorio, evidencia, motivo) |
| Acción posterior | Cambio sobre el mismo issue, en la misma transacción |
| Paso de revisión o aprobación | Transición marcada `review` o `approval`: la única puerta a una resolución de éxito |
| Política | Reacción asíncrona a un evento o al paso del tiempo |
| Resolución | Cómo terminó el issue; clase `success` o `failure` |

---

## Anatomía de una transición

Cuatro pasos dentro de una transacción; lo que ocurre fuera del issue llega después, por eventos.

```mermaid
sequenceDiagram
  participant C as Comando
  participant M as Motor
  participant I as Issue
  participant O as Outbox
  participant P as Políticas y proyecciones
  C->>M: transición + versión esperada + id de petición
  M->>M: 1. condición (permiso, relación)
  M->>M: 2. validadores (datos)
  M->>I: 3. nuevo estado + acciones posteriores
  M->>O: 4. un evento, misma transacción
  Note over M,O: commit
  O-->>P: después: avisos, métricas, otros aggregates
```

Si la condición o un validador fallan, no hay cambio ni evento. Las acciones posteriores solo tocan
el propio issue; el efecto sobre otro aggregate (el padre, un bloqueado, una notificación) es una
política.

---

## Matriz de transiciones

La plantilla de software tiene 7 estados y 14 transiciones; cualquier movimiento fuera de la tabla
se rechaza (`TRANSITION_NOT_ALLOWED`). La plantilla de solicitudes internas tiene la suya en
[plantillas.md](plantillas.md#solicitudes-internas).

```mermaid
stateDiagram-v2
  [*] --> Triage
  Triage --> EsperandoInfo: T02 pedir información
  EsperandoInfo --> Triage: T03 aportar información
  Triage --> PorHacer: T01 aceptar
  PorHacer --> Triage: T06 devolver
  PorHacer --> EnProgreso: T07 iniciar
  EnProgreso --> PorHacer: T08 detener
  EnProgreso --> EnRevision: T09 enviar a revisión
  EnRevision --> EnProgreso: T10 rechazar revisión
  EnRevision --> Hecho: T11 aprobar revisión
  Triage --> Cancelado: T04 rechazar
  EsperandoInfo --> Cancelado: T05 sin respuesta
  Hecho --> Triage: T12 reabrir
  Cancelado --> Triage: T13 reabrir
  note right of Cancelado: T14 cancelar desde cualquier estado no terminal
```

| # | De → a | Comando | Condición (permiso / relación) | Validadores | Acciones posteriores | Evento |
|---|---|---|---|---|---|---|
| T01 | Triage → Por hacer | `accept` | `triage` | Tipo, prioridad y equipo; campos del formulario del tipo | Ubicar en el backlog por prioridad | `IssueAceptado` |
| T02 | Triage → Esperando info | `request_info` | `triage` | Pregunta como comentario | Inicia el plazo de respuesta | `InformacionSolicitada` |
| T03 | Esperando info → Triage | `provide_info` | `triage`, o ser el reporter | Respuesta como comentario | Detiene el plazo | `InformacionAportada` |
| T04 | Triage → Cancelado | `reject` | `triage` | Resolución de no éxito; si es duplicado, el original | Fecha de resolución | `IssueCancelado` |
| T05 | Esperando info → Cancelado | `close_no_response` | `triage`, o el sistema por política | — | Resolución `obsolete` | `IssueCancelado` |
| T06 | Por hacer → Triage | `return_to_triage` | `triage` | Motivo | — | `IssueDevueltoATriage` |
| T07 | Por hacer → En progreso | `start` | `work` y ser assignee, o no haber assignee | Assignee al terminar | Autoasignar si no hay; fecha de inicio la primera vez | `TrabajoIniciado` |
| T08 | En progreso → Por hacer | `stop` | `work` y ser assignee, o `triage` | Motivo | — | `TrabajoDetenido` |
| T09 | En progreso → En revisión | `submit_review` | `work` y ser assignee | Criterios de aceptación; evidencia; reviewer | — | `EnviadoARevision` |
| T10 | En revisión → En progreso | `reject_review` | `review` y ser el reviewer | Motivo | Suma un rechazo | `RevisionRechazada` |
| T11 | En revisión → Hecho | `approve_review` (paso de revisión) | `review` y ser el reviewer, distinto del assignee | Resolución de éxito del tipo; sin hijos abiertos | Fecha de resolución | `IssueResuelto` |
| T12 | Hecho → Triage | `reopen` | `reopen`, o `reopen_own` y ser el reporter | Justificación | Limpia resolución y su fecha; suma una reapertura | `IssueReabierto` |
| T13 | Cancelado → Triage | `reopen` | Igual que T12 | Justificación | Igual que T12 | `IssueReabierto` |
| T14 | No terminal → Cancelado | `cancel` | `cancel` | Motivo y resolución de no éxito | Fecha de resolución | `IssueCancelado` |

No hay atajos. Si la interfaz ofrece «aceptar e iniciar», ejecuta T01 y T07 como dos comandos, cada
uno con sus reglas y su evento.

---

## Resoluciones y fechas derivadas

Dos clases, como el motivo de cierre de GitHub (completado / no planificado): las métricas cuentan
como hecho solo lo que se hizo.

| Resolución | Clase | Se usa en |
|---|---|---|
| Completado | Éxito | T11; tipos de trabajo nuevo |
| Corregido | Éxito | T11; solo bugs e incidentes |
| Duplicado | No éxito | T04, T14; exige el original y crea la relación «duplica» |
| No se hará | No éxito | T04, T14 |
| No reproducible | No éxito | T04, T14; solo bugs e incidentes |
| Obsoleto | No éxito | T05, T14; ya no aplica o nadie respondió |

Las resoluciones de éxito solo se alcanzan por un paso de revisión o aprobación
(`SUCCESS_REQUIRES_VALIDATION`). El catálogo es configurable; toda resolución nueva declara su clase
y, si aplica, los tipos que la admiten.

**Fechas derivadas.** Las fija el motor según la categoría, nunca el usuario.

| Fecha | Se fija cuando | Al reabrir |
|---|---|---|
| Creación | Nace el issue | Se conserva |
| Inicio | Entra por primera vez a `started` | Se conserva: el cycle time incluye el retrabajo |
| Resolución | Entra a `completed` o `canceled` | Se limpia y se vuelve a fijar |
| Última transición | Cualquier transición | Se actualiza |

---

## Reglas del motor

El motor es el mismo para todos los equipos; cambia solo la configuración.

**Invariantes del motor:**

1. El estado solo cambia por un comando de transición; ninguna edición genérica lo toca
   (`ISSUE_STATE_REQUIRES_TRANSITION`).
2. Solo se ejecutan transiciones declaradas en la versión del workflow del issue.
3. Ninguna transición va de un estado a sí mismo.
4. Entrar a terminado o cancelado exige resolución de la clase correcta; salir la limpia.
5. Todo comando lleva la versión esperada; si no coincide, conflicto (`ISSUE_VERSION_CONFLICT`).
6. Un comando repetido con el mismo identificador de petición no se aplica dos veces.
7. Las acciones posteriores solo modifican el issue que transiciona.
8. Cada transición exitosa emite exactamente un evento, en el outbox de la misma transacción.

**Invariantes de todo workflow válido** (se verifican al publicar, `WORKFLOW_INVALID`):

1. Un solo estado inicial, de categoría `backlog`.
2. Al menos un estado `completed` y uno `canceled`.
3. Todo estado es alcanzable desde el inicial y tiene camino a un terminal.
4. Desde cualquier estado no terminal se puede cancelar.
5. Toda transición a `completed` con resolución de éxito es un paso de revisión o aprobación.

**Catálogo del motor** (lo que una transición puede declarar; nada fuera de él):

| Tipo | Códigos |
|---|---|
| Condiciones | `permission`, `relation` (`reporter`, `assignee`, `assignee_or_unassigned`, `reviewer`), `allow_system` |
| Validadores | `classified`, `template_fields`, `comment`, `reason`, `resolution`, `assignee`, `acceptance_criteria`, `evidence`, `reviewer`, `no_open_children` |
| Acciones | `self_assign`, `set_resolution`, `increment_review_rejections`, `increment_reopens`, `rank_in_priority_group` |

---

## Políticas

Reaccionan a eventos o al paso del tiempo, fuera de la transacción original. Si cambian un estado,
emiten un comando con actor `system` que pasa por las mismas condiciones y validadores.

| Política | Disparador | Efecto | Configurable |
|---|---|---|---|
| Respuesta del reporter | Comentario del reporter en espera de información | Ejecuta T03 | Activable por equipo |
| Plazo de información | 14 días en espera, aviso 3 días antes | Ejecuta T05 | Plazo por equipo |
| Desbloqueo | Se cierra el último bloqueante | Aviso al assignee del bloqueado | No |
| Hijos terminados | El último sub-issue termina | Aviso al assignee del padre; no lo cierra | No |
| Cancelado sale del ciclo | `IssueCancelado` en un ciclo activo | Planificación lo retira | No |
| Reapertura | `IssueReabierto` | Aviso al triager | No |
| Trabajo envejecido | 14 días en `started` sin actividad | Aviso al assignee y luego al líder | Plazo por equipo |
| Revisión pendiente | 3 días en revisión | Recordatorio al reviewer | Plazo por equipo |

Ninguna política cierra con éxito. Todas son idempotentes. Los plazos por defecto se alinean a un
ciclo de dos semanas y se ajustan con datos reales.

---

## Casos especiales

No son transiciones nuevas: se resuelven con las reglas anteriores.

| Caso | Regla |
|---|---|
| Reasignar en curso | No cambia el estado; el nuevo assignee no puede ser el reviewer |
| Cambiar el reviewer | Solo el triager; el nuevo tampoco puede ser el assignee |
| Cambiar el tipo | En estados no terminales; los campos nuevos se exigen en la siguiente transición |
| Mover a otro equipo | Toma el workflow del destino; el estado se mapea por categoría; si no hay equivalente y estaba en curso, vuelve a triage. La clave vieja redirige |
| Duplicado detectado tarde | T14 con resolución «duplicado» y el original; los watchers pasan al original por política |
| Reabrir algo que ya salió en un release | Se reabre normal; la corrección viaja en otro release; el anterior no cambia |
| Padre con hijos abiertos | Avanza hasta revisión; T11 lo rechaza (`OPEN_CHILDREN`) |
| Bloqueado al enviar a revisión | Se permite: el bloqueo avisa, no impide; impedirlo es un validador opcional |
| Assignee desactivado | El issue no cambia; una política avisa al triager |

---

## Configurabilidad y versionado

Desde el inicio el motor lee el workflow como datos: habilitar la edición por equipo es abrir una
pantalla de administración, no reescribir el motor.

| Elemento | Qué podrá hacer el equipo | Límite |
|---|---|---|
| Estados | Renombrar, agregar, retirar | Siempre con categoría; respetar las invariantes |
| Transiciones | Agregar o quitar | Cancelar siempre disponible |
| Condiciones, validadores, acciones | Elegir del catálogo | Sin código ni scripts |
| Políticas | Activar, desactivar, ajustar plazos | Las del producto; nuevas las agrega el producto |

**Versionado.** Cada cambio publicado crea una versión nueva; las anteriores no se editan
(`WORKFLOW_VERSION_IMMUTABLE`). Retirar estados exige mapear cada uno a un estado existente; los
issues afectados se migran en lote, con un evento por issue.

---

## Referentes y fuentes

| Referente | Qué se toma | Qué no |
|---|---|---|
| Jira | Anatomía de transición; migración de estados al cambiar de workflow | Scripts libres; workflow distinto por tipo |
| Linear | Workflow por equipo; categorías fijas | Transiciones libres |
| GitHub Issues | Motivo de cierre con dos clases; plazos de la acción stale | Ciclo de vida solo abierto/cerrado |
| Statecharts (Harel, 1987) | Estados, guardas y acciones como modelo formal | Estados anidados y paralelos |

- [Atlassian: workflows avanzados](https://support.atlassian.com/jira-cloud-administration/docs/configure-advanced-issue-workflows/)
- [Linear: configurar workflows](https://linear.app/docs/configuring-workflows)
- [GitHub REST API: issues y state_reason](https://docs.github.com/en/rest/issues/issues)
- [GitHub: acción stale](https://github.com/actions/stale)
