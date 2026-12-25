# Mapa de la plataforma

Las piezas transversales de un ERP multitenant, en orden de dependencia, con su contenido, sus menús y
su equivalente en el mercado. Todo módulo (issues, RRHH, logística, POS) se apoya en ellas: es el
nivel 0 de cada mapa de módulo.

- **Regla de lectura:** no hay autorización sin identidad y tenant, no hay módulos sin autorización, y
  no hay integración entre módulos sin eventos. Se estudia y se construye en ese orden.
- **Modelo de datos:** [schema/plataforma_schema.sql](schema/plataforma_schema.sql), en dos partes:
  BD maestra (`master`) y BD de cada tenant (`platform`).

## Índice

1. [Mapa en capas (orden de dependencia)](#1-mapa-en-capas-orden-de-dependencia)
2. [Cada capa en detalle](#2-cada-capa-en-detalle)
3. [Cómo se traduce a menús](#3-cómo-se-traduce-a-menús)
4. [Equivalencias con el mercado](#4-equivalencias-con-el-mercado)
5. [Orden de estudio y de construcción](#5-orden-de-estudio-y-de-construcción)
6. [Por profundizar](#6-por-profundizar)

---

## 1. Mapa en capas (orden de dependencia)

| Nivel | Capa | Pregunta que responde | Depende de |
|---|---|---|---|
| 0 | Identidad y tenants | ¿Quién es y a qué tenant entra? | — |
| 1 | Módulos contratados | ¿Qué puede usar este tenant? | 0 |
| 2 | Autorización | ¿Qué puede ver y hacer, dónde? | 0, 1 |
| 3 | Eventos y auditoría | ¿Qué pasó, quién lo hizo y quién se entera? | 0 |
| 4 | Configuración | ¿Cómo se ajusta sin código, y quién lo decide? | 2 |
| 4b | Vistas y listados | ¿Cómo se lista, filtra y guarda cualquier entidad? | 2, 4 |
| 5 | Operación | ¿Cómo se aprovisiona, migra, respalda y busca en N bases? | Todo |
| Transversal | Módulos del ERP | Registran permisos, alcances, roles y eventos | 2, 3 |

---

## 2. Cada capa en detalle

### Nivel 0. Identidad y tenants

- **Conceptos:** silo, BD maestra, identidad global, miembro interno, externo o agente, login con
  OIDC, resolución del tenant, invitaciones.
- **Detalle:** [identidad-y-tenants.md](identidad-y-tenants.md).
- **Tablas:** `master.identity`, `master.tenant`, `master.tenant_access`, `master.invitation_index`,
  `platform.member`, `platform.invitation`.

### Nivel 1. Módulos contratados

- **Detalle:** [identidad-y-tenants.md › Módulos contratados](identidad-y-tenants.md#módulos-contratados).
- **Tablas:** `master.tenant_entitlement`, `platform.tenant_module`.

### Nivel 2. Autorización

- **Conceptos:** permisos con espacio de nombres, roles, alcances, condiciones relacionales, techo de
  externos y agentes, acceso excepcional, acceso indirecto.
- **Detalle:** [autorizacion.md](autorizacion.md).
- **Tablas:** `permission`, `role`, `role_permission`, `role_assignment`, `scope_type`.
- **Funciones:** `fn_has_permission`, `fn_in_scope`, `fn_disable_member`.

### Nivel 3. Eventos y auditoría

- **Detalle:** [eventos-y-operacion.md](eventos-y-operacion.md).
- **Tablas:** `outbox`, `processed_event`, `audit_log`. **Funciones:** `fn_emit`,
  `fn_begin_processing`, `fn_audit`.

### Nivel 4. Configuración

- **Detalle:** [configurabilidad.md](configurabilidad.md) (esqueleto).
- **Tablas:** `platform_setting`; cada módulo guarda sus catálogos y configuraciones.

### Nivel 4b. Vistas y listados

- **Conceptos:** catálogo de campos, tipos de vista, filtro en árbol, vistas guardadas por alcance,
  seguridad por columna, edición por comandos.
- **Detalle:** [vistas.md](vistas.md).
- **Tablas:** `view_entity`, `view_field`, `saved_view`. **Funciones:** `fn_view_definition_error`,
  `fn_can_read_view`, `fn_visible_fields`, `fn_view_for`; vista `v_saved_view_stale`.

### Nivel 5. Operación

- **Conceptos:** aprovisionamiento, migraciones orquestadas, respaldo por tenant, pooler, archivos.
- **Detalle:** [eventos-y-operacion.md › Migraciones](eventos-y-operacion.md#migraciones-en-n-bases),
  [identidad-y-tenants.md › Aprovisionar](identidad-y-tenants.md#aprovisionar-respaldar-y-mover-un-tenant).
- **Tablas:** `master.tenant_migration`.

---

## 3. Cómo se traduce a menús

```
Al iniciar sesión: elegir organización (tenant)
Administración (por tenant)
  ├─ Miembros: internos, externos, agentes · invitaciones
  ├─ Roles y permisos (catálogo de todos los módulos contratados)
  ├─ Accesos excepcionales vigentes
  ├─ Módulos contratados
  ├─ Políticas del tenant
  └─ Audit log
Consola del proveedor (BD maestra)
  ├─ Tenants: alta, suspensión, instancia, versión de esquema
  └─ Módulos contratados por tenant
```

---

## 4. Equivalencias con el mercado

| Capa | Microsoft (Entra, Dynamics 365) | Salesforce | Atlassian | Odoo |
|---|---|---|---|---|
| Identidad | Entra ID | Salesforce Identity | Atlassian account | Usuarios |
| Externos | B2B guests | Experience Cloud users | Guests | Portal users |
| Autorización | Security roles, business units | Profiles, permission sets, sharing | Permission schemes | Groups, access rights, record rules |
| Acceso excepcional | Privileged Identity Management | — | — | — |
| Eventos | Dataverse events, Service Bus | Platform events | Webhooks | Bus |
| Auditoría | Audit log | Setup Audit Trail | Audit log | Mail tracking (parcial) |
| Vistas | Views (Dataverse) | List views, field-level security | Filtros guardados | Vistas y filtros guardados |

Vocabulario término a término en [glosario.md](glosario.md#equivalencias).

---

## 5. Orden de estudio y de construcción

1. [patrones.md](patrones.md).
2. [identidad-y-tenants.md](identidad-y-tenants.md) y [autorizacion.md](autorizacion.md).
3. [schema/](schema/README.md): cargarlo y correr las pruebas.
4. [eventos-y-operacion.md](eventos-y-operacion.md).
5. [configurabilidad.md](configurabilidad.md) y [vistas.md](vistas.md).

El primer módulo en producción usa la plataforma completa en sus tablas, aunque la pantalla de
administración empiece básica: agregar `tenant_id`, alcances o tipos de miembro después es una
migración en N bases.

---

## 6. Por profundizar

- Configurabilidad: ver la lista de [configurabilidad.md](configurabilidad.md#por-profundizar).
- Notificaciones como servicio de plataforma: canales, preferencias, plantillas, reevaluación del
  acceso al enviar.
- Credenciales de integración: ¿roles propios o los de quien las creó?
- Residencia de datos por país y región de cada BD.
- Retención del audit log y purga (`AUDIT_RETENTION_DAYS` está marcado «verificar»).
- Aprobaciones genéricas de plataforma (por monto, por jefe) compartidas entre módulos.
- Numeración de documentos y series como servicio común.
- Vistas: exportación auditada, campos calculados entre entidades y tiempo real (ver
  [vistas.md › Niveles](vistas.md#niveles-de-complejidad)).
