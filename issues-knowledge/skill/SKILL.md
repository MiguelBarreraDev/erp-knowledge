---
name: issues
description: Conocimiento de gestión de trabajo e issues (núcleo genérico, workflow como datos, plantillas por área, triage, relaciones, permisos del módulo, SLA, planificación, métricas de flujo, automatización e IA) desde la base issues-knowledge, con su esquema PostgreSQL de referencia. Usar al diseñar, revisar o explicar un issue tracker, una mesa de ayuda o solicitudes internas, workflows con estados y transiciones, ciclos o métricas de flujo.
---

# Gestión de issues

La fuente de verdad es la base de conocimiento `issues-knowledge` (por defecto en
`~/dev/knowledge/erp-knowledge/issues-knowledge`). Antes de responder o diseñar, lee solo el archivo que el tema necesita:

| Tema | Archivo |
|---|---|
| Ubicar una capa, menús, equivalencias con Jira/Linear/GitHub/ServiceNow, orden de construcción, fases | `mapa.md` |
| Revisar un diseño o un requerimiento | `patrones.md` y `casos-borde.md` |
| Aggregates, invariantes, casos de uso, eventos, context map, permisos y roles del módulo, visibilidad | `dominio.md` |
| Arquetipos, núcleo y plantillas, software y solicitudes internas, convivencia con otros módulos | `plantillas.md` |
| Transiciones, condiciones, validadores, resoluciones, fechas derivadas, políticas, versionado | `workflow.md` |
| Backlog, ciclos, proyectos, hitos, iniciativas, releases, estimación | `planificacion.md` |
| Lead time, cycle time, throughput, SLA, cadencias, paneles | `metricas-y-sla.md` |
| Reglas, IA, agentes, riesgos y evaluación | `automatizacion-e-ia.md` |
| Pantallas, detalle, triage, transiciones en la interfaz, accesibilidad | `ux.md` |
| Tablas, funciones, garantías y pruebas | `schema/README.md` y `schema/issues_schema.sql` |
| Un término o su equivalente en otro producto | `glosario.md` |
| Identidad, tenants, roles con alcance, invitaciones, outbox, audit log | Base hermana `plataforma-knowledge` (skill `plataforma`) |

## Reglas

1. **Revisa contra los patrones.** Si un diseño rompe uno de `patrones.md` (por ejemplo, deja editar
   el estado como un campo, guarda «bloqueado» como estado, permite que alguien apruebe su propio
   trabajo o mete un dominio en el núcleo), señálalo con el número del patrón y el riesgo concreto.
2. **Workflow como datos.** Un cambio de proceso se expresa como estados, transiciones y elementos del
   catálogo, no como código; si el catálogo no alcanza, dilo y propone el elemento nuevo.
3. **Separa lo genérico de lo del proyecto.** Esta base no guarda datos de clientes ni decisiones de un
   producto concreto (su alcance, su segunda plantilla, sus fechas); esas viven en el repo del producto.
4. **Comprueba con el esquema.** Si afirmas cómo se comporta una regla, verifícala con
   `schema/pruebas/` o agrega la prueba.
5. **Mantén la base.** Si aparece conocimiento nuevo y genérico, propón en qué archivo agregarlo, sin
   duplicar lo que ya existe. Lo pendiente está en `mapa.md › Por profundizar` y en
   `schema/README.md › Lo que el esquema todavía no tiene`.
6. **Bases hermanas:** plataforma en `plataforma-knowledge` (skill `plataforma`); RRHH y nómina en
   `hr-knowledge` (skill `hcm-nomina`); logística en `logistica-knowledge` (skill `logistica`); punto
   de venta en `pos-knowledge` (skill `pos`).
