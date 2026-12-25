# Patrones de la plataforma

Decisiones de diseño que valen para todo el ERP multitenant: identidad, tenants, autorización,
eventos, configuración y operación. Son las difíciles de cambiar con el sistema en producción. Cada
módulo (issues, RRHH, logística, POS) las hereda; sus propios patrones están en su base.

---

## 1. La BD maestra y la BD del tenant no se mezclan

La maestra y cada BD de tenant son bases distintas: entre ellas no hay llaves foráneas, solo
identificadores. Una consulta nunca une datos de las dos; la aplicación resuelve primero el tenant y
después trabaja en su base.

**Por qué:** una FK entre bases no existe, y fingirla con una sola base acopla lo que se quiere
aislar. Sin cruces, un tenant se respalda, restaura o mueve de instancia sin tocar la maestra.

## 2. La maestra sabe quién es cada persona y a qué tenant entra, nunca qué puede hacer adentro

En la maestra viven identidades, tenants, el índice de acceso para enrutar, los módulos contratados,
el índice de invitaciones pendientes y la versión de esquema de cada tenant. Miembros, roles,
permisos y datos operativos viven en el tenant.

**Por qué:** si los permisos estuvieran en la maestra, un error ahí afectaría a todos los clientes y
la maestra se volvería el cuello de botella de cada petición.

## 3. Silo: una base por tenant, sin `tenant_id`; el tenant sale de la sesión

Cada tenant tiene su propia base. Las tablas del tenant no llevan `tenant_id`. El tenant se toma del
token de sesión, nunca de un parámetro de la petición.

**Por qué:** es el aislamiento más fuerte para software B2B con datos sensibles (modelo silo del AWS
SaaS Lens): no depende de no olvidar un filtro, permite restaurar un cliente y evita el vecino ruidoso.
El modelo funciona igual en pool agregando `tenant_id` y row-level security, si algún día conviene.

## 4. Una identidad global; una membresía por tenant con su tipo

La persona existe una vez (`identity`, en la maestra) y entra a varios tenants con un solo login. En
cada tenant es un miembro (`member`) con tipo propio: interno, externo o agente. La misma identidad
puede ser interna en un tenant y externa en otro.

**Por qué:** usuarios dentro de cada base obligan a múltiples cuentas por persona; el tipo por tenant
refleja la realidad (un consultor es interno en su empresa y externo en la del cliente).

## 5. Un solo catálogo de permisos con espacio de nombres; un solo sistema de roles; el alcance decide

Los permisos se escriben `módulo.recurso.acción` (`issues.issue.triage`, `rrhh.planilla.aprobar`). Hay
una sola tabla de roles y una sola de asignaciones; lo «global» o «local» lo da el alcance de la
asignación (`tenant`, o uno que registra el módulo, como `issues.team`).

**Por qué:** dos sistemas de roles (uno global y otro por módulo) divergen y duplican la
administración. Con un catálogo único, un rol puede combinar permisos de varios módulos y la decisión
de acceso es una sola función.

## 6. Denegar por defecto; los permisos solo se suman

Lo que no está otorgado está prohibido. No hay permisos negativos: varios roles en distintos alcances
se suman. Un permiso de un módulo no contratado no se concede aunque el rol lo tenga.

**Por qué:** decisiones predecibles y explicables. Los permisos negativos crean precedencias que nadie
puede razonar al auditar.

## 7. Orden de decisión: tenant → visibilidad → rol en alcance → relación

Cada petición pasa, en este orden: mismo tenant, ¿puede ver el recurso?, ¿algún rol le da el permiso
en ese alcance?, ¿cumple la condición relacional (ser el assignee, el reporter)? Cualquier «no» deniega:
404 si no puede ver el recurso, 403 si lo ve pero no puede actuar.

**Por qué:** la visibilidad antes que el rol evita revelar que un recurso existe (práctica de OWASP y
de GitHub con repositorios privados). RBAC con alcance más condiciones relacionales (ReBAC) cubre
«solo el assignee» sin las políticas libres de ABAC, difíciles de auditar.

## 8. Ningún canal devuelve lo que el usuario no puede leer

La regla de lectura vale para búsqueda, filtros, conteos, relaciones, menciones, notificaciones,
exportaciones, API, adjuntos, métricas agregadas y el contexto que se da a un modelo de IA. El filtro va
dentro de la consulta, antes de contar y paginar.

**Por qué:** la autorización ausente en vías secundarias es una de las causas más comunes de fuga
(OWASP). Es la lista que más se olvida.

## 9. La autorización se decide en un solo componente del backend, en cada petición, por recurso

Casos de uso, API y consumidores de eventos llaman al mismo componente. Se verifica contra el recurso
concreto, no solo contra su tipo. Los procesos asíncronos vuelven a verificar al ejecutar. Los cambios
de permisos aplican de inmediato. La interfaz solo oculta lo que ya sabe prohibido; nunca es la barrera.

**Por qué:** un solo lugar que probar, auditar y cambiar; evita referencias directas inseguras (IDOR).

## 10. Los roles por defecto son plantillas; externos y agentes tienen techo

Cada tenant nace con roles de sistema editables y puede crear los suyos con el catálogo. Cada permiso
declara si es apto para externos y para agentes; un rol solo se asigna a un externo o a un agente si
todos sus permisos lo son. Un agente tiene dueño humano y credenciales propias.

**Por qué:** la organización arma sus roles sin pedir código, y ningún externo o agente llega a
administrador por un error de configuración.

## 11. El acceso excepcional tiene motivo, vencimiento y auditoría

Entrar donde normalmente no se puede (un admin en un equipo privado, soporte del proveedor) es una
asignación con motivo y vencimiento obligatorios, dentro de un máximo configurable, que queda en el
audit log y vence sola.

**Por qué:** respeta la privacidad sin impedir la administración (patrón break-glass). Un acceso
permanente «por si acaso» es la puerta que nadie revisa.

## 12. Historial, audit log y logs técnicos son tres registros distintos

El historial del recurso es para usuarios con acceso a él. El audit log es seguridad y cumplimiento
(permisos, accesos excepcionales, exportaciones, denegaciones repetidas), solo inserción y con
retención propia. Los logs técnicos son de operación y no guardan datos de negocio.

**Por qué:** tienen lectores, retención y protección distintos (OWASP Logging). Mezclarlos expone
datos de seguridad a usuarios o borra evidencia con la limpieza del historial.

## 13. Outbox para publicar, inbox para consumir; al menos una vez

El cambio y su evento se guardan en la misma transacción (outbox). Un relay publica al broker al menos
una vez. Cada consumidor registra lo procesado (inbox) en la misma transacción que su efecto, y es
idempotente.

**Por qué:** publicar directo desde el código pierde eventos cuando falla el broker o duplica efectos
al reintentar. El outbox transaccional es el patrón estándar para no perder ni duplicar.

## 14. Un evento es un contrato versionado

Nombre en pasado con prefijo del módulo (`issues.IssueResuelto`), versión, aggregate, actor (tipo e
ID), fecha, correlación y payload. Un consumidor no lee las tablas de otro módulo: lee eventos. Un
cambio incompatible es una versión nueva, y se publican ambas mientras haya consumidores de la vieja.

**Por qué:** el evento es el lenguaje publicado entre módulos; romperlo rompe a consumidores que el
productor no conoce.

## 15. La configuración tiene capas con dueño

Producto (catálogos y límites que trae el software) → tenant (políticas de la organización) → módulo y
alcance (un equipo, una empresa, un almacén) → usuario (preferencias). Cada capa solo ajusta lo que la
anterior le permite, y cada valor tiene un dueño que lo cambia. Detalle en
[configurabilidad.md](configurabilidad.md).

**Por qué:** sin capas, todo es configurable por cualquiera y nadie sabe de dónde salió un valor.

## 16. Las migraciones son expand / contract y se orquestan por tenant

Una migración versionada, la misma para todos. Un orquestador la aplica tenant por tenant y registra la
versión en la maestra; si un tenant falla, se detiene ahí y se reintenta sin afectar a los demás.
Primero se agrega lo nuevo compatible con lo viejo, se migran código y datos, y al final se retira lo
viejo. La aplicación tolera tenants en la versión anterior y en la nueva durante el despliegue.

**Por qué:** con N bases no hay «migrar todo a la vez» sin downtime ni sin fallas en cascada. Es el
cambio paralelo (parallel change) aplicado a N bases.

## 17. La autenticación se delega a un proveedor de identidad

Login con OIDC contra un proveedor de identidad gestionado; el producto no guarda contraseñas. SSO y
MFA vienen del proveedor. El token lleva la identidad y el tenant elegido.

**Por qué:** menos superficie de ataque y estándares de SSO y MFA sin operar un servicio crítico.

## 18. Identificadores UUID v7; las claves legibles van aparte

Toda fila usa UUID v7 (RFC 9562): ordenable por tiempo, no revela volumen y no choca entre bases. Lo
que la gente lee o dicta (`SOP-124`, una serie de comprobante) es una clave aparte, con su propio
contador y reglas.

**Por qué:** los enteros autoincrementales revelan volumen y chocan al mover datos entre bases; el UUID
v4 fragmenta los índices. La clave legible cambia por razones de negocio; el ID nunca.

## 19. Una vista guarda una pregunta, no da acceso ni edita

El motor de listados es común: cada módulo declara sus campos con tipo y capacidades, y el motor valida
y guarda vistas. Abrir una vista vuelve a aplicar filas y columnas según quien la abre; filtrar por una
columna que no se puede ver no se ejecuta; editar desde una vista es el comando del módulo. Detalle en
[vistas.md](vistas.md).

**Por qué:** una grilla genérica que lee y escribe directo en las tablas se salta la autorización y las
reglas de cada dominio, y cada módulo que la reinventa filtra distinto.

