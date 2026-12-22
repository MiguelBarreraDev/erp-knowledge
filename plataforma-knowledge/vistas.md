# Vistas y listados

Un motor común muestra los registros de cualquier módulo como lista, tabla, tablero, calendario, línea
de tiempo o gráfico, con filtros, columnas a elegir y vistas guardadas. Este documento dice qué
resuelve, en qué piezas se separa, qué exige cada tipo de vista, cómo se conectan front y back y hasta
dónde conviene llegar. Cada módulo declara lo suyo; el motor no conoce ningún dominio.

## Índice

1. [Qué resuelve](#qué-resuelve)
2. [Las piezas](#las-piezas)
3. [Catálogo de campos](#catálogo-de-campos)
4. [Tipos de vista y lo que exige cada uno](#tipos-de-vista-y-lo-que-exige-cada-uno)
5. [Filtros, orden y agrupación](#filtros-orden-y-agrupación)
6. [Vistas guardadas](#vistas-guardadas)
7. [Columnas y campos configurables](#columnas-y-campos-configurables)
8. [Permisos](#permisos)
9. [Editar desde una vista](#editar-desde-una-vista)
10. [Front y back](#front-y-back)
11. [Niveles de complejidad](#niveles-de-complejidad)
12. [Qué declara cada módulo](#qué-declara-cada-módulo)
13. [Referentes y fuentes](#referentes-y-fuentes)

---

## Qué resuelve

Casi todo un ERP son listados: empleados, kardex, órdenes de compra, ventas, issues. Si cada módulo
resuelve el suyo, terminan con filtros, exportaciones y permisos que se comportan distinto, y la
seguridad por columna (la remuneración) depende de que cada pantalla se acuerde. Un motor común da:

- la misma forma de filtrar, ordenar, agrupar, elegir columnas y guardar vistas en todo el producto;
- seguridad de filas y columnas aplicada siempre en el back;
- un solo lugar para el rendimiento (paginación, índices) y la exportación auditada;
- módulos que solo declaran qué exponen.

**Lo que no resuelve:** pantallas que no son listados (la caja del POS, el detalle de un issue, un
organigrama). Esas son propias del módulo.

---

## Las piezas

Son seis capas distintas. Cada una depende de la de abajo y se puede construir por separado.

| # | Capa | Qué responde | Dónde vive |
|---|---|---|---|
| 1 | Catálogo de campos | ¿Qué campos tiene la entidad, de qué tipo, y qué se puede hacer con cada uno? | Back: lo declara el módulo (`view_entity`, `view_field`) |
| 2 | Consulta | Estos registros, con este filtro, orden, agrupación y página | Back: servicio del motor sobre lo que entrega el módulo |
| 3 | Tipo de vista | Lista, tabla, tablero, calendario, línea de tiempo, gráfico | Front: un componente por tipo |
| 4 | Opciones de presentación | Columnas visibles, orden y ancho, densidad, subagrupación | Parte de la definición de la vista |
| 5 | Vistas guardadas | Todo lo anterior con nombre: personal, de un alcance o del tenant | Back: `saved_view` |
| 6 | Campos configurables | Un dato nuevo de la entidad («motivo», «cliente afectado») | Back: el módulo los guarda; el catálogo los expone |
| — | Permisos | Filas y columnas que ve cada persona; quién publica vistas | Back, siempre |

Dos confusiones frecuentes:

- **Ocultar o agregar una columna** (capa 4) elige entre campos que ya existen. **Agregar un campo**
  (capa 6) cambia el modelo de datos: se valida, se indexa y entra al catálogo.
- **«Tipo de columna»** es el tipo del campo: decide qué filtros, orden y agrupación admite.

---

## Catálogo de campos

Cada módulo registra sus entidades listables y sus campos al instalarse. El catálogo es el contrato
entre front y back: el front no adivina qué puede hacer con un campo, lo pregunta.

| Atributo | Qué dice |
|---|---|
| `data_type` | `text`, `number`, `date`, `datetime`, `boolean`, `single_select`, `multi_select`, `person`, `relation` |
| `source` | `column` (columna de la tabla), `custom` (campo configurable), `computed` (calculado por el módulo) |
| `filterable`, `sortable`, `groupable`, `aggregable` | Qué se puede hacer con él |
| `edit_command` | Comando del módulo que lo cambia; vacío si es de solo lectura |
| `read_permission` | Permiso extra para verlo (seguridad por columna) |
| `retired_at` | Un campo no se borra: se retira |

Reglas que hace cumplir el esquema:

- Solo se agrupa por campos de valores finitos (selección, persona, relación, booleano, fecha); solo se
  suman números; una selección múltiple no se ordena.
- **Un campo no se borra ni cambia de tipo** (`VIEW_FIELD_UNDELETABLE`, `VIEW_FIELD_TYPE_IMMUTABLE`).
  Cambiar el tipo es crear otro campo y migrar los datos, como en
  [patrones.md › 16](patrones.md#16-las-migraciones-son-expand--contract-y-se-orquestan-por-tenant).
- Las vistas que usan un campo retirado aparecen en `v_saved_view_stale` y se muestran con aviso.

---

## Tipos de vista y lo que exige cada uno

Todas las vistas son **la misma consulta dibujada de otra forma**. Lo que cambia es qué campo necesita
cada una para dibujarse:

| Vista | Exige | Uso típico |
|---|---|---|
| Lista | Nada; agrupar es opcional | Trabajo propio agrupado por estado |
| Tabla | Nada; editar en la celda exige `edit_command` | Revisión masiva, columnas configurables |
| Tablero | `group_by` de **un solo valor** (selección, persona, relación, booleano) | Flujo por estado; carga por responsable |
| Calendario | `date_field` de tipo fecha | Vencimientos, ingresos |
| Línea de tiempo | `start_field` y `end_field` de tipo fecha | Proyectos, hitos, contratos |
| Gráfico | `group_by` y una medida: conteo, o suma o promedio de un campo agregable | Distribución, carga |

- **Tablero y kanban** son lo mismo en el motor: columnas por un campo. «Kanban» es el tablero por
  estado con límites de trabajo en curso, que pone el módulo.
- **Qué vistas ofrece un listado** sale de dos cosas: lo que su catálogo permite (sin fecha no hay
  calendario) y lo que el módulo decide ofrecer (`view_entity.layouts`). Al kardex no se le ofrece
  tablero aunque tenga un campo agrupable.
- Validación al guardar: `VIEW_LAYOUT_NOT_ALLOWED`, `VIEW_LAYOUT_REQUIRES_FIELD`.

---

## Filtros, orden y agrupación

El filtro viaja como **árbol**, nunca como SQL ni como texto que el back concatena:

```json
{"and": [
  {"field": "status_category", "op": "in", "value": ["unstarted", "started"]},
  {"or": [
    {"field": "assignee", "op": "in", "value": ["me"]},
    {"field": "due_date", "op": "within_next", "value": "7d"}
  ]}
]}
```

| Tipo | Operadores |
|---|---|
| Texto | `eq`, `neq`, `contains` |
| Número | `eq`, `neq`, `lt`, `lte`, `gt`, `gte`, `between` |
| Fecha | `eq`, `before`, `after`, `between`, `within_last`, `within_next` |
| Fecha y hora | `before`, `after`, `between`, `within_last`, `within_next` |
| Booleano | `is_true`, `is_false` |
| Selección, persona, relación | `in`, `not_in` |
| Selección múltiple | `has_any`, `has_all`, `has_none` |
| Todos | `is_empty`, `is_not_empty` |

- **Valores relativos** (`me`, `7d`, «este ciclo») se resuelven al ejecutar, no al guardar: la vista
  «Mis issues» sirve a cualquiera que la abra.
- **Profundidad máxima** de cuatro niveles de Y/O (`VIEW_FILTER_TOO_DEEP`): más allá, nadie entiende
  el filtro.
- **Orden:** lista de `{field, dir}`. El orden manual (arrastrar en una lista o tablero) es un campo
  más, que el módulo mantiene con un índice fraccional.
- **Agrupación** y **subagrupación** (`group_by`, `sub_group_by`): el back devuelve el conteo de cada
  grupo, porque el front solo ve una página.
- Errores: `VIEW_FIELD_UNKNOWN`, `VIEW_FIELD_NOT_FILTERABLE`, `VIEW_FIELD_NOT_SORTABLE`,
  `VIEW_FIELD_NOT_GROUPABLE`, `VIEW_OPERATOR_INVALID`, `VIEW_FILTER_INVALID`.

---

## Vistas guardadas

| Visibilidad | Quién la crea | Quién la ve |
|---|---|---|
| Personal | Cualquiera, para sí | Solo su dueño |
| Alcance (un equipo, una empresa) | Quien tiene `platform.view.publish` en ese alcance | Quien puede leer ese alcance |
| Tenant | Quien tiene `platform.view.publish` en el tenant | Quien puede leer la entidad en algún alcance |

- **Vista por defecto:** a lo sumo una por persona, por alcance y por tenant para cada entidad. Al
  abrir un listado se usa la personal, si no la del alcance, si no la del tenant, si no la de fábrica.
- **Vistas de fábrica:** el módulo las instala sin miembro en sesión («Mis issues», «Triage»).
- **Concurrencia:** cada cambio sube `version`; el front guarda con la versión que leyó.
- **Cambios sin guardar:** el usuario puede ajustar una vista compartida para sí sin modificarla; se
  guarda como vista personal nueva o se descarta. El estado actual viaja en la URL para compartirlo.
- **Campos que desaparecen:** la vista no se rompe en silencio; queda marcada y se muestra con aviso.

---

## Columnas y campos configurables

- **Columnas** son una lista de códigos del catálogo en la definición, con su orden. Ocultar o mostrar
  es editar esa lista; el ancho y la densidad son opciones de presentación.
- **Campos configurables:** el módulo los define (en issues, el formulario de cada tipo) y los
  registra en el catálogo como `cf.<clave>` con su tipo. Desde ahí se pueden mostrar, filtrar, ordenar
  y agrupar como cualquier otro. La misma clave en dos formularios debe tener el mismo tipo.
- **Rendimiento:** los campos configurables viven en `jsonb`. Un índice GIN cubre la igualdad y la
  pertenencia; ordenar o filtrar por rango en un campo muy usado pide un índice de expresión, que se
  crea cuando el uso lo justifica.
- **Campos calculados** (`computed`): los define el producto, no el usuario. El módulo los resuelve
  en su consulta (bloqueado, avance, días en el estado).

---

## Permisos

Una vista **nunca da acceso a datos**: guarda una pregunta, no una respuesta.

1. **Abrir la vista:** personal, solo su dueño; compartida, quien puede leer el alcance. El módulo
   decide qué es «poder leer» su alcance (`scope_read_check`); por ejemplo, issues considera los
   equipos públicos. Si no puede, la respuesta es `VIEW_NOT_FOUND` (404, no 403).
2. **Filas:** las decide la autorización del módulo en cada consulta, igual que en el detalle
   ([autorizacion.md](autorizacion.md)).
3. **Columnas:** un campo con `read_permission` solo lo ve quien tiene ese permiso en el alcance de la
   vista. Si una vista compartida lo muestra, para el resto **la columna se omite**.
4. **Filtrar, ordenar o agrupar por una columna que no se puede ver revela su valor** (filtrar
   remuneración mayor que X). Esa vista no se ejecuta para esa persona: `VIEW_FIELD_FORBIDDEN`.
5. **Exportar** a CSV o Excel usa las mismas reglas y queda en el audit log, con el filtro y la
   cantidad de filas.

---

## Editar desde una vista

La vista no edita: **ejecuta el comando del módulo** que indica `edit_command`, con las mismas reglas
que el detalle.

- Arrastrar una tarjeta en un tablero por estado es una **transición**, no un cambio de celda. El
  tablero pregunta las transiciones disponibles y atenúa las columnas que no son destino válido.
- Editar la celda de responsable es el comando de asignar, con sus validaciones.
- Un campo sin `edit_command` es de solo lectura en toda vista.
- Una edición masiva es una serie de comandos, uno por registro, con su resultado por fila.

**Por qué:** si la grilla escribe directo en la tabla, cada vista se salta las reglas del dominio.

---

## Front y back

```
Front                                     Back
─────                                     ────
1. Abre el listado        ─────────────►  Vista por defecto (o la elegida) ya filtrada por permisos
2. Pide el catálogo       ─────────────►  Campos visibles para esta persona y sus capacidades
3. Pide datos             ─────────────►  Valida la definición contra el catálogo
   filtro (árbol), orden,                 Aplica filas (módulo) y columnas (catálogo)
   agrupación, cursor                     Traduce a SQL con índices; devuelve filas,
                                          conteo por grupo y cursor
4. Dibuja lista, tabla, tablero…
5. Edita o arrastra       ─────────────►  Comando del módulo; devuelve el registro o el error de regla
```

- **Paginación por cursor**, no por número de página: estable aunque entren registros nuevos.
- **Totales:** el conteo exacto de grupos chicos se calcula; en listados grandes se muestra
  aproximado.
- **Qué componente dibuja la grilla** (propio, TanStack Table, AG Grid) es decisión del front. Esta
  base fija el contrato y las reglas, no el componente.
- **Tiempo real:** opcional; si existe, el front recibe eventos del módulo y vuelve a pedir la página.

---

## Niveles de complejidad

| Nivel | Qué incluye | Complejidad |
|---|---|---|
| 1 | Listados fijos por pantalla, filtros simples | Baja |
| 2 | Opciones de presentación, Y/O, agrupar, tablero | Media |
| 3 | Vistas guardadas y compartidas | Media |
| 4 | Campos configurables como columnas, filtros y grupos | Media-alta: índices, cambios de tipo |
| 5 | Columnas calculadas, de entidades relacionadas, fórmulas | Alta: rendimiento, recálculo, permisos cruzados |
| 6 | Entidades creadas por el usuario (base de datos no-code) | Muy alta: es otro producto |

**Recomendación:** diseñar hasta el nivel 4 desde el inicio y acotar el 5 a campos calculados que
define el producto. El nivel 6 se decide como producto, no como mejora de una grilla.

---

## Qué declara cada módulo

| Módulo | Entidades | Vistas que ofrece | Campos sensibles |
|---|---|---|---|
| Issues | Issue, proyecto | Lista, tabla, tablero, calendario y gráfico para issues; línea de tiempo para proyectos | Ninguno en el núcleo |
| RRHH | Empleado, solicitud, contrato | Tabla y calendario; tablero para solicitudes | Remuneración, documentos, salud |
| Logística | Producto, movimiento, orden de compra | Tabla; tablero para órdenes por estado | Costos |
| POS | Venta, cierre de caja | Tabla | Diferencias de caja |

El catálogo de issues está en
[issues-knowledge › schema](../issues-knowledge/schema/README.md); el de los demás módulos se escribe
al llevarlos al motor.

---

## Referentes y fuentes

- **Salesforce:** List Views y Object Manager: vistas por objeto, compartidas por grupo, seguridad por
  campo (field-level security).
- **Odoo:** vistas lista, kanban, calendario y gantt declaradas por modelo; filtros guardados.
- **Linear:** vistas de lista y tablero con opciones de presentación y vistas guardadas por persona,
  equipo y organización.
- **Jira:** filtros guardados con permisos de compartir; listas, tableros, línea de tiempo y
  calendario.
- **Notion y Airtable:** bases de datos con vistas sobre los mismos datos; referentes del nivel 6.
- **OWASP API Security Top 10:** autorización a nivel de propiedad (API3), que aquí es la seguridad
  por columna.
