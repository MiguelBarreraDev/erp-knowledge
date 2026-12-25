# Planificación

Cómo se organiza el trabajo en resultados y en tiempo sin tocar el ciclo de vida del issue: backlog,
ciclos, proyectos, hitos, iniciativas, releases y estimación. Todo vive en el contexto de
planificación; el issue solo es referenciado
([patrones.md › 13](patrones.md#13-la-planificación-organiza-nunca-cambia-el-estado-del-issue)).

## Índice

1. [Contenedores](#contenedores)
2. [Relaciones obligatorias](#relaciones-obligatorias)
3. [Niveles y la épica](#niveles-y-la-épica)
4. [Backlog y orden](#backlog-y-orden)
5. [Ciclos](#ciclos)
6. [Proyectos, hitos e iniciativas](#proyectos-hitos-e-iniciativas)
7. [Releases](#releases)
8. [Estimación y capacidad](#estimación-y-capacidad)
9. [Referentes y fuentes](#referentes-y-fuentes)

---

## Contenedores

Las herramientas usan las mismas palabras para cosas distintas: en Jira un «proyecto» es un contenedor
permanente, casi un equipo; en Linear es un esfuerzo con fecha de fin; en ClickUp un «space» es un
área. Mezclar referentes mezcla conceptos. Se ordena separando tres preguntas, una por contenedor
([patrones.md › 20](patrones.md#20-cada-contenedor-responde-una-sola-pregunta-y-es-una-entidad-propia)):

| Pregunta | Contenedor | Vida |
|---|---|---|
| ¿De quién es el trabajo y con qué proceso? | **Equipo** | Permanente: es dueño |
| ¿Para qué resultado es? | **Proyecto**, **iniciativa** | Temporal: se completa o se cancela |
| ¿Cuándo se hace o se entrega? | **Ciclo**, **release** | Ventana de tiempo |

El workspace es la frontera de todo: la organización, es decir, el tenant
([plataforma-knowledge](../plataforma-knowledge/identidad-y-tenants.md)).

| Contenedor | Qué es | Qué tiene y qué hace | Qué no tiene |
|---|---|---|---|
| Workspace | La organización (tenant) | Miembros, roles, catálogos base, plantillas, auditoría | Issues directos |
| Equipo | Grupo de personas dueño de un tipo de trabajo | Miembros con rol, workflow, clave (`SOP-12`), triage, backlog, tablero, ciclos, SLA, visibilidad, vistas | Fecha de fin |
| Proyecto | Esfuerzo con un resultado y fecha de fin | Responsable, equipos participantes, fechas, hitos, salud declarada, avance, actualizaciones | Workflow ni miembros propios: usa los de los equipos de sus issues |
| Hito | Etapa con fecha dentro de un proyecto | Subconjunto de issues del proyecto, fecha objetivo | Vida fuera del proyecto |
| Iniciativa | Objetivo de negocio de mediano plazo | Proyectos agrupados, responsable, horizonte, avance y salud agregados | Issues directos |
| Ciclo | Ventana de tiempo de un equipo | Compromiso, alcance agregado, arrastrados, resumen | Issues de otros equipos |
| Release | Lo que se despliega junto (extensión de software) | Versión, producto o componente, issues incluidos, aprobación | Estado de los issues |
| Issue | La unidad de trabajo | Todo lo del detalle; vive en un equipo | — |

**La regla que ordena todo:** el equipo es el hogar del issue; el proyecto es una agrupación con vida
propia. Un issue sin equipo no existe; un issue sin proyecto es lo normal (bugs, soporte,
mantenimiento).

**Tres preguntas para decidir qué es un grupo de trabajo:**

1. ¿Termina algún día? Si no, es un equipo; si sí, es un proyecto.
2. ¿Tiene su propio proceso (pasos, triage, SLA)? Entonces es un equipo.
3. ¿Junta trabajo de varios equipos hacia un resultado? Entonces es un proyecto o una iniciativa.

**Palabras que conviene no agregar como contenedores:**

| Palabra | Qué suele ser | Cómo se resuelve |
|---|---|---|
| Space, área | Lo mismo que un equipo | Una sola palabra: equipo. Un área con subáreas es una jerarquía de equipos (como Linear y Asana) |
| Departamento | Estructura de la organización | Vive en RRHH; si trabaja issues, es un equipo |
| Grupo de personas sin trabajo propio («líderes») | Conjunto para permisos o menciones | Concepto de plataforma, no contenedor de issues |
| Producto | Algo que se construye y mantiene indefinidamente | Catálogo para clasificar issues, armar releases y reportar; no es dueño del trabajo |
| Proyecto que nunca termina («Soporte») | Un equipo mal nombrado | Se convierte en equipo |
| Épica | Depende de la herramienta | Ver [Niveles y la épica](#niveles-y-la-épica) |

**Equipo y producto.** Si cada producto tiene su propio grupo de personas y su propio proceso, hay un
equipo por producto (puede llevar el mismo nombre). Si las mismas personas atienden varios productos,
el equipo es uno y el producto es un dato del issue.

**Un servicio compartido** (un componente que usan varios productos) es un producto con su propio
equipo dueño, porque su mantenimiento no termina. Construirlo es un proyecto de ese equipo; integrarlo
en cada producto que lo consume es un proyecto aparte, con los dos equipos y su propia fecha. Una falla
que un usuario reporta en el producto consumidor entra al triage del equipo del consumidor; si la causa
está en el servicio, se crea un issue en el equipo del servicio con la relación «causa» y el original
queda bloqueado por él, sin moverse.

**Trabajo por períodos.** «Cada período con su fecha» puede ser tres cosas distintas:

| Si es… | Se modela como |
|---|---|
| Trabajo que se repite (un reporte mensual) | Issue recurrente: cada período genera un issue nuevo con su fecha |
| Etapas de un trabajo largo | Hitos del proyecto, o sub-issues con fecha límite |
| Una meta medida por período («reducir los tickets un 10 % al mes») | Objetivo con resultados medibles (OKR): iniciativa o módulo de objetivos, no issues |

---

## Relaciones obligatorias

| Relación | Cardinalidad | ¿Obligatoria? | En el esquema |
|---|---|---|---|
| Issue → equipo | Exactamente 1 | Sí: sin equipo no hay workflow, triage ni permisos | `issue.team_id NOT NULL` |
| Issue → proyecto | 0 o 1 | No | `issue.project_id` |
| Issue → hito | 0 o 1, del proyecto del issue | No | `MILESTONE_PROJECT_MISMATCH` |
| Issue → ciclo | A lo sumo uno abierto, del mismo equipo | No | `CYCLE_ISSUE_ALREADY_PLANNED`, `CYCLE_TEAM_MISMATCH` |
| Issue → release | 0 o varios | No | `release_issue` (extensión) |
| Issue → producto | 0 o 1 | No en el núcleo; la plantilla de software puede exigirlo | Por hacer |
| Proyecto → equipos | 1 o más, declarado al crearlo | Sí | `PROJECT_TEAM_REQUIRED` |
| Proyecto → responsable | Exactamente 1 persona | Sí | `project.owner_id NOT NULL` |
| Proyecto → iniciativa | 0 o más | No | `initiative_project` |
| Hito → proyecto | Exactamente 1 | Sí | `milestone.project_id NOT NULL` |
| Ciclo → equipo | Exactamente 1 | Sí | `cycle.team_id NOT NULL` |
| Persona → equipo | Muchos a muchos, con un rol por equipo | — | `role_assignment` con alcance `issues.team` |

- **Equipo con issues y sin proyectos:** sí, y es lo más común.
- **Proyecto con issues y sin equipos:** no puede existir. Cada issue trae su equipo y el proyecto
  declara al menos uno desde que nace, aunque todavía no tenga issues.
- **Un issue solo entra a un proyecto si su equipo participa.** Si se agrega un issue de otro equipo,
  ese equipo pasa a participar, con un aviso (`issues.EquipoSumadoAProyecto`).
- **Visibilidad:** un proyecto se ve si el usuario puede ver al menos uno de sus equipos
  (`fn_can_read_project`); los issues de un equipo privado dentro del proyecto siguen la regla de
  acceso indirecto.
- Un proyecto que cruza equipos aparece en la sección de proyectos de cada equipo participante; cada
  issue se sigue trabajando en el tablero de su equipo, con su workflow.

---

## Niveles y la épica

«Épica» significa cosas distintas en cada herramienta. Así se alinean los niveles:

| Nivel | Esta base | Linear | Jira | GitHub | Azure DevOps | Asana | SAFe |
|---|---|---|---|---|---|---|---|
| Objetivo de negocio | Iniciativa | Initiative | Initiative (Plans) | — | Epic | Goal / Portfolio | Epic (portafolio) |
| Resultado con fecha y responsable | Proyecto | Project | Epic | Issue tipo Epic o Project | Feature | Project | Feature |
| Etapa con fecha | Hito | Project milestone | Version | Milestone | Iteration | Milestone | PI |
| Trabajo entregable | Issue | Issue | Story / Task | Issue | User Story | Task | Story |
| Descomposición | Sub-issue | Sub-issue | Sub-task | Sub-issue | Task | Subtask | Task |

La épica de Jira es el proyecto de esta base: no hace falta una entidad «épica» aparte. Agregarla
crea dos contenedores que hacen lo mismo. Si el equipo dice «épica» por costumbre, va al glosario como
sinónimo; en la interfaz se usa una sola palabra.

**Cómo se organiza por dentro un proyecto grande:**

| Si lo que se quiere agrupar… | Se usa |
|---|---|
| Es una etapa con fecha dentro del proyecto | Hito |
| Es un entregable de un equipo que se parte en piezas y termina en uno o dos ciclos | Issue padre con sub-issues |
| Son varios entregables en paralelo, cada uno con responsable, fecha y salud propios | Varios proyectos bajo una iniciativa |

**Cuándo subir de nivel:** si una parte necesita su propio responsable, su fecha y su reporte de
salud, es otro proyecto, y lo que era proyecto pasa a ser iniciativa. **Cuándo no:** una iniciativa
nombra un objetivo de negocio, escrito como resultado; si se llama como un entregable («Integración
X»), suele ser un proyecto disfrazado. Se empieza siempre por proyecto y se crea una iniciativa solo
cuando dos o más proyectos se quieren seguir juntos; una iniciativa con un solo proyecto es un nivel
vacío.

**Por qué no más niveles:** GitHub permite hasta 8 niveles de sub-issues, pero cada nivel complica el
avance, los permisos y los reportes. Con iniciativa, proyecto, hito, issue y un nivel de sub-issue se
cubre lo de Jira (épica, historia, subtarea) más el nivel estratégico.

---

## Backlog y orden

El backlog de un equipo son sus issues en `unstarted`. No es una entidad: es una vista con orden
explícito.

**Prioridad no es orden.** La prioridad (P0–P4) dice cuán importante es; el orden dice cuál va
primero. Dos P1 igual necesitan orden. El backlog guarda un rango manual por equipo, fraccional
(`fn_rank_between`), que se cambia arrastrando sin renumerar.

1. Un issue aceptado entra al final de su grupo de prioridad, no al final del backlog: un P0 no
   queda debajo de cien P3.
2. Solo quien tiene `issues.issue.triage` reordena.
3. Cambiar la prioridad no mueve el issue; el triager decide si lo reubica.
4. El orden es del equipo: al cambiar de equipo, entra según la regla 1 en el destino.

El refinamiento periódico revisa issues sin estimar, sin criterios, duplicados o viejos, con filtros
guardados («sin criterios», «más de 90 días sin actividad»), sin cambiar su estado.

---

## Ciclos

Opcionales por equipo: un equipo Kanban trabaja sin ellos. Activos, tienen cadencia fija y se generan
solos. Estados: planificado → activo → cerrado; un solo activo por equipo.

1. Un issue está a lo sumo en un ciclo planificado o activo (`CYCLE_ISSUE_ALREADY_PLANNED`).
2. Al iniciar se toma la foto del compromiso: lo que entra después es alcance agregado; lo que sale,
   alcance retirado.
3. Al cerrar, lo no terminado pasa al siguiente marcado como arrastrado; el equipo puede devolverlo
   al backlog al planificar.
4. Un cancelado sale del ciclo (política); un terminado queda en el ciclo donde terminó.
5. Cerrar el ciclo no cambia el estado de ningún issue.

**Resumen al cerrar** (`v_cycle_summary`): comprometido, agregado, retirado, completado, arrastrado,
recibido del anterior y velocidad si se estima. Es para la retrospectiva, no para comparar personas.

---

## Proyectos, hitos e iniciativas

**Proyecto:** responsable, al menos un equipo desde que nace, fecha de inicio y objetivo, resultado
esperado y ciclo de vida propio.

| Estado | Significado |
|---|---|
| Planificado | Definido, sin trabajo en curso |
| En curso | Al menos un issue empezó (automático) |
| Pausado | Detenido a propósito, con motivo |
| Completado | El responsable lo da por logrado (nunca automático) |
| Cancelado | Se abandona, con motivo |

1. Completar con issues abiertos exige decidir: moverlos, dejarlos sin proyecto o cancelarlos.
2. El avance se calcula sobre terminados; los cancelados salen del total.
3. La salud (en curso, en riesgo, fuera de curso) la declara el responsable en una actualización con
   nota. El avance es un dato; la salud, un juicio.

**Hito:** punto de control con fecha y un subconjunto de issues del proyecto; se cumple cuando todos
terminan; si la fecha pasa antes, queda vencido. Solo existe dentro de proyectos.

**Iniciativa:** agrupa proyectos bajo un objetivo, con responsable y horizonte. Sin issues propios;
su avance es el de sus proyectos y su salud la peor declarada, salvo nota del responsable.

---

## Releases

Extensión de la plantilla de software, en su propio esquema (`issues_releases`); el núcleo no la
conoce. Responde «¿qué llegó a producción y cuándo?» sin meter el despliegue en el workflow.

El release pertenece a un producto o componente, la unidad que se despliega. Estados: en preparación
→ en staging → aprobado → en producción; también descartado o revertido.

1. Tiene versión, producto y la lista de issues.
2. Solo entran issues terminados con éxito (`RELEASE_ISSUE_NOT_DONE`); un release liberado no se
   reescribe (`RELEASE_IMMUTABLE`).
3. Pasar a producción exige `issues.release.approve` y queda quién y cuándo
   (`RELEASE_APPROVAL_DENIED`, `RELEASE_NOT_APPROVED`).
4. Revertir no reabre issues; avisa a sus assignees y el triager decide.
5. Con integraciones, el pipeline de CI/CD crea el release y mueve sus estados por la capa
   anticorrupción.

Permite responder en qué versión salió un issue, qué está aprobado sin desplegar y el lead time de
entrega (de Hecho a producción, métrica DORA).

---

## Estimación y capacidad

Opcional por equipo; la escala la elige el equipo.

| Escala | Valores | Cuándo conviene |
|---|---|---|
| Sin estimación | — | Kanban, mide por cantidad y cycle time |
| Fibonacci | 1, 2, 3, 5, 8, 13 | Equipos con ciclos que quieren velocidad |
| Tallas | XS–XL mapeadas a números | Estimación rápida y gruesa |

1. Es tamaño relativo, no horas; el registro de tiempo queda fuera.
2. Si hay sub-issues estimados, el avance usa la suma de los hijos.
3. Cambiar la escala no convierte estimaciones viejas.
4. La velocidad es del equipo (promedio de ciclos cerrados), nunca por persona.

**Capacidad:** la velocidad promedio; la pantalla avisa cuando el compromiso la supera. Ajustar por
ausencias queda para después.

---

## Referentes y fuentes

| Referente | Qué se toma | Qué no |
|---|---|---|
| Guía de Scrum | Backlog ordenado, ventana fija, velocidad del equipo | Sprints obligatorios |
| Kanban | Flujo continuo, límites de WIP | — |
| Linear | Ciclos automáticos con arrastre, actualizaciones de salud, iniciativas | — |
| Jira | Rango manual del backlog, versiones como releases | Épica como tipo de issue |
| DORA | Lead time de entrega | — |

- [The Scrum Guide](https://scrumguides.org/scrum-guide.html)
- [Linear: documentación](https://linear.app/docs)
- [DORA: las cuatro métricas](https://dora.dev/guides/dora-metrics-four-keys/)
