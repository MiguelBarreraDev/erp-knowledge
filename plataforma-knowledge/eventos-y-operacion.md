# Eventos y operación

Cómo se comunican los módulos sin acoplarse, cómo se registra lo que pasó y cómo se opera un ERP con
una base por tenant: eventos, outbox e inbox, registros, arquitectura de componentes, migraciones y
búsqueda.

## Índice

1. [Contrato de un evento](#contrato-de-un-evento)
2. [Outbox e inbox](#outbox-e-inbox)
3. [Tres registros](#tres-registros)
4. [Arquitectura de componentes](#arquitectura-de-componentes)
5. [Migraciones en N bases](#migraciones-en-n-bases)
6. [Índices, búsqueda y rendimiento](#índices-búsqueda-y-rendimiento)
7. [Referentes y fuentes](#referentes-y-fuentes)

---

## Contrato de un evento

| Campo | Regla |
|---|---|
| `event_id` | UUID v7; lo usa el consumidor para ser idempotente |
| `event_type` | Pasado, con prefijo del módulo: `issues.IssueResuelto`, `rrhh.PlanillaCerrada` |
| `event_version` | Sube con cada cambio incompatible del payload |
| `aggregate_type`, `aggregate_id` | Qué cambió |
| `actor_type`, `actor_id` | `member`, `agent`, `rule` o `system` |
| `occurred_at` | UTC |
| `correlation_id` | Une los eventos de una misma petición o cadena de reacciones |
| `payload` | Lo que el consumidor necesita; no el registro completo |

El tenant no va en la fila (la base ya es del tenant): el relay lo agrega al publicar. Un consumidor no
lee las tablas de otro módulo: lee eventos
([patrones.md › 14](patrones.md#14-un-evento-es-un-contrato-versionado)).

---

## Outbox e inbox

```mermaid
sequenceDiagram
  participant C as Comando
  participant DB as BD del tenant
  participant R as Relay
  participant B as Broker
  participant K as Consumidor
  C->>DB: cambio + fila en outbox (una transacción)
  R->>DB: lee pendientes
  R->>B: publica (al menos una vez) con el tenant
  R->>DB: marca published_at
  B->>K: entrega (puede repetir)
  K->>DB: ¿event_id ya en processed_event? si no: efecto + registro (una transacción)
```

1. `fn_emit` guarda el evento en `outbox` dentro de la transacción del cambio: si se revierte, no
   queda evento.
2. Un relay publica al broker (gestionado de la nube) y marca `published_at`; se purga tras confirmar.
3. Cada consumidor llama a `fn_begin_processing(consumidor, event_id)`: devuelve verdadero solo la
   primera vez, y su efecto va en la misma transacción.
4. Consumidores típicos: historial de cada módulo, notificaciones, SLA, métricas, tiempo real,
   integraciones.

---

## Tres registros

([patrones.md › 12](patrones.md#12-historial-audit-log-y-logs-técnicos-son-tres-registros-distintos))

| Registro | Para qué | Quién lo lee | Retención |
|---|---|---|---|
| Historial del recurso (de cada módulo) | Quién cambió qué, valor anterior y nuevo | Usuarios con acceso al recurso | Mientras exista el recurso |
| `audit_log` | Seguridad y cumplimiento | Quien tiene `platform.audit.read` | Política del tenant; solo inserción |
| Logs técnicos | Operación y diagnóstico | Equipo de operación | Corta; sin datos de negocio |
| `outbox` / `processed_event` | Entrega de eventos | Relay y consumidores | Se purgan |

---

## Arquitectura de componentes

```mermaid
flowchart LR
  CL[Cliente] --> API[API: OIDC, resuelve tenant]
  API --> MAE[(BD maestra)]
  API --> MOD[Monolito modular: módulos + autorización central]
  MOD --> TDB[(BD del tenant + outbox)]
  TDB --> REL[Relay] --> BRK[Broker gestionado]
  BRK --> CON[Consumidores: historial, notificaciones, SLA, métricas, tiempo real]
  CON --> TDB
```

- **Monolito modular:** cada módulo con sus tablas y sus límites, sin leer las de otro; desplegados
  juntos. Se separa un servicio solo cuando la escala o el equipo lo justifican; los eventos dejan el
  camino preparado.
- **Conexiones:** pooler frente al servidor; conexiones cortas al tenant del token.
- **Archivos:** almacenamiento de objetos con prefijo por tenant.

---

## Migraciones en N bases

([patrones.md › 16](patrones.md#16-las-migraciones-son-expand--contract-y-se-orquestan-por-tenant))

1. Cada cambio de esquema es una migración versionada, la misma para todos los tenants.
2. Un orquestador la aplica tenant por tenant y registra la versión en `tenant_migration` de la
   maestra; si un tenant falla, se detiene ahí y se reintenta sin afectar a los demás.
3. Expand / contract: primero se agrega lo nuevo compatible con lo viejo, se migran código y datos, y
   al final se retira lo viejo.
4. La aplicación tolera tenants en la versión anterior y en la nueva durante el despliegue.
5. Los catálogos que trae el producto (permisos, plantillas) también se versionan y se migran así.

---

## Índices, búsqueda y rendimiento

- Los índices salen de las pantallas: cada vista frecuente se resuelve con un índice, no con un
  recorrido completo.
- Búsqueda con el full-text de PostgreSQL en español (con `unaccent`), ponderando el título; `pg_trgm`
  para coincidencias parciales. Un motor dedicado solo si el volumen o la relevancia lo justifican.
- El filtro de permisos va dentro de la consulta, antes de paginar.
- Paginación por cursor (keyset), no por offset.
- Los read models (historial, métricas) se escriben de forma asíncrona.

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| Transactional outbox (microservices.io) | Publicar sin perder eventos |
| Expand and contract (Fowler, parallel change) | Migraciones sin downtime |
| OWASP Logging Cheat Sheet | Separar registros de seguridad |
| PostgreSQL | Full-text, jsonb con GIN |

- [microservices.io: Transactional outbox](https://microservices.io/patterns/data/transactional-outbox.html)
- [Martin Fowler: Parallel Change](https://martinfowler.com/bliki/ParallelChange.html)
- [OWASP: Logging Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html)
- [PostgreSQL: Full Text Search](https://www.postgresql.org/docs/current/textsearch.html)
