# Casos borde

Checklist para revisar un diseño o una implementación de la plataforma. Si un caso no tiene respuesta,
el diseño está incompleto. El porqué está en [patrones.md](patrones.md). Los marcados con ✔ los prueba
[schema/pruebas/](schema/README.md#cargarlo-y-probarlo).

## Identidad y tenants

| Situación | Tratamiento esperado |
|---|---|
| ✔ Una persona en dos tenants | Un solo login; elige tenant entre los activos con acceso vigente |
| ✔ Pedir la BD de un tenant sin acceso | Rechazado (`TENANT_ACCESS_DENIED`) |
| ✔ Acceso revocado a un tenant | Rechazado (`TENANT_ACCESS_DENIED`); deja de aparecer al iniciar sesión |
| ✔ Tenant suspendido | No aparece; resolverlo falla (`TENANT_NOT_ACTIVE`) |
| ✔ Identidad desactivada | No entra a ningún tenant (`IDENTITY_DISABLED`) |
| ✔ Módulo vencido | Deja de estar vigente desde su fecha de fin |
| ✔ Rol con permisos de un módulo no contratado | Esos permisos no se conceden |
| La misma identidad es interna en un tenant y externa en otro | Correcto: el tipo es del miembro, no de la identidad |
| El tenant viene en un parámetro de la petición | Se ignora: el tenant sale del token |
| Restaurar un tenant a ayer | Solo su base; los demás no se tocan |
| Una migración falla en un tenant | El orquestador se detiene en ese tenant; los demás siguen en su versión |

## Autorización

| Situación | Tratamiento esperado |
|---|---|
| ✔ Rol en el equipo A, acción en el equipo B | Denegado: los permisos no salen de su alcance |
| ✔ Rol de equipo usado para algo de alcance tenant | Denegado |
| ✔ Rol de administración a un externo | Rechazado (`ROLE_NOT_ALLOWED_FOR_EXTERNAL`) |
| ✔ Permiso de administración en un rol para externos | Rechazado (`PERMISSION_NOT_ALLOWED_FOR_EXTERNAL`) |
| ✔ Rol de personas a un agente | Rechazado (`ROLE_NOT_ALLOWED_FOR_AGENT`) |
| ✔ Desactivar un miembro | Sus asignaciones se revocan al instante; queda en el audit log |
| ✔ Acceso excepcional sin motivo o sin vencimiento | Rechazado (`EXCEPTIONAL_ACCESS_INCOMPLETE`) |
| ✔ Acceso excepcional más largo que el máximo | Rechazado (`EXCEPTIONAL_ACCESS_TOO_LONG`) |
| ✔ Acceso excepcional vencido | Deja de dar permisos sin que nadie lo revoque |
| Agente sin dueño humano | Imposible (restricción de la tabla) |
| Borrar una asignación | Rechazado (`ROLE_ASSIGNMENT_DELETE_FORBIDDEN`): se revoca |
| Borrar un rol de sistema o en uso | Rechazado (`ROLE_SYSTEM_UNDELETABLE`, `ROLE_IN_USE`) |
| Cambio de permisos con caché de decisiones | La caché se invalida; el cambio aplica de inmediato |
| Un consumidor asíncrono actúa por alguien que perdió acceso | Vuelve a verificar al ejecutar y no actúa |

## Invitaciones

| Situación | Tratamiento esperado |
|---|---|
| ✔ Invitar a un externo con un rol de administración | Rechazado al invitar (`ROLE_NOT_ALLOWED_FOR_EXTERNAL`) |
| ✔ Invitación a un solo equipo | El miembro nace con su rol solo en ese equipo |
| ✔ Usar dos veces el mismo enlace | Rechazado (`INVITATION_ALREADY_USED`) |
| ✔ Invitación vencida | Rechazada (`INVITATION_EXPIRED`) |
| Invitación revocada | Rechazada (`INVITATION_REVOKED`) |
| La base del tenant se filtra | El token de invitación está como hash: no se puede usar |
| La persona invitada no tiene identidad | Se crea al iniciar sesión por primera vez |

## Eventos y auditoría

| Situación | Tratamiento esperado |
|---|---|
| ✔ El comando falla después de emitir | La transacción se revierte y el evento no existe |
| ✔ El broker entrega el mismo evento dos veces | El consumidor lo aplica una vez |
| ✔ Dos consumidores del mismo evento | Cada uno lo procesa una vez, por separado |
| ✔ Editar o borrar el audit log | Rechazado (`AUDIT_APPEND_ONLY`) |
| ✔ Orden de identificadores | UUID v7: uno posterior es mayor |
| El relay se cae después de publicar y antes de marcar | Vuelve a publicar; los consumidores son idempotentes |
| Cambio incompatible del payload | Versión nueva del evento; se publican ambas mientras haya consumidores de la vieja |

## Vistas

| Situación | Tratamiento esperado |
|---|---|
| ✔ Tablero agrupado por un campo de varios valores | Rechazado (`VIEW_LAYOUT_REQUIRES_FIELD`) |
| ✔ Calendario en una entidad que no lo ofrece, o sin campo fecha | Rechazado (`VIEW_LAYOUT_NOT_ALLOWED`, `VIEW_LAYOUT_REQUIRES_FIELD`) |
| ✔ Operador que no corresponde al tipo («contiene» en una selección) | Rechazado (`VIEW_OPERATOR_INVALID`) |
| ✔ Compartir una vista sin permiso de publicar en ese alcance | Rechazado (`VIEW_PERMISSION_DENIED`) |
| ✔ Guardar una vista personal a nombre de otro | Rechazado (`VIEW_PERMISSION_DENIED`) |
| ✔ Dos vistas por defecto en el mismo alcance | Rechazado (índice único) |
| ✔ Abrir la vista personal de otro | `VIEW_NOT_FOUND`, sin revelar que existe |
| ✔ Vista compartida con una columna sensible | Quien no tiene el permiso la recibe sin esa columna |
| ✔ Vista que filtra u ordena por una columna sensible | No se ejecuta para quien no la ve (`VIEW_FIELD_FORBIDDEN`) |
| ✔ Borrar o cambiar de tipo un campo del catálogo | Rechazado; se retira y las vistas que lo usan quedan marcadas |
| Arrastrar una tarjeta a una columna que no es transición válida | La columna aparece atenuada; si llega el comando, el módulo lo rechaza |
| Exportar una vista con miles de filas | Mismas reglas de filas y columnas; queda en el audit log |

