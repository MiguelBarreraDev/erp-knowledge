# Métricas, SLA y operación

Cómo se mide el sistema y cómo se opera día a día: definición única de cada métrica, SLA, rutinas y
paneles por rol. Todo se calcula sobre categorías y eventos, así que la misma definición sirve para
cualquier plantilla.

## Índice

1. [Dónde empieza y termina cada tiempo](#dónde-empieza-y-termina-cada-tiempo)
2. [Catálogo de métricas](#catálogo-de-métricas)
3. [SLA](#sla)
4. [Cadencias de operación](#cadencias-de-operación)
5. [Paneles por rol](#paneles-por-rol)
6. [Uso responsable](#uso-responsable)
7. [Cómo se calcula](#cómo-se-calcula)
8. [Referentes y fuentes](#referentes-y-fuentes)

---

## Dónde empieza y termina cada tiempo

Todo tiempo se mide entre dos cambios de categoría, nunca entre nombres de estado.

```mermaid
flowchart LR
  C((Creado)) --> B[backlog] --> U[unstarted] --> S[started] --> D[completed] --> P[En producción · solo software]
  C -. tiempo en triage .-> U
  C -. lead time · resolución SLA .-> D
  S -. cycle time .-> D
  D -. entrega DORA .-> P
```

El SLA usa el mismo inicio y fin que el lead time, pero descuenta las horas fuera del calendario
laboral y el tiempo en estados de espera; por eso casi nunca coinciden en números.

---

## Catálogo de métricas

Una sola definición en todo el producto. Los tiempos se reportan en percentiles 50, 85 y 95, no en
promedios: la distribución tiene cola larga.

**Tiempos**

| Métrica | Empieza | Termina | Notas |
|---|---|---|---|
| Tiempo en triage | Creación | Primer paso a `unstarted` o a cancelado | Qué tan rápido se decide |
| Primera respuesta | Creación | Primera acción de quien atiende | Métrica de SLA |
| Cycle time | Primera entrada a `started` | Entrada a `completed` | Incluye retrabajo tras reapertura |
| Lead time | Creación | Entrada a `completed` | Excluye cancelados |
| Entrega (DORA) | Entrada a `completed` | Llegada a producción | Solo con releases |
| Tiempo bloqueado | Inicio del bloqueo | Fin | Suma de intervalos |

**Flujo y volumen**

| Métrica | Definición |
|---|---|
| Throughput | Issues que entraron a `completed` en el periodo; cancelados aparte |
| WIP | Issues en `started` en un momento dado |
| Aging WIP | Edad de cada issue en curso frente al p85 del cycle time |
| Creados vs. terminados | Entradas y salidas del periodo |
| Tamaño del backlog | Issues en `backlog` y `unstarted` |

**Calidad**

| Métrica | Definición |
|---|---|
| Tasa de reapertura | Reabiertos sobre terminados del periodo |
| Rechazo en revisión | Revisiones rechazadas sobre revisiones del periodo |
| Cumplimiento de SLA | Cumplieron su objetivo sobre los que vencieron o se resolvieron en el periodo |
| Tasa de cancelación | Cancelados sobre cerrados, separada por resolución |

---

## SLA

Compromiso de plazo por tipo y prioridad (ITIL): objetivos de primera respuesta y de resolución,
medidos en horario laboral. En el esquema: `sla_policy` (objetivos) y `sla_timer` (reloj por issue,
que mantiene un consumidor).

| Situación | Reloj |
|---|---|
| Issue creado con tipo y prioridad que tienen SLA | Arranca |
| Fuera del calendario laboral (noches, fines de semana, feriados) | No cuenta |
| En un estado marcado como espera en la plantilla | Pausado |
| Cambio de prioridad | Se recalcula el objetivo desde la creación, y queda registrado |
| Reapertura | Se reabre el de resolución; el de primera respuesta sigue cumplido |
| Llega a `completed` o `canceled` | Se detiene: cumplido o incumplido |

**Avisos:** al 75 % al assignee; al vencer, al assignee y al líder.

**Calendario:** uno por organización, con excepción por equipo (turnos de soporte u operaciones).

**Ejemplo de partida para una mesa de ayuda** (cada organización lo ajusta; no es un estándar):

| Prioridad | Primera respuesta | Resolución |
|---|---|---|
| P0 | 30 minutos | 4 horas |
| P1 | 2 horas | 1 día hábil |
| P2 | 1 día hábil | 5 días hábiles |
| P3 | 2 días hábiles | 10 días hábiles |

Los equipos de software no suelen usar SLA de resolución, salvo para incidentes de producción.

---

## Cadencias de operación

El producto apoya cada rutina con su vista, pero no la impone.

| Rutina | Frecuencia | Quién | Qué revisa | Vista |
|---|---|---|---|---|
| Triage | Diaria | Triager | Lo nuevo y lo que espera información | Triage |
| Revisión del tablero | Diaria, 15 min | Equipo | Bloqueados, envejecidos, revisiones pendientes | Tablero con aging WIP |
| Refinamiento | Semanal | Líder y equipo | Orden, criterios, duplicados, viejos | Backlog con filtros |
| Planificación y retrospectiva | Por ciclo | Equipos con ciclos | Compromiso, capacidad, resumen | Ciclos |
| Reposición | Semanal | Equipos Kanban | Qué entra a por hacer | Backlog y tablero |
| Revisión de servicio | Mensual | Líder | SLA, tiempos, reaperturas | Métricas |
| Revisión de proyectos | Quincenal | Responsables | Salud, hitos, riesgos | Proyectos |

---

## Paneles por rol

| Rol | Qué ve | Para decidir |
|---|---|---|
| Miembro | Sus issues por categoría, revisiones pendientes, lo que vence SLA; sus métricas personales, solo para sí | Qué atender hoy |
| Líder | Aging WIP, bloqueados, flujo acumulado, cycle time por percentil, throughput, SLA, reaperturas | Dónde está trabado el flujo |
| Responsable de proyecto | Avance, hitos, bloqueados del proyecto, salud declarada | Si llega a la fecha |
| Organización | Throughput y lead time por equipo, SLA, salud de iniciativas | Dónde falta capacidad |

**Gráficos de referencia** (método Kanban): flujo acumulado, dispersión de cycle time con percentiles,
aging WIP y throughput semanal. El pronóstico de fechas con simulación Monte Carlo llega cuando hay
historial.

Los paneles de organización solo agregan equipos que el usuario puede leer.

---

## Uso responsable

Ley de Goodhart: cuando una medida se vuelve objetivo, deja de ser buena medida. Si se premia cerrar
rápido, se parten issues y se cierran sin validar.

- Sin rankings ni métricas individuales en paneles de líder u organización.
- Throughput y velocidad se comparan con el propio equipo en el tiempo, no entre equipos.
- Toda métrica de velocidad se muestra junto a una de calidad (reaperturas, rechazos).
- Throughput cuenta solo terminados: cancelar no es entregar.

---

## Cómo se calcula

1. Las métricas se derivan de eventos, no del estado actual: se reconstruye cualquier fecha pasada.
2. Un consumidor mantiene intervalos por issue y categoría (`v_category_interval` en el esquema de
   referencia) y otros de SLA y bloqueo.
3. Una foto diaria por equipo (`team_daily_snapshot`) alimenta el flujo acumulado.
4. Los cortes por día usan la zona horaria del equipo; los datos se guardan en UTC.
5. Cambiar el workflow no rompe el histórico: los intervalos guardan la categoría.

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| Kanban Guide (Vacanti y Coleman) | WIP, cycle time, throughput, aging WIP, flujo acumulado, percentiles |
| ITIL 4 | SLA de respuesta y resolución, horario de servicio |
| DORA | Lead time de entrega |
| Guía de Scrum | Planificación y retrospectiva por ciclo |
| Ley de Goodhart | Por qué no convertir métricas en objetivos individuales |

- [The Kanban Guide](https://kanbanguides.org/english/)
- [DORA: métricas de entrega](https://dora.dev/guides/dora-metrics-four-keys/)
