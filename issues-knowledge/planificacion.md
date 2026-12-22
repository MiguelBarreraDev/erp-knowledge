# Planificación

Cómo se organiza el trabajo en resultados y en tiempo sin tocar el ciclo de vida del issue: backlog,
ciclos, proyectos, hitos, iniciativas, releases y estimación. Todo vive en el contexto de
planificación; el issue solo es referenciado
([patrones.md › 13](patrones.md#13-la-planificación-organiza-nunca-cambia-el-estado-del-issue)).

## Índice

1. [Dos ejes](#dos-ejes)
2. [Backlog y orden](#backlog-y-orden)
3. [Ciclos](#ciclos)
4. [Proyectos, hitos e iniciativas](#proyectos-hitos-e-iniciativas)
5. [Releases](#releases)
6. [Estimación y capacidad](#estimación-y-capacidad)
7. [Referentes y fuentes](#referentes-y-fuentes)

---

## Dos ejes

El issue se agrupa por resultado (iniciativa, proyecto, hito) y por tiempo o entrega (ciclo,
release). Ningún eje es obligatorio, y moverse en uno no afecta al otro ni al estado.

```mermaid
flowchart TB
  subgraph Resultado
    INI[Iniciativa] --> PRO[Proyecto] --> HIT[Hito]
  end
  subgraph Tiempo
    CIC[Ciclo]
    REL[Release]
  end
  PRO --> ISS[Issue]
  HIT --> ISS
  CIC --> ISS
  REL --> ISS
  ISS --> SUB[Sub-issue · un nivel]
```

| Relación | Regla |
|---|---|
| Issue → proyecto | Cero o uno |
| Issue → hito | Cero o uno, del mismo proyecto (`MILESTONE_PROJECT_MISMATCH`) |
| Issue → ciclo | A lo sumo uno planificado o activo; el historial guarda los anteriores |
| Issue → release | Cero o varios: una corrección viaja en otro release |
| Proyecto → iniciativa | Cero o varias |
| Proyecto → equipos | Uno o varios |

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

**Proyecto:** responsable, equipos, fecha de inicio y objetivo, resultado esperado y ciclo de vida
propio.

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
