# Glosario

Términos de la plataforma del ERP y su equivalente en los productos del mercado.

## Identidad y tenants

- **Tenant:** cliente del ERP; tiene su propia base de datos.
- **BD maestra:** base común que sabe quién es cada persona y a qué tenants entra.
- **Silo, bridge, pool:** base por tenant, esquema por tenant, tablas compartidas con `tenant_id`.
- **Identidad (identity):** la persona o el agente, una vez en todo el producto.
- **Miembro (member):** una identidad dentro de un tenant, con tipo `internal`, `external` o `agent`.
- **Externo:** cliente, proveedor o consultor con acceso acotado.
- **Agente:** software que actúa como miembro, con dueño humano y credenciales propias.
- **Módulo contratado (entitlement):** módulo vigente para un tenant entre dos fechas.
- **Invitación:** alta de un miembro con roles iniciales; un solo uso, con vencimiento.
- **OIDC:** OpenID Connect, protocolo de autenticación delegada.

## Autorización

- **Permiso:** `módulo.recurso.acción`; una acción del dominio.
- **Rol:** conjunto con nombre de permisos; de sistema (plantilla) o de la organización.
- **Alcance (scope):** dónde aplica una asignación: `tenant` o uno que registra un módulo.
- **Asignación (role assignment):** un rol, a un miembro, en un alcance, con vigencia.
- **RBAC / ReBAC:** control por roles / por relaciones con el recurso.
- **Condición relacional:** regla que depende de la relación con un recurso (ser el assignee).
- **Deny by default:** lo no otorgado está prohibido.
- **Acceso excepcional (break-glass):** asignación temporal con motivo, vencimiento y auditoría.
- **Acceso indirecto:** llegar a datos por un canal que no es el detalle (búsqueda, notificación).
- **IDOR:** referencia directa insegura a un objeto; se evita verificando por recurso.

## Eventos y operación

- **Evento de dominio:** hecho pasado, versionado, con prefijo del módulo.
- **Outbox / inbox:** tabla de eventos por publicar / de eventos ya procesados por consumidor.
- **Relay:** proceso que publica el outbox al broker.
- **Al menos una vez:** garantía de entrega que obliga a consumidores idempotentes.
- **Audit log:** registro de seguridad y cumplimiento, solo inserción.
- **Expand / contract:** migración en dos tiempos compatible con la versión anterior.
- **UUID v7:** identificador ordenable por tiempo (RFC 9562).

## Vistas

- **Catálogo de campos:** lo que una entidad expone a los listados, con tipo y capacidades.
- **Vista:** consulta guardada (filtro, orden, agrupación, columnas) más su forma de mostrarse.
- **Tipo de vista (layout):** lista, tabla, tablero, calendario, línea de tiempo, gráfico.
- **Seguridad por columna (field-level security):** un campo que solo ve quien tiene su permiso.
- **Vista de fábrica:** la que instala el módulo; se puede copiar, no borrar.

## Equivalencias

| Aquí | Código | Microsoft (Entra, Dynamics 365) | Salesforce | Atlassian | AWS SaaS |
|---|---|---|---|---|---|
| Tenant | `tenant` | Tenant / environment | Org | Site | Tenant |
| Identidad | `identity` | User (Entra ID) | User (Identity) | Atlassian account | Identity |
| Miembro externo | `member.type = external` | Guest user (B2B) | Community / Experience user | Guest | — |
| Agente | `member.type = agent` | Service principal / application user | Integration user | App / bot user | Service identity |
| Permiso | `permission` | Privilege | Permission | Permission | — |
| Rol | `role` | Security role | Permission set / profile | Role / permission scheme | — |
| Alcance | `scope_type` | Business unit / access level | Sharing rules (aproximado) | Project / space | — |
| Módulo contratado | `tenant_entitlement` | License / app | License / feature | Product access | Tier |
| Acceso excepcional | `is_exceptional` | Privileged Identity Management | Login as (con registro) | Admin access request | — |
| Audit log | `audit_log` | Audit log | Setup Audit Trail | Audit log | CloudTrail |
| Vista guardada | `saved_view` | View (Dataverse) | List view | Filtro guardado | — |
| Seguridad por columna | `view_field.read_permission` | Column security | Field-level security | — | — |
| Outbox | `outbox` | Dataverse events (aproximado) | Platform events (aproximado) | Webhooks (aproximado) | EventBridge |
