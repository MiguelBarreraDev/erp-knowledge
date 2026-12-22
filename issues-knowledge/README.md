# issues-knowledge

Base de conocimiento para entender, diseñar y construir la gestión de trabajo e issues de un ERP
multitenant: un núcleo genérico (issue, workflow, triage, relaciones, permisos, SLA, planificación,
métricas) más plantillas que lo configuran para cada área (software, mesa de ayuda, RRHH,
operaciones). Es independiente de cualquier producto o cliente: vale para cualquier software
empresarial que quiera competir con Jira, Linear, GitHub Issues, ServiceNow o YouTrack.

Es hermana de [hr-knowledge](../hr-knowledge/README.md), [logistica-knowledge](../logistica-knowledge/README.md)
y [pos-knowledge](../pos-knowledge/README.md), y sigue sus mismas reglas. Lo transversal a todo el ERP
(identidad, tenants, autorización, eventos) está en [plataforma-knowledge](../plataforma-knowledge/README.md).

## Qué hay

| Archivo | Para qué sirve | Léelo cuando… |
|---|---|---|
| [mapa.md](mapa.md) | Capas en orden de dependencia, menús, equivalencias con el mercado, orden de construcción, MVP y fases | Empiezas, o necesitas ubicar algo en el todo |
| [patrones.md](patrones.md) | Diecinueve decisiones de diseño reutilizables y su porqué | Tomas una decisión de arquitectura o revisas un diseño |
| [dominio.md](dominio.md) | Aggregates, invariantes y políticas, casos de uso, eventos, context map, permisos del módulo | Diseñas el modelo, un comando o un evento |
| [plantillas.md](plantillas.md) | Núcleo genérico, los cuatro arquetipos, qué trae una plantilla, convivencia con otros módulos | Abres el producto a un área nueva |
| [workflow.md](workflow.md) | Anatomía de transición, matriz T01–T14, resoluciones, fechas derivadas, reglas del motor, políticas, casos especiales, versionado | Tocas estados, transiciones o automatismos del ciclo de vida |
| [planificacion.md](planificacion.md) | Backlog y orden, ciclos, proyectos, hitos, iniciativas, releases, estimación | Organizas el trabajo en el tiempo o por resultado |
| [metricas-y-sla.md](metricas-y-sla.md) | Definición exacta de cada métrica, SLA, cadencias, paneles por rol, uso responsable | Mides el flujo o comprometes plazos |
| [automatizacion-e-ia.md](automatizacion-e-ia.md) | Niveles de automatización, reglas, casos de IA, agentes, riesgos, evaluación | Automatizas o agregas IA |
| [ux.md](ux.md) | Navegación, pantallas, detalle, crear y triage, transiciones en la interfaz, estados de la interfaz, accesibilidad | Diseñas pantallas |
| [casos-borde.md](casos-borde.md) | Checklist de situaciones difíciles y cómo se tratan | Revisas un diseño o un spec |
| [schema/](schema/README.md) | El esquema PostgreSQL de referencia (`issues_schema.sql`), su diagrama entidad-relación y sus pruebas | Necesitas el modelo de datos concreto |
| [glosario.md](glosario.md) | Términos y su equivalente en Jira, Linear, GitHub y ServiceNow | Una palabra no te queda clara |
| [skill/SKILL.md](skill/SKILL.md) | Instrucciones para que un agente use esta base | Configuras Claude, Cursor u otro agente |

## Reglas para que crezca sin desordenarse

1. **Un dato vive en un solo archivo.** Si algo ya está escrito, se enlaza; no se copia.
2. **Cada recomendación tiene fuente.** Estándar (ITIL, OWASP, NIST, W3C), práctica documentada de un
   referente o principio reconocido (DDD, Kanban, Scrum). Nunca «porque otro producto lo tiene»: se
   dice qué problema resuelve.
3. **Nada de clientes ni de proyectos.** Si un caso de un proyecto enseña algo, se escribe en
   genérico. Las decisiones de un producto concreto viven en el repo de ese producto.
4. **Se actualiza, no se acumula.** Al terminar una sesión de estudio o de diseño, lo nuevo se
   incorpora al archivo que corresponde. No se crean documentos por sesión ni se numeran decisiones.
5. **Lo que el esquema puede comprobar, lo prueba.** Una regla del dominio se acompaña de su prueba en
   `schema/pruebas/`.
6. **Lo que no se sabe se marca** como «verificar» con la pregunta concreta, en vez de suponer.

## Cómo usarlo

- **Para estudiar:** sigue el orden de `mapa.md` › «Orden de estudio».
- **Para diseñar o revisar un requerimiento:** `patrones.md` y `casos-borde.md` son los checklists.
- **Para el modelo de datos:** `schema/README.md`; las pruebas reproducen las reglas de los documentos.
- **Para contrastar un producto real:** compara su modelo contra `dominio.md`, `workflow.md` y
  `patrones.md`; lo que difiera se justifica o se corrige. Ese contraste vive en el repo del producto.
- **Con agentes:** instala la skill de `skill/SKILL.md`. El agente lee solo el archivo que el tema
  necesita.

## Relación con las bases hermanas

- **plataforma-knowledge:** identidad, membresía, roles con alcance, invitaciones, outbox, audit log y
  migraciones por tenant. Esta base registra sus permisos (`issues.*`) y su alcance (`issues.team`)
  en ese modelo ([autorizacion.md](../plataforma-knowledge/autorizacion.md)).
- **hr-knowledge, logistica-knowledge, pos-knowledge:** cuando una transacción ya tiene su módulo
  (vacaciones con saldo, una orden de compra, un cierre de caja), el issue no la duplica; el módulo
  puede crear un issue cuando necesita a una persona ([plantillas.md › Convivencia](plantillas.md#convivencia-con-los-módulos-del-erp)).
- Comparte patrones con todas: lo hecho no se edita, nadie se aprueba a sí mismo, las garantías viven
  en la base, el mínimo viable es un subconjunto del modelo completo.

## Aviso

Los plazos por defecto (políticas, SLA) y los umbrales de IA son valores de partida, no estándares:
cada organización los ajusta con sus datos. Las equivalencias con productos del mercado describen su
documentación a la fecha de cada fuente; confírmalas antes de una migración.
