# Casos borde

Checklist para revisar un diseño, un requerimiento o una implementación de gestión de issues. Si un
caso no tiene respuesta, el diseño está incompleto. El porqué de cada tratamiento está en el archivo
enlazado y en [patrones.md](patrones.md). Los marcados con ✔ los prueba
[schema/pruebas/](schema/README.md#cargarlo-y-probarlo).

## Ciclo de vida

| Situación | Tratamiento esperado |
|---|---|
| ✔ Mover a un estado sin transición declarada (Triage → En progreso) | Rechazado (`TRANSITION_NOT_ALLOWED`); «aceptar e iniciar» son dos comandos |
| ✔ Cambiar el estado editando el campo | Rechazado (`ISSUE_STATE_REQUIRES_TRANSITION`) |
| ✔ Dos personas transicionan el mismo issue a la vez | La segunda falla por versión (`ISSUE_VERSION_CONFLICT`) y ve el cambio del otro |
| ✔ El mismo comando llega dos veces (reintento de red) | Se aplica una vez; un solo evento |
| ✔ Aceptar sin tipo, prioridad o equipo | Rechazado (`CLASSIFICATION_REQUIRED`) |
| ✔ Crear sin un campo obligatorio del formulario del tipo | Rechazado (`CUSTOM_FIELD_INVALID`) |
| ✔ Enviar a revisión sin criterios, evidencia o reviewer | Rechazado con el código del que falta |
| ✔ El reviewer es el assignee | Rechazado (`REVIEWER_IS_ASSIGNEE`); también al reasignar en revisión |
| ✔ Un agente como reviewer | Rechazado (`REVIEWER_MUST_BE_PERSON`) |
| ✔ Reviewer sin permiso de revisión en el equipo | Rechazado (`REVIEWER_WITHOUT_PERMISSION`) |
| ✔ Aprobar la revisión sin ser el reviewer | Rechazado (`TRANSITION_FORBIDDEN`) |
| ✔ Rechazar una revisión sin motivo | Rechazado (`REASON_REQUIRED`); el motivo queda en el historial |
| ✔ Cerrar con una resolución de no éxito en un paso de éxito | Rechazado (`RESOLUTION_CLASS_MISMATCH`) |
| ✔ «Corregido» en una feature | Rechazado (`RESOLUTION_NOT_FOR_TYPE`) |
| ✔ Rechazar como duplicado sin decir el original | Rechazado (`DUPLICATE_OF_REQUIRED`); con original, crea la relación «duplica» en la misma transacción |
| ✔ Editar un issue cerrado | Rechazado (`ISSUE_CLOSED_IMMUTABLE`); comentar sí se puede |
| ✔ Reabrir sin justificación, o sin permiso de reabrir | Rechazado (`REASON_REQUIRED`, `TRANSITION_FORBIDDEN`) |
| ✔ Reabrir un issue terminado | Vuelve al estado inicial; limpia resolución y fecha de resolución; conserva fecha de inicio; suma una reapertura |
| ✔ Padre con hijos abiertos llega a la aprobación | Rechazado (`OPEN_CHILDREN`); avanza hasta revisión |
| ✔ Sub-issue de un sub-issue | Rechazado (`PARENT_DEPTH_EXCEEDED`) |
| ✔ Una política intenta aceptar un issue | Rechazado (`TRANSITION_FORBIDDEN`): el sistema solo ejecuta transiciones que lo permiten |
| ✔ Nadie responde en Esperando info | La política cierra como «obsoleto», con actor `system` |
| Bloqueado al enviar a revisión | Se permite: el bloqueo avisa, no impide |
| Assignee desactivado | El issue no cambia; una política avisa al triager |
| ✔ Cambiar el tipo a uno que exige campos nuevos | Se permite; la siguiente transición los pide (`TEMPLATE_FIELDS_REQUIRED`) |

## Plantillas y workflows

| Situación | Tratamiento esperado |
|---|---|
| ✔ Severidad en un tipo que no la usa | Rechazado (`SEVERITY_NOT_APPLICABLE`) |
| ✔ Solicitud sin el dato obligatorio de su formulario | Rechazado (`CUSTOM_FIELD_INVALID`) |
| ✔ Solicitud atendida tras aprobación | Llega a éxito sin revisión; queda quién aprobó |
| ✔ Editar una versión publicada del workflow | Rechazado (`WORKFLOW_VERSION_IMMUTABLE`) |
| ✔ Publicar un workflow sin estado inicial, sin terminales o con estados inalcanzables | Rechazado (`WORKFLOW_INVALID`) con el motivo |
| ✔ Mover un issue a un equipo que no tiene su tipo | Rechazado (`TYPE_NOT_IN_TEAM`) |
| ✔ Mover un issue a otro equipo | Toma el workflow del destino, estado mapeado por categoría, clave nueva; la clave vieja redirige |
| Retirar un estado con issues en él | Exige mapeo a un estado existente; migración en lote con un evento por issue |
| Cambiar la plantilla después de crear equipos | No afecta a los equipos existentes: tienen su copia |
| Un módulo del ERP crea un issue | Usa el mismo comando, como actor `system` o agente; guarda solo el ID |

## Relaciones

| Situación | Tratamiento esperado |
|---|---|
| ✔ Un issue se bloquea a sí mismo | Rechazado (`RELATION_SELF`) |
| ✔ La misma relación dos veces, o la inversa de una simétrica | Rechazado (`RELATION_DUPLICATE`) |
| ✔ A bloquea a B, B bloquea a C, C bloquea a A | Rechazado (`RELATION_CYCLE`) |
| ✔ El bloqueante se cancela | El bloqueado deja de estar bloqueado; aviso al assignee |
| ✔ Una relación hacia un issue que no puedo ver | Se ve que existe, como «Issue sin acceso», sin clave ni título |
| Borrar una relación | Se registra el evento; el historial conserva que existió |

## Acceso

| Situación | Tratamiento esperado |
|---|---|
| ✔ Abrir un issue de un equipo privado sin rol en él | 404 (`ISSUE_NOT_FOUND`), también para el admin de organización |
| ✔ El admin necesita entrar a un equipo privado | Acceso excepcional con motivo y vencimiento; queda en el audit log |
| ✔ La búsqueda incluye issues de equipos privados | El filtro de acceso va dentro de la consulta; los conteos no los delatan |
| ✔ Mencionar a alguien que no puede ver el issue | No se le da acceso; se avisa al autor quién no lo verá |
| ✔ Un invitado busca o abre issues | Solo ve los suyos; los demás no aparecen |
| ✔ Asignar a alguien de otro equipo | Rechazado (`ASSIGNEE_NOT_IN_TEAM`) |
| ✔ Liberar un release sin permiso o con issues no terminados | Rechazado (`RELEASE_APPROVAL_DENIED`, `RELEASE_ISSUE_NOT_DONE`) |
| ✔ Modificar un release liberado | Rechazado (`RELEASE_IMMUTABLE`) |
| Notificación de un issue al que perdí acceso | Se evalúa el acceso al enviar; no llega |
| Adjunto compartido por enlace | URL prefirmada de vida corta, emitida tras verificar lectura |
| Una regla o agente intenta algo que su dueño no puede | Rechazado por permisos; queda en el registro de ejecuciones |

## Planificación

| Situación | Tratamiento esperado |
|---|---|
| ✔ Dos ciclos activos en un equipo | Imposible (índice único) |
| ✔ Un issue en dos ciclos abiertos | Rechazado (`CYCLE_ISSUE_ALREADY_PLANNED`) |
| ✔ Agregar a un ciclo cerrado o de otro equipo | Rechazado (`CYCLE_CLOSED`, `CYCLE_TEAM_MISMATCH`) |
| ✔ Cerrar el ciclo con issues sin terminar | Pasan al siguiente marcados como arrastrados; ningún estado cambia |
| ✔ Agregar un issue después de iniciar | Cuenta como alcance agregado, no como compromiso |
| ✔ Hito de otro proyecto | Rechazado (`MILESTONE_PROJECT_MISMATCH`) |
| ✔ Un P0 aceptado con cien P3 en el backlog | Entra al final de su grupo de prioridad, no al final |
| Completar un proyecto con issues abiertos | Se decide qué pasa con ellos; no se cierran solos |
| Revertir un release | No reabre issues; avisa y el triager decide |

## Métricas

| Situación | Tratamiento esperado |
|---|---|
| ✔ Lead time y cycle time de un issue | Calculados por intervalos de categoría; lead ≥ cycle |
| Issue reabierto | El cycle time incluye el retrabajo (la fecha de inicio se conserva) |
| Cambio de workflow con histórico | Los intervalos guardan la categoría: el histórico no se rompe |
| Issue cancelado | No cuenta en throughput ni en lead time; se cuenta aparte |
| SLA de un issue que espera información | Reloj pausado mientras espera |
| Cambio de prioridad con SLA corriendo | Objetivo recalculado desde la creación, registrado |

## Contenedores

| Situación | Tratamiento esperado |
|---|---|
| ✔ Crear un proyecto sin equipo | Rechazado (`PROJECT_TEAM_REQUIRED`): se declara al menos uno al crearlo |
| ✔ Quitar el único equipo de un proyecto | Rechazado (`PROJECT_TEAM_REQUIRED`) |
| ✔ Agregar a un proyecto un issue de un equipo que no participa | El equipo se suma al proyecto, con aviso; el issue no cambia de equipo |
| ✔ Proyecto de un equipo privado | Solo lo ve quien puede ver alguno de sus equipos |
| Un «proyecto» que nunca termina | Es un equipo mal nombrado: se convierte en equipo |
| Dos contenedores en una tabla, distinguidos por una categoría que oculta campos | Se separan en entidades con funciones propias |
| Una iniciativa con un solo proyecto | No se crea: es un nivel vacío |
| Una parte del proyecto necesita responsable, fecha y salud propios | Pasa a ser otro proyecto; el original, iniciativa |
| Falla reportada en un producto cuya causa está en un servicio compartido | Issue en el equipo del servicio con relación «causa»; el original queda bloqueado por él, en su equipo |
