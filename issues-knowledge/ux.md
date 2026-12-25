# UX

Cómo se traducen el dominio, el workflow y los permisos a una experiencia: navegación, pantallas,
detalle, creación, triage, comportamiento ante reglas y errores. No define estilos ni componentes:
eso es del sistema de diseño.

## Índice

1. [Principios](#principios)
2. [Arquitectura de información](#arquitectura-de-información)
3. [Pantallas](#pantallas)
4. [Detalle del issue](#detalle-del-issue)
5. [Crear, triage y edición rápida](#crear-triage-y-edición-rápida)
6. [Transiciones y permisos en la interfaz](#transiciones-y-permisos-en-la-interfaz)
7. [Búsqueda, filtros, vistas y teclado](#búsqueda-filtros-vistas-y-teclado)
8. [Estados de la interfaz](#estados-de-la-interfaz)
9. [Accesibilidad e internacionalización](#accesibilidad-e-internacionalización)
10. [Referentes y fuentes](#referentes-y-fuentes)

---

## Principios

| Principio | Qué evita |
|---|---|
| La interfaz refleja el dominio | Botones que prometen acciones que el backend rechaza |
| Crear toma segundos; lo opcional se completa después | Formularios largos que desaniman a reportar |
| Editar sin salir del contexto: inline, en lote, con teclado | Abrir el detalle para cambiar un campo |
| Lo que requiere mi atención se ve primero | Buscar en el tablero qué me toca |
| Mismos datos y reglas en tablero, lista y detalle | Que un issue se mueva en una vista y no en otra |
| Nada se pierde: borradores, filtros y posición | Rehacer trabajo al cambiar de pantalla |
| Explicar el porqué cuando algo no se puede | Botones deshabilitados sin motivo |

Se apoyan en las heurísticas de Nielsen y en WCAG 2.2 AA. El vocabulario de la interfaz viene de la
plantilla del equipo («solicitud», «agente», «mesa»); el modelo no cambia.

---

## Arquitectura de información

Por a quién le importa el trabajo, no por tipo de objeto.

| Nivel | Entradas |
|---|---|
| Siempre disponible | Crear rápido, paleta de comandos, búsqueda global, notificaciones |
| Lo mío | Inbox, Mis issues, Mis revisiones (y Mis aprobaciones si alguna plantilla las usa) |
| Mi equipo | Triage, Lista, Tablero, Ciclos, Vistas del equipo |
| Organización | Proyectos, Iniciativas, Métricas, Equipos, Administración |
| Detalle | Panel lateral desde cualquier vista, o página con URL propia (`SOP-1024`) |

Un usuario en varios equipos los ve como entradas separadas. Los equipos van como árbol en la
navegación porque son permanentes y se trabaja dentro de ellos a diario; los proyectos van como lista
de los que el usuario sigue o son de sus equipos, porque cruzan equipos y terminan. La organización solo muestra lo que sus
permisos le dejan leer; Administración aparece solo para quien la puede usar.

---

## Pantallas

| Pantalla | Pregunta que responde | Contenido clave | Mínimo viable |
|---|---|---|---|
| Inbox | ¿Qué cambió que me importa? | Notificaciones agrupadas por issue; leer, posponer, abrir | Sí |
| Mis issues | ¿Qué tengo que hacer? | Asignados por categoría; bloqueados marcados | Sí |
| Mis revisiones | ¿Qué tengo que validar? | En revisión donde soy reviewer, con antigüedad | Sí |
| Triage | ¿Qué llegó y qué hago? | Backlog del equipo; aceptar, rechazar, pedir info, asignar en un paso | Sí |
| Lista | ¿Qué hay en el equipo? | Tabla con filtros, orden, agrupación, edición inline y en lote | Sí |
| Tablero | ¿Cómo fluye el trabajo? | Columnas por estado; arrastre solo a transiciones válidas; WIP | Sí |
| Detalle | ¿Qué es y qué pasó? | Ver abajo | Sí |
| Ciclos | ¿Qué comprometimos y cómo vamos? | Issues del ciclo, avance, arrastrados | Después |
| Proyectos e iniciativas | ¿Cómo avanzan los resultados? | Avance, fechas, salud | Después |
| Métricas | ¿Cómo está el flujo? | [metricas-y-sla.md](metricas-y-sla.md#paneles-por-rol) | Después |
| Administración | ¿Cómo está configurado? | Equipos, miembros, roles, catálogos, plazos, audit log | Básica |

Lista y tablero son dos vistas de la misma consulta: comparten filtros y selección.

---

## Detalle del issue

| Zona | Contenido |
|---|---|
| Cabecera | Clave, equipo, proyecto, título, botón de estado |
| Contenido | Descripción según la plantilla del tipo, criterios de aceptación, sub-issues, relaciones y bloqueos, una sola línea de tiempo de actividad y comentarios, caja de comentario con menciones |
| Propiedades | Assignee, reviewer, prioridad, severidad, tipo, proyecto, ciclo, etiquetas, fecha límite, campos del tipo; fechas derivadas, reporter, watchers y resolución en solo lectura |

- El botón de estado lista las transiciones disponibles con el nombre del comando («Enviar a
  revisión»), no el del estado destino.
- Actividad y comentarios en una sola línea de tiempo: se ve qué se dijo cuando cambió algo.
- Fechas derivadas en solo lectura: las fija el motor.
- Si está bloqueado, un aviso bajo la cabecera nombra el bloqueante y desde cuándo; si el bloqueante
  no es visible, dice «Issue sin acceso».

---

## Crear, triage y edición rápida

**Crear rápido.** Un atajo abre un modal con título, tipo y equipo (el de la vista actual). Al elegir
el tipo aparece su formulario; solo lo obligatorio bloquea el guardado. Nace en el estado inicial;
quien tiene `triage` puede marcar «aceptar al crear», que ejecuta T01 como comando aparte.
Borrador automático, aviso de duplicados al escribir el título, crear varios seguidos.

**Triage en un paso.** Un issue a la vez con las decisiones a la mano: aceptar (con assignee y
prioridad), pedir información, rechazar (con resolución) o marcar duplicado (buscando el original).
Al decidir, pasa al siguiente.

| Dónde | Edición rápida |
|---|---|
| Lista | Clic en una celda; selección múltiple |
| Tablero | Arrastrar ejecuta la transición |
| En lote | Cada issue con sus reglas; los que fallan se informan uno por uno y el resto se aplica |
| Teclado | A asignar, P prioridad, L etiquetas, S estado |

---

## Transiciones y permisos en la interfaz

La interfaz pregunta al backend qué acciones están disponibles para cada issue y usuario
(`fn_available_transitions` en el esquema) y muestra solo eso; no replica reglas
([patrones.md › 12](patrones.md#12-la-interfaz-pregunta-qué-se-puede-hacer-no-replica-las-reglas)).

| Situación | Qué se muestra |
|---|---|
| Nunca podría hacerlo (le falta el permiso) | Oculta |
| Podría, pero falta algo que él puede cumplir (criterios, reviewer) | Deshabilitada, con el motivo y el enlace para resolverlo |
| Podría, pero depende de otra persona (solo el reviewer aprueba) | Deshabilitada, con el motivo |

- **Tablero:** al arrastrar, las columnas que no son destino válido se atenúan. Si la transición
  pide datos, se abre un panel; cancelarlo devuelve la tarjeta.
- **Validadores como formulario:** los datos se piden antes de ejecutar; el error del backend es
  respaldo, no guía.
- **Irreversibles:** cancelar y archivar piden confirmación con el efecto concreto. Las demás no: se
  deshacen con la transición inversa.

---

## Búsqueda, filtros, vistas y teclado

- **Búsqueda global:** clave exacta (abre directo, también claves viejas tras mover de equipo), texto
  en título, descripción y comentarios, proyectos y personas. Solo lo que el usuario puede leer.
- **Filtros con chips** (campo, operador, valor), sin lenguaje de consulta al inicio. Atajos: «yo»,
  «sin asignar», «esta semana».
- **Vistas guardadas:** filtro, orden, agrupación y modo; personales por defecto, publicables al
  equipo por su líder. La URL refleja el filtro. Las da el motor común de plataforma
  ([plataforma-knowledge › vistas.md](../plataforma-knowledge/vistas.md)); issues declara su catálogo
  de campos y qué vistas ofrece: lista, tabla, tablero, calendario y gráfico para issues, y línea de
  tiempo para proyectos. Arrastrar en el tablero es una transición, nunca un cambio de celda.
- **Paleta de comandos** (Ctrl/Cmd + K): las mismas acciones que el botón de estado. Atajos: C crear,
  / buscar, J/K navegar, Enter abrir, ? ayuda.

---

## Estados de la interfaz

Una pantalla no está terminada sin estos casos.

| Caso | Comportamiento |
|---|---|
| Vacío | Explica qué irá ahí y ofrece la acción para empezar |
| Sin resultados | Dice qué filtro deja todo fuera y ofrece limpiarlo |
| Cargando | Esqueleto con la forma del contenido |
| Error de red | El cambio queda pendiente y se reintenta, con el mismo identificador de petición |
| Rechazo del backend | Se revierte y se muestra el motivo, a partir del código de error |
| Conflicto de versión | Se muestran los cambios del otro y se ofrece reaplicar los propios |
| Cambio de otro usuario en tiempo real | Se refleja sin recargar; si afecta lo que edito, se avisa |
| Sin tiempo real | Todo funciona; se actualiza al volver |

Actualización optimista solo en cambios simples (asignar, etiquetar, mover); las transiciones que
piden datos esperan la respuesta.

---

## Accesibilidad e internacionalización

- Todo lo que se arrastra tiene alternativa sin arrastre (WCAG 2.2, 2.5.7).
- Teclado completo con foco visible; atajos de una tecla desactivables (2.1.4).
- Estado, prioridad y bloqueo no se comunican solo con color.
- Cambios en tiempo real anunciados sin mover el foco; contraste 4.5:1 y 3:1.
- Textos externalizados, español como base; fechas en UTC y mostradas en la zona del usuario; los
  nombres que configura la organización se muestran como ella los escribió.
- Móvil: web adaptable acotada a inbox, detalle y comentarios. Una sola densidad al inicio.

---

## Referentes y fuentes

| Referente | Qué se toma | Qué no |
|---|---|---|
| Linear | Navegación por equipo e inbox, paleta, atajos, triage | Transiciones libres en el tablero |
| Jira | Pantallas de transición que piden datos antes | Formularios de creación largos |
| GitHub Issues | Plantillas de creación, URL como filtro | Ciclo abierto/cerrado |
| Nielsen, WCAG 2.2 AA | Prevención de errores, consistencia, alternativas al arrastre | — |

- [W3C: WCAG 2.2](https://www.w3.org/TR/WCAG22/)
- [Nielsen Norman Group: 10 heurísticas](https://www.nngroup.com/articles/ten-usability-heuristics/)
