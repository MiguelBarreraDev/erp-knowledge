# Identidad y tenants

Dónde vive cada dato en un ERP multitenant, cómo entra una persona a un tenant, cómo se invita a
alguien y cómo se aprovisiona y opera un tenant. Las tablas están en
[schema/plataforma_schema.sql](schema/plataforma_schema.sql).

## Índice

1. [Modelos de aislamiento](#modelos-de-aislamiento)
2. [Qué vive dónde](#qué-vive-dónde)
3. [Identidad, membresía y tipo de miembro](#identidad-membresía-y-tipo-de-miembro)
4. [Login y resolución del tenant](#login-y-resolución-del-tenant)
5. [Módulos contratados](#módulos-contratados)
6. [Invitaciones](#invitaciones)
7. [Aprovisionar, respaldar y mover un tenant](#aprovisionar-respaldar-y-mover-un-tenant)
8. [Referentes y fuentes](#referentes-y-fuentes)

---

## Modelos de aislamiento

AWS los nombra silo, bridge y pool.

| Modelo | Cómo es | A favor | En contra |
|---|---|---|---|
| Silo: BD por tenant | Cada tenant con su base | Aislamiento fuerte, respaldo y restauración por cliente, sin vecino ruidoso, residencia de datos | Operar N bases: migraciones, conexiones, costo |
| Bridge: esquema por tenant | Una base, un esquema por tenant | Aislamiento medio, una instancia | Migraciones igual multiplicadas; límites prácticos |
| Pool: tablas compartidas | `tenant_id` en cada fila | Barato y simple | El aislamiento depende de no olvidar un filtro (o de RLS); restaurar un cliente es difícil |

**Modelo de referencia: silo** ([patrones.md › 3](patrones.md#3-silo-una-base-por-tenant-sin-tenant_id-el-tenant-sale-de-la-sesión)).
Las BD de tenants se agrupan por instancia; un tenant grande pasa a instancia propia.

---

## Qué vive dónde

| BD maestra (schema `master`) | BD de cada tenant (schema `platform` y los de cada módulo) |
|---|---|
| `identity`: identidades globales y su vínculo con el proveedor de identidad | `member`: miembros internos, externos y agentes, con su perfil en ese tenant |
| `tenant`: registro de tenants y cómo llegar a su BD (`db_locator`) | `role`, `permission`, `role_permission`, `role_assignment`, `invitation` |
| `tenant_access`: qué identidad entra a qué tenant (solo para enrutar) | `tenant_module`: copia local de los módulos contratados |
| `tenant_entitlement`: módulos contratados y su vigencia | `platform_setting`: políticas del tenant |
| `invitation_index`: invitaciones pendientes por email | `outbox`, `processed_event`, `audit_log` |
| `tenant_migration`: versión de esquema de cada BD de tenant | Todos los datos operativos de los módulos |

**Regla:** la maestra nunca guarda datos operativos ni permisos de un tenant
([patrones.md › 2](patrones.md#2-la-maestra-sabe-quién-es-cada-persona-y-a-qué-tenant-entra-nunca-qué-puede-hacer-adentro)).

```mermaid
erDiagram
  identity ||--o{ tenant_access : "entra a"
  tenant ||--o{ tenant_access : ""
  tenant ||--o{ tenant_entitlement : "módulos"
  tenant ||--o{ tenant_migration : "versiones"
  identity ||..o{ member : "identity_id, sin FK (otra BD)"
  member ||--o{ role_assignment : ""
  role ||--o{ role_assignment : ""
  role }o--o{ permission : "role_permission"
  scope_type ||--o{ role_assignment : "alcance"
  member ||--o{ invitation : "invitó"
  member ||--o| member : "dueño del agente"
```

---

## Identidad, membresía y tipo de miembro

| Pregunta | Respuesta en el modelo |
|---|---|
| ¿Interno o externo? | `member.type` en la BD del tenant: `internal`, `external` o `agent`. La misma identidad puede ser interna en un tenant y externa en otro |
| ¿Permisos globales o del módulo? | Un solo catálogo; `permission.code` lleva el módulo. Lo global o local lo da `role_assignment.scope_type` |
| ¿Dos sistemas de roles? | No: una tabla `role` y una `role_assignment`; cambia el alcance |
| ¿El tenant tiene el módulo? | `tenant_entitlement` en la maestra, copiado a `tenant_module`; se revisa antes de los permisos |
| ¿Un externo puede ser admin? | No: el rol debe admitir externos y todos sus permisos también |
| ¿Un agente actúa con la cuenta de alguien? | No: es un miembro `agent` con dueño (`owner_id`) y credenciales propias |
| ¿Qué pasa al desactivar a alguien? | `fn_disable_member` revoca sus asignaciones vigentes y queda en el audit log; su historial no se borra |

---

## Login y resolución del tenant

1. La persona se autentica con el proveedor de identidad (OIDC); el producto no guarda contraseñas.
2. Elige tenant entre los que le da `fn_login_tenants` (solo tenants activos con acceso vigente).
3. `fn_resolve_tenant` devuelve el localizador de su BD o falla con `IDENTITY_DISABLED`,
   `TENANT_ACCESS_DENIED` o `TENANT_NOT_ACTIVE`.
4. El token lleva identidad y tenant; cada petición abre una conexión corta a esa BD a través de un
   pooler (por ejemplo, PgBouncer): un pool por tenant agota conexiones.
5. En cada transacción la aplicación fija el miembro que actúa (`app.member_id`) para auditoría.

---

## Módulos contratados

`tenant_entitlement` guarda módulo, desde y hasta. `fn_has_module` responde si un módulo está vigente
en una fecha. El tenant tiene una copia (`tenant_module`) que se sincroniza desde la maestra, para que
la decisión de acceso no cruce bases: un permiso de un módulo no contratado no se concede aunque el
rol lo tenga.

Una extensión de un módulo (releases en issues) también es un módulo contratable; sus tablas viven en
un esquema propio y solo existen si el tenant la tiene.

---

## Invitaciones

La invitación va al tenant; sus asignaciones iniciales pueden apuntar a un solo equipo o alcance.

1. `fn_invite` crea la invitación en la BD del tenant con el token guardado como hash (`token_hash`) y
   vencimiento (`INVITATION_TTL_DAYS`); el servicio de plataforma agrega una entrada en
   `invitation_index` de la maestra. Exige `platform.member.manage` y valida desde el inicio que los
   roles iniciales sean aptos para un externo.
2. La persona abre el enlace e inicia sesión; si no tiene identidad, se crea.
3. `fn_accept_invitation` crea el miembro con su tipo y aplica las asignaciones iniciales; el
   servicio agrega la fila en `tenant_access` de la maestra.
4. La invitación queda aceptada: no se reutiliza (`INVITATION_ALREADY_USED`); vencida o revocada,
   tampoco (`INVITATION_EXPIRED`, `INVITATION_REVOKED`).

---

## Aprovisionar, respaldar y mover un tenant

- **Aprovisionar:** crear la BD, aplicar todas las migraciones, cargar catálogos (permisos, roles por
  defecto, catálogos y plantillas de los módulos contratados), crear al primer admin como miembro, y
  registrar el tenant y su acceso en la maestra.
- **Respaldar y restaurar:** por tenant, con recuperación a un punto en el tiempo. Restaurar un cliente
  no toca a los demás.
- **Mover:** un tenant pasa a otra instancia (por crecimiento o residencia de datos) copiando su base
  y cambiando `db_locator`.
- **Archivos:** almacenamiento de objetos con prefijo por tenant, URL prefirmadas de vida corta,
  límites de tamaño y tipo.
- **Migraciones:** ver [eventos-y-operacion.md › Migraciones](eventos-y-operacion.md#migraciones-en-n-bases).

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| AWS SaaS Lens | Silo, bridge y pool; aprovisionamiento |
| Microsoft Entra B2B | Identidad propia más presencia como invitado en otro tenant |
| OpenID Connect | Autenticación delegada |
| RFC 9562 | UUID v7 |

- [AWS: SaaS Lens, modelos de aislamiento](https://docs.aws.amazon.com/wellarchitected/latest/saas-lens/silo-pool-and-bridge-models.html)
- [IETF: RFC 9562](https://www.rfc-editor.org/rfc/rfc9562)
- [OpenID Connect Core](https://openid.net/specs/openid-connect-core-1_0.html)
