# Autorización

Cómo se decide quién puede ver y hacer qué en cualquier módulo del ERP: permisos, roles, alcances,
condiciones relacionales, externos y agentes, acceso excepcional, acceso indirecto y auditoría. Cada
módulo registra su catálogo y sus roles por defecto en este modelo; el de issues está en
[issues-knowledge › dominio.md](../issues-knowledge/dominio.md#permisos-del-módulo-y-visibilidad).

## Índice

1. [Modelo](#modelo)
2. [Orden de decisión](#orden-de-decisión)
3. [Permisos, roles y alcances](#permisos-roles-y-alcances)
4. [Cómo registra un módulo lo suyo](#cómo-registra-un-módulo-lo-suyo)
5. [Externos y agentes](#externos-y-agentes)
6. [Acceso excepcional](#acceso-excepcional)
7. [Acceso indirecto](#acceso-indirecto)
8. [Reglas de aplicación](#reglas-de-aplicación)
9. [Auditoría](#auditoría)
10. [Referentes y fuentes](#referentes-y-fuentes)

---

## Modelo

Dos mecanismos estándar combinados:

- **RBAC con alcance** (modelo de NIST): roles otorgados en un alcance dicen qué puede hacer alguien
  en general («un miembro del equipo puede comentar»).
- **Condiciones relacionales** (enfoque ReBAC, como Zanzibar): derivadas de la relación con un recurso
  concreto («solo el assignee envía a revisión», «solo el autor edita su comentario»).

Las funciones derivadas (triager, reviewer, aprobador) no son roles: las ejerce quien tiene el permiso.
Las separaciones de funciones que protegen al negocio («nadie aprueba su propio trabajo») son
invariantes del dominio, no permisos: ni el admin las salta.

---

## Orden de decisión

```mermaid
flowchart LR
  P[Petición] --> T{¿Mismo tenant?}
  T -- no --> N404[404]
  T -- sí --> V{¿Puede ver el recurso?}
  V -- no --> N404
  V -- sí --> R{¿Algún rol da el permiso en este alcance y el módulo está contratado?}
  R -- no --> N403[403]
  R -- sí --> C{¿Cumple la condición relacional?}
  C -- no --> N403
  C -- sí --> OK[Permitido y, si aplica, auditado]
```

La visibilidad va antes que el rol: quien no puede ver recibe «no encontrado» y no puede deducir que
el recurso existe ([patrones.md › 7](patrones.md#7-orden-de-decisión-tenant--visibilidad--rol-en-alcance--relación)).

---

## Permisos, roles y alcances

| Concepto | Regla | En el esquema |
|---|---|---|
| Permiso | `módulo.recurso.acción`; corresponde a una acción del dominio, no a una pantalla | `permission` (con `allowed_for_external`, `allowed_for_agent`) |
| Rol | Conjunto con nombre de permisos de uno o varios módulos | `role`, `role_permission` |
| Rol de sistema | Plantilla aprovisionada: editable, no borrable | `role.is_system` (`ROLE_SYSTEM_UNDELETABLE`) |
| Alcance | `tenant` o uno que registra un módulo (`issues.team`, un almacén, una empresa) | `scope_type` |
| Asignación | Un rol a un miembro en un alcance, con vigencia | `role_assignment` |
| Suma | Varios roles en distintos alcances se suman; no hay negativos | `fn_has_permission` |
| Módulo contratado | Sin módulo vigente, el permiso no cuenta | `tenant_module` dentro de `fn_has_permission` |

**Reglas de las asignaciones:** no se borran (`ROLE_ASSIGNMENT_DELETE_FORBIDDEN`), se revocan; una
asignación revocada no vuelve (`ROLE_ASSIGNMENT_REVOKED`) y lo que define a una asignación no se edita
(`ROLE_ASSIGNMENT_IMMUTABLE`); un rol en uso no se borra (`ROLE_IN_USE`); un miembro desactivado no
recibe roles (`MEMBER_DISABLED`).

**Membresía de un alcance:** tener algún rol vigente en él (`fn_in_scope`). Por eso un módulo no
necesita su propia tabla de miembros de equipo.

**Alcance tenant en recursos privados:** un módulo puede declarar que en sus recursos privados (un
equipo privado de issues) no cuentan los roles de alcance tenant (`p_include_tenant = false`): el
admin entra solo con acceso excepcional.

---

## Cómo registra un módulo lo suyo

Al instalarse en un tenant, cada módulo inserta en el esquema `platform`:

1. Su fila en `tenant_module`.
2. Sus alcances en `scope_type` (`issues.team`).
3. Su catálogo en `permission`, declarando cuáles admiten externos y agentes.
4. Sus roles de sistema y sus permisos, y suma los suyos al rol de administrador del tenant.

La sección 0 de [issues_schema.sql](../issues-knowledge/schema/issues_schema.sql) es el ejemplo de
referencia.

---

## Externos y agentes

| Tipo | Quién es | Techo |
|---|---|---|
| `internal` | Empleado o colaborador de la organización | Cualquier rol |
| `external` | Cliente, proveedor, consultor | Solo roles con `allowed_for_external` cuyos permisos también lo sean (`ROLE_NOT_ALLOWED_FOR_EXTERNAL`, `PERMISSION_NOT_ALLOWED_FOR_EXTERNAL`) |
| `agent` | Software que actúa: integración, automatización, agente de IA | Solo roles con `allowed_for_agent` (`ROLE_NOT_ALLOWED_FOR_AGENT`, `PERMISSION_NOT_ALLOWED_FOR_AGENT`); dueño humano obligatorio; credenciales propias |

- Ningún externo ni agente llega a administrador por configuración.
- Un agente nunca usa las credenciales de una persona: revocarlo no afecta a nadie.
- Lo irreversible o con efecto externo que haga un agente espera aprobación humana (regla de cada
  módulo; en issues, el reviewer siempre es una persona).
- Cada acción guarda el tipo de actor (`member`, `agent`, `rule`, `system`) en el evento.

---

## Acceso excepcional

Una asignación con `is_exceptional`, motivo y vencimiento obligatorios
(`EXCEPTIONAL_ACCESS_INCOMPLETE`) dentro del máximo del tenant (`EXCEPTIONAL_ACCESS_MAX_HOURS`,
`EXCEPTIONAL_ACCESS_TOO_LONG`). Vence sola, queda en el audit log y se lista en
`v_exceptional_access` ([patrones.md › 11](patrones.md#11-el-acceso-excepcional-tiene-motivo-vencimiento-y-auditoría)).

Casos: el admin en un equipo privado, soporte del proveedor revisando un incidente, una auditoría.

---

## Acceso indirecto

Una sola regla: ningún canal devuelve datos de un recurso que el usuario no puede leer
([patrones.md › 8](patrones.md#8-ningún-canal-devuelve-lo-que-el-usuario-no-puede-leer)).

| Canal | Cómo respeta la lectura |
|---|---|
| Búsqueda, filtros, conteos | El filtro va dentro de la consulta, antes de contar y paginar |
| Referencias entre recursos | Se muestra que existe; el recurso sin acceso aparece sin datos |
| Menciones | Mencionar no da acceso; se avisa al autor |
| Notificaciones | Se evalúa el acceso al enviar, no al suscribirse |
| Exportaciones y API | La misma decisión, recurso por recurso |
| Archivos | URL prefirmada de vida corta tras verificar lectura |
| Métricas agregadas | Solo sobre lo que el usuario puede leer |
| Contexto para IA | Se arma con la misma decisión que la búsqueda |

---

## Reglas de aplicación

1. Denegar por defecto.
2. Verificar en cada petición, contra el recurso concreto (evita IDOR).
3. El tenant sale de la sesión, nunca de la petición.
4. Los procesos asíncronos vuelven a verificar al ejecutar, con el actor original o `system`.
5. Los cambios de permisos aplican de inmediato; si hay caché de decisiones, se invalida al cambiar
   roles o membresías.
6. Mínimo privilegio: los roles por defecto dan lo necesario para trabajar.
7. Un solo componente decide; la interfaz pregunta qué se puede hacer y no replica reglas.

---

## Auditoría

Van al audit log (solo inserción, `AUDIT_APPEND_ONLY`, retención según `AUDIT_RETENTION_DAYS`):

- Cambios de roles, permisos de roles, asignaciones y revocaciones.
- Invitaciones creadas y aceptadas; miembros desactivados.
- Accesos excepcionales.
- Accesos denegados repetidos de un mismo miembro.
- Exportaciones masivas y uso de la API con credenciales de integración.
- Ejecuciones de agentes y cambios de configuración de IA.

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| NIST RBAC (ANSI INCITS 359) | Usuarios, roles, permisos; separación de funciones |
| Google Zanzibar | Permisos derivados de relaciones |
| OWASP Authorization Cheat Sheet | Denegar por defecto, verificar por recurso, evitar IDOR |
| GitHub | 404 para recursos privados sin acceso |

- [NIST: Role Based Access Control](https://csrc.nist.gov/projects/role-based-access-control)
- [OWASP: Authorization Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html)
- [Google Research: Zanzibar](https://research.google/pubs/zanzibar-googles-consistent-global-authorization-system/)
