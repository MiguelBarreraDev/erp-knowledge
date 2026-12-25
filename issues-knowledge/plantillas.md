# Núcleo y plantillas

Cómo un mismo núcleo sirve a cualquier área: arquetipos de trabajo, qué trae una plantilla, las dos
plantillas de referencia y cómo convive el módulo con el resto del ERP.

## Índice

1. [Arquetipos de trabajo](#arquetipos-de-trabajo)
2. [Núcleo genérico y plantillas](#núcleo-genérico-y-plantillas)
3. [Qué trae una plantilla](#qué-trae-una-plantilla)
4. [Software (trabajo planificado)](#software-trabajo-planificado)
5. [Solicitudes internas](#solicitudes-internas)
6. [Capacidades que exige ser general](#capacidades-que-exige-ser-general)
7. [Convivencia con los módulos del ERP](#convivencia-con-los-módulos-del-erp)
8. [Referentes y fuentes](#referentes-y-fuentes)

---

## Arquetipos de trabajo

Los segmentos varían mucho (software, mesa de ayuda, RRHH, operaciones, finanzas, legal, negocio),
pero su trabajo cae en cuatro formas de flujo. ITIL ya distingue tres (incidente, solicitud,
cambio) y la distinción sirve fuera de TI.

| Arquetipo | Qué es | Flujo de referencia | Ejemplos |
|---|---|---|---|
| Trabajo planificado | Algo que se decide hacer | Triage → por hacer → en progreso → revisión → hecho | Feature, campaña, tarea de proyecto |
| Solicitud | Alguien pide algo predefinido | Recibida → aprobación (si aplica) → en atención → atendida | Acceso a un sistema, certificado laboral |
| Incidente | Algo que funcionaba dejó de funcionar | Reportado → diagnóstico → resolución → resuelto → confirmado | Falla de sistema, máquina detenida |
| Cambio | Modificar algo con riesgo, con aprobación previa | Propuesto → evaluado → aprobado → implementado → verificado | Cambio de proveedor, despliegue |

Los cuatro comparten las categorías de estado del núcleo; por eso las métricas y las reglas generales
funcionan igual aunque los nombres cambien.

---

## Núcleo genérico y plantillas

El patrón de Atlassian (Software, Work Management, Service Management sobre la misma plataforma) y de
ServiceNow.

```mermaid
flowchart TB
  subgraph N[Núcleo — no conoce ningún dominio]
    direction LR
    n1[issue · tipos · workflow con categorías · resoluciones con clase]
    n2[triage · relaciones · permisos · políticas y SLA · aprobaciones]
    n3[campos configurables · proyectos · ciclos · métricas · historial]
  end
  S[Software: planificado · revisión · releases · Git] --> N
  R[Solicitudes internas: solicitud · aprobación · formularios] --> N
  M[Mesa de ayuda: incidente · SLA y colas · portal] -.-> N
  O[Operaciones: incidente · trabajo recurrente · activos] -.-> N
```

**Reglas:**

1. El núcleo nunca nombra un dominio: no hay «bug», «PR» ni «vacaciones» en su código, solo en
   plantillas.
2. Una plantilla configura el núcleo con su catálogo; no agrega reglas que el motor no tenga.
3. Las extensiones (releases, Git y CI/CD, portal, activos) son módulos opcionales conectados por
   eventos.
4. Cada equipo nace de una plantilla y la puede ajustar dentro de los límites de configurabilidad. El
   equipo recibe una copia: cambiar la plantilla después no cambia equipos existentes.
5. Un issue pasa de un equipo a otro aunque usen plantillas distintas: el estado se mapea por
   categoría.

---

## Qué trae una plantilla

| Elemento | Ejemplo |
|---|---|
| Arquetipo | `planned`, `request` |
| Tipos de issue, con campos y formulario (JSON Schema) | `access_request` exige `system` |
| Workflow de su arquetipo | Estados con categoría, transiciones con condiciones, validadores y acciones |
| Catálogo de resoluciones, con clase | `fulfilled` (éxito), `rejected` (no éxito) |
| Políticas y SLA por defecto | Plazo de información, revisión pendiente |
| Escala de estimación | Fibonacci, tallas o ninguna |
| Vocabulario | «solicitud», «agente», «mesa» en lugar de issue, assignee, equipo |
| Extensiones que activa | `releases`, `git` |

En el esquema, la plantilla es una fila de `template` con su definición en JSON;
`fn_apply_template` la copia al equipo y publica la primera versión del workflow.

---

## Software (trabajo planificado)

| Aspecto | Valor |
|---|---|
| Tipos | Bug (con severidad, entorno y pasos), feature, tarea, mejora |
| Estados | Triage, Esperando info (backlog) · Por hacer (unstarted) · En progreso, En revisión (started) · Hecho (completed) · Cancelado (canceled) |
| Transiciones | T01–T14, en la [matriz](workflow.md#matriz-de-transiciones) |
| Paso de validación | Revisión: el reviewer, distinto del assignee, aprueba con resolución de éxito |
| Resoluciones | Completado, Corregido (bugs e incidentes), Duplicado, No se hará, No reproducible, Obsoleto |
| Estimación | Fibonacci, activable por equipo |
| Extensiones | Releases y Git/CI |

Reglas propias de esta plantilla, no del núcleo: revisión obligatoria para todos los tipos, evidencia
(PR, rama o nota) para enviar a revisión, la resolución «Corregido» y los releases.

---

## Solicitudes internas

Para un área de servicio interno (RRHH, TI interna, administración). Prueba que el núcleo sirve a un
arquetipo distinto sin código propio.

| Aspecto | Valor |
|---|---|
| Vocabulario | solicitud, agente, mesa |
| Tipos | Acceso a un sistema (exige `system`), Constancia o certificado (exige `purpose`: banco, visa, otro) |
| Estados | Recibida, Esperando info (backlog) · En aprobación (unstarted) · En atención (started) · Atendida (completed) · Cancelada (canceled) |
| Paso de validación | Aprobación: quien tiene `issues.issue.approve` autoriza antes de atender |
| Resoluciones | Atendida (éxito), Rechazada, Duplicado, Obsoleto, No se hará |
| Estimación | Ninguna |

| # | De → a | Comando | Condición | Validadores | Acciones | Evento |
|---|---|---|---|---|---|---|
| R01 | Recibida → En aprobación | `send_to_approval` | `triage` | Clasificada; campos del formulario | — | `SolicitudEnviadaAAprobacion` |
| R02 | Recibida → Esperando info | `request_info` | `triage` | Comentario | — | `InformacionSolicitada` |
| R03 | Esperando info → Recibida | `provide_info` | `triage` o reporter | Comentario | — | `InformacionAportada` |
| R04 | En aprobación → En atención | `approve` (paso de aprobación) | `approve` | — | — | `AprobacionOtorgada` |
| R05 | En aprobación → Cancelada | `reject_approval` (paso de aprobación) | `approve` | Motivo | Resolución `rejected` | `AprobacionRechazada` |
| R06 | En atención → Atendida | `fulfill` | `work` y assignee o sin assignee | Assignee | Autoasignar; resolución `fulfilled` | `IssueResuelto` |
| R07 | No terminal → Cancelada | `cancel` | `cancel` | Motivo y resolución | — | `IssueCancelado` |
| R08 | Atendida → Recibida | `reopen` | `reopen`, o `reopen_own` y reporter | Justificación | Suma una reapertura | `IssueReabierto` |
| R09 | Cancelada → Recibida | `reopen` | Igual que R08 | Justificación | Igual que R08 | `IssueReabierto` |

R06 llega a éxito sin revisión porque la aprobación (R04) ya fue el paso de validación del recorrido;
el motor lo verifica en la tabla `approval`. A diferencia de la revisión, el aprobador sí puede ser
quien luego atiende.

---

## Capacidades que exige ser general

Sin estas cinco, el producto solo sirve a equipos de software; por eso son núcleo desde el inicio.

| Capacidad | Cómo encaja |
|---|---|
| Aprobaciones | Paso de workflow distinto de la revisión; aprobador por regla (rol, jefe, monto); resultado registrado |
| SLA | Reloj por tipo y prioridad, pausa en estados de espera, aviso antes de vencer ([metricas-y-sla.md](metricas-y-sla.md#sla)) |
| Campos configurables | Por tipo, definidos en la plantilla, validados con un subconjunto de JSON Schema |
| Formularios de solicitud | Vista de creación por tipo que llena campos y elige equipo |
| Vocabulario | Etiquetas de interfaz por plantilla; el modelo no cambia |

**Extensiones opcionales:** releases y Git/CI (software), portal para externos (mesa de ayuda, RRHH),
activos y ubicación (operaciones), trabajo recurrente (operaciones, finanzas).

---

## Convivencia con los módulos del ERP

Cuando una transacción ya tiene su módulo con sus reglas (vacaciones con saldos y efecto en planilla,
compras con su flujo contable, un ajuste de inventario), el módulo de issues **no la duplica**. Cubre
el trabajo que no tiene módulo propio: consultas, errores detectados, tareas sueltas, pedidos que no
encajan en un formulario.

| Situación | Dónde vive |
|---|---|
| Un empleado pide vacaciones | En RRHH ([hr-knowledge](../hr-knowledge/tiempo-y-ausencias.md)); no es un issue |
| Un empleado reporta un error en su boleta | Issue del equipo de nómina; si hay que corregir, la corrección se hace en nómina |
| La nómina detecta una inconsistencia que requiere a una persona | El módulo de nómina crea un issue por comando, con referencia al recurso de origen |
| Una diferencia de inventario sin explicar | El ajuste vive en logística ([logistica-knowledge](../logistica-knowledge/README.md)); la investigación puede ser un issue |
| Un faltante de caja | El cierre vive en POS ([pos-knowledge](../pos-knowledge/README.md)); el seguimiento puede ser un issue |

Un módulo crea issues con los mismos comandos que una persona, como actor `system` o con un agente,
y guarda solo el ID del issue; el issue guarda una referencia al recurso de origen como campo
configurable, no como FK.

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| Atlassian | Plataforma común con productos por tipo de equipo; portal y SLA en mesas de ayuda |
| ServiceNow | Un motor de solicitudes aplicado a TI, RRHH, legal e instalaciones |
| ITIL 4 | Incidente, solicitud de servicio y cambio; SLA |
| Monday.com, Asana | Vocabulario y vistas para equipos que no son de software |

- [Atlassian: Jira Service Management](https://www.atlassian.com/software/jira/service-management)
- [Atlassian: Jira Work Management](https://www.atlassian.com/software/jira/work-management)
- [ServiceNow: HR Service Delivery](https://www.servicenow.com/products/hr-service-delivery.html)
