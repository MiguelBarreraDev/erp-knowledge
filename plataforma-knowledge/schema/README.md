# Esquema de referencia

[plataforma_schema.sql](plataforma_schema.sql) es un modelo de datos de referencia para PostgreSQL 15+
de la plataforma de un ERP multitenant: identidad, tenants, membresía, autorización, invitaciones,
eventos, auditoría y vistas. No es una migración de un producto: sirve para entender, discutir y probar el
modelo. Las reglas que hace cumplir están explicadas en [../patrones.md](../patrones.md).

Tiene **dos partes**. La parte A (schema `master`) vive en la BD maestra; la parte B (schema
`platform`) vive en la BD de cada tenant. En producción son bases distintas y entre ellas no hay FK;
para estudiar y probar se cargan en una sola base. Los módulos (por ejemplo,
[issues](../../issues-knowledge/schema/README.md)) se cargan encima de la parte B.

## Secciones

| Parte | Sección | Tablas y funciones |
|---|---|---|
| A | Identidad y tenants | `identity`, `tenant`, `tenant_access`, `invitation_index`, `tenant_migration` |
| A | Módulos contratados | `tenant_entitlement` |
| A | Lógica | `uuid_v7`, `fn_login_tenants`, `fn_resolve_tenant`, `fn_has_module` |
| B | Configuración del tenant | `platform_setting`, `tenant_module` |
| B1 | Miembros | `member` |
| B2 | Autorización | `scope_type`, `permission`, `role`, `role_permission`, `role_assignment` |
| B3 | Invitaciones | `invitation` |
| B4 | Eventos | `outbox`, `processed_event` |
| B5 | Auditoría | `audit_log` |
| B7 | Vistas | `view_entity`, `view_field`, `saved_view`; `fn_view_operator_ok`, `fn_view_filter_error`, `fn_view_definition_error`, `fn_view_fields_used`, `fn_can_read_scope`, `fn_can_read_view`, `fn_visible_fields`, `fn_view_for`; vista `v_saved_view_stale` |
| B6 | Lógica | `fn_current_member`, `fn_setting`, `fn_audit`, `fn_disable_member`, `fn_has_permission`, `fn_in_scope`, `fn_invite`, `fn_accept_invitation`, `fn_emit`, `fn_begin_processing`; vistas `v_effective_assignment`, `v_exceptional_access` |

## Diagrama entidad-relación

```mermaid
erDiagram
  identity ||--o{ tenant_access : "entra a"
  tenant ||--o{ tenant_access : ""
  tenant ||--o{ tenant_entitlement : "módulos"
  tenant ||--o{ tenant_migration : ""
  identity ||..o{ member : "identity_id (otra BD, sin FK)"
  member ||--o{ role_assignment : ""
  role ||--o{ role_assignment : ""
  scope_type ||--o{ role_assignment : "alcance"
  role ||--o{ role_permission : ""
  permission ||--o{ role_permission : ""
  member ||--o{ invitation : "invited_by"
  member |o--o{ member : "owner_id (agentes)"
  identity {
    uuid id PK
    text email
    text idp_subject
  }
  tenant {
    uuid id PK
    text slug
    text db_locator
    text status
  }
  member {
    uuid id PK
    uuid identity_id "sin FK"
    text type "internal | external | agent"
    uuid owner_id "solo agentes"
  }
  role_assignment {
    uuid member_id FK
    uuid role_id FK
    text scope_type FK
    uuid scope_id "sin FK: recurso de un módulo"
    bool is_exceptional
    timestamptz expires_at
    timestamptz revoked_at
  }
  permission {
    text code PK "módulo.recurso.acción"
    bool allowed_for_external
    bool allowed_for_agent
  }
  invitation {
    uuid id PK
    text member_type
    jsonb initial_assignments
    bytea token_hash
    timestamptz expires_at
  }
```

Parte A: `identity`, `tenant`, `tenant_access`, `tenant_entitlement`, `invitation_index`,
`tenant_migration`. Parte B: el resto, más `outbox`, `processed_event` y `audit_log`.

## Cargarlo y probarlo

```bash
createdb pl_ref
psql -v ON_ERROR_STOP=1 -d pl_ref -f plataforma_schema.sql
psql -d pl_ref -f pruebas/aislamiento.sql    # login, resolución del tenant, módulos contratados
psql -d pl_ref -f pruebas/autorizacion.sql   # alcance, externos, agentes, invitaciones, acceso excepcional, audit log
psql -d pl_ref -f pruebas/eventos.sql        # outbox transaccional, inbox idempotente, UUID v7
psql -d pl_ref -f pruebas/vistas.sql         # catálogo, tipos de vista, publicación, seguridad por columna
```

Cada archivo de pruebas se corre sobre una base recién cargada.

Resultado esperado (verificado el 2026-12-22 en PostgreSQL 16):

- `aislamiento.sql`: Ana entra a alfa y beta, Luis a alfa; Luis resuelve `pg-01/tenant_alfa`;
  `TENANT_ACCESS_DENIED`, `TENANT_NOT_ACTIVE`, `TENANT_ACCESS_DENIED` (revocado) e
  `IDENTITY_DISABLED`; módulos issues t/t, rrhh t/f, logística f/f; un permiso de un módulo no
  contratado da f y, al contratarlo, t.
- `autorizacion.sql`: triage en A t, en B f, en tenant f; `ROLE_NOT_ALLOWED_FOR_EXTERNAL` (dos veces)
  y `PERMISSION_NOT_ALLOWED_FOR_EXTERNAL`; el externo comenta en A; `ROLE_NOT_ALLOWED_FOR_AGENT` y el
  agente lee A; la invitación con rol de admin falla y la de invitado crea un `external` con rol
  `guest` solo en el equipo B; `INVITATION_ALREADY_USED`, `INVITATION_EXPIRED`;
  `EXCEPTIONAL_ACCESS_INCOMPLETE`, `EXCEPTIONAL_ACCESS_TOO_LONG`; acceso excepcional t ahora, f en 5
  horas y f sin contarlo; Rosa desactivada pierde triage; el audit log cuenta las acciones y rechaza
  cambios (`AUDIT_APPEND_ONLY`).
- `eventos.sql`: tras un rollback no queda evento y queda un solo `issues.IssueReportado` pendiente
  con actor `system`; inbox: primera vez t, reintento f, otro consumidor t; UUID v7 ordenado y
  versión 7.
- `vistas.sql` (con un módulo ficticio de RRHH): la tabla filtrada y el calendario por ingreso son
  válidos; `VIEW_LAYOUT_NOT_ALLOWED`, `VIEW_LAYOUT_REQUIRES_FIELD`, `VIEW_OPERATOR_INVALID`,
  `VIEW_FIELD_UNKNOWN`, `VIEW_FIELD_NOT_GROUPABLE`; Rosa no comparte ni guarda a nombre de otro
  (`VIEW_PERMISSION_DENIED`, dos veces); Paco no publica en el tenant (`VIEW_PERMISSION_DENIED`) y la
  segunda vista por defecto choca con `saved_view_default_scope_uk`; renombrar sube la versión a 2;
  la vista personal de Rosa solo la abre Rosa y Paco recibe `VIEW_NOT_FOUND`; Rosa ve las columnas sin
  remuneración y Paco con ella; la vista ordenada por remuneración da `VIEW_FIELD_FORBIDDEN` a Rosa;
  `VIEW_FIELD_UNDELETABLE`, `VIEW_FIELD_TYPE_IMMUTABLE`; al retirar área, las tres vistas quedan
  marcadas.

Cada `NOTICE` dice `OK` y el código esperado; ninguno debe decir `MAL`.

## Qué hace cumplir la base

| Código | Regla |
|---|---|
| `IDENTITY_DISABLED`, `TENANT_ACCESS_DENIED`, `TENANT_NOT_ACTIVE` | Solo se resuelve la BD de un tenant activo con acceso vigente de una identidad activa |
| `PERMISSION_NOT_ALLOWED_FOR_EXTERNAL`, `PERMISSION_NOT_ALLOWED_FOR_AGENT` | Un rol para externos o agentes solo admite permisos aptos |
| `ROLE_NOT_ALLOWED_FOR_EXTERNAL`, `ROLE_NOT_ALLOWED_FOR_AGENT` | Externos y agentes solo reciben roles aptos, también por invitación |
| `MEMBER_DISABLED` | Un miembro desactivado no recibe roles |
| `ROLE_SYSTEM_UNDELETABLE`, `ROLE_IN_USE`, `ROLE_NOT_FOUND` | Los roles de sistema y los usados no se borran |
| `ROLE_ASSIGNMENT_DELETE_FORBIDDEN`, `ROLE_ASSIGNMENT_REVOKED`, `ROLE_ASSIGNMENT_IMMUTABLE` | Las asignaciones se revocan, no se borran ni se reescriben |
| `EXCEPTIONAL_ACCESS_INCOMPLETE`, `EXCEPTIONAL_ACCESS_TOO_LONG` | Acceso excepcional con motivo y vencimiento dentro del máximo |
| `PERMISSION_DENIED` | Invitar exige `platform.member.manage` |
| `INVITATION_NOT_FOUND`, `INVITATION_ALREADY_USED`, `INVITATION_REVOKED`, `INVITATION_EXPIRED` | Invitación de un solo uso y con vencimiento |
| `AUDIT_APPEND_ONLY` | El audit log no se edita ni se borra |
| `VIEW_ENTITY_UNKNOWN`, `VIEW_LAYOUT_NOT_ALLOWED`, `VIEW_LAYOUT_REQUIRES_FIELD` | Una vista usa un tipo que la entidad ofrece, con el campo que ese tipo exige |
| `VIEW_FIELD_UNKNOWN`, `VIEW_FIELD_NOT_FILTERABLE`, `VIEW_FIELD_NOT_SORTABLE`, `VIEW_FIELD_NOT_GROUPABLE` | Solo campos vigentes del catálogo, con la capacidad que se usa |
| `VIEW_FILTER_INVALID`, `VIEW_FILTER_TOO_DEEP`, `VIEW_OPERATOR_INVALID` | Filtro en árbol, hasta cuatro niveles, con operadores del tipo |
| `VIEW_PERMISSION_DENIED`, `VIEW_SCOPE_MISMATCH` | La personal es de su dueño; compartir exige `platform.view.publish` en el alcance de la entidad |
| `VIEW_NOT_FOUND`, `VIEW_FIELD_FORBIDDEN` | Una vista no da acceso: 404 sin permiso; no se ejecuta si usa una columna que no se puede ver |
| `VIEW_FIELD_UNDELETABLE`, `VIEW_FIELD_TYPE_IMMUTABLE` | Un campo del catálogo se retira; no se borra ni cambia de tipo |

## Qué tablas lee y escribe cada proceso

| Proceso | Lee | Escribe |
|---|---|---|
| Iniciar sesión y elegir tenant | `identity`, `tenant_access`, `tenant` | — |
| Decidir un permiso | `member`, `role_assignment`, `role_permission`, `tenant_module` | — |
| Invitar | `role`, permisos de quien invita | `invitation`, `audit_log`; el servicio agrega `master.invitation_index` |
| Aceptar invitación | `invitation` | `member`, `role_assignment`, `audit_log`; el servicio agrega `master.tenant_access` |
| Acceso excepcional | `platform_setting` | `role_assignment`, `audit_log` |
| Desactivar un miembro | `role_assignment` | `member`, `role_assignment`, `audit_log` |
| Emitir un evento (cualquier módulo) | — | `outbox` |
| Consumir un evento | `processed_event` | `processed_event` y el efecto del consumidor |
| Migrar un tenant | `tenant_migration` | `tenant_migration` |
| Guardar o compartir una vista | `view_entity`, `view_field`, permisos de quien guarda | `saved_view` |
| Abrir una vista | `saved_view`, `view_field`, permisos y la función de lectura del módulo | — |

## Lo que el esquema todavía no tiene

- El relay y el broker: el outbox se llena; nadie lo publica ni lo purga.
- El servicio que cruza bases: copiar `tenant_entitlement` (maestra) a `tenant_module` (tenant) y,
  al invitar y aceptar, escribir `invitation_index` y `tenant_access` en la maestra. Las pruebas lo
  hacen a mano porque en producción son bases distintas.
- Credenciales de agentes y de integraciones (claves, rotación, alcance de API).
- Registro de accesos denegados repetidos y de exportaciones masivas.
- La ejecución de una vista (traducir el filtro a SQL, paginar, contar por grupo): la hace el servicio
  sobre la consulta que entrega cada módulo; el esquema solo valida y guarda.
- La precedencia de vistas por defecto (personal, alcance, tenant, fábrica) la resuelve el servicio.
- Purga del audit log según `AUDIT_RETENTION_DAYS`.
- Preferencias de usuario y notificaciones.
- Row-level security para el modelo pool.
