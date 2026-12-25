# Patrones de diseño

Decisiones que se repiten en cualquier sistema serio de gestión de trabajo, con su porqué. Sirven como
checklist al revisar un diseño: si un requerimiento rompe uno de estos patrones, debe justificar por
qué. Los que el esquema puede hacer cumplir están implementados y probados en [schema/](schema/README.md).
Los de identidad, autorización y eventos están en
[plataforma-knowledge › patrones.md](../plataforma-knowledge/patrones.md).

## 1. El issue es la unidad central de ejecución

Bugs, tareas, solicitudes e incidentes son el mismo modelo con tipos distintos. Una tarea es un tipo de
issue, no una entidad aparte; una épica es un proyecto; una iniciativa agrupa proyectos. Lo ejecutable
siempre es un issue.

**Por qué:** un solo modelo da un solo flujo, un solo historial y métricas comparables. Sistemas
paralelos para tareas, bugs y solicitudes duplican reglas y nadie ve el trabajo completo. Una épica
necesita fechas, responsable y estado propios, cosas que un issue padre no tiene.

## 2. El núcleo no nombra ningún dominio; las plantillas lo configuran

El motor conoce issues, estados con categoría, transiciones, resoluciones con clase, aprobaciones,
campos configurables y SLA. «Bug», «pull request» o «vacaciones» solo existen en las plantillas, que
son datos ([plantillas.md](plantillas.md)). Una plantilla elige del catálogo del motor; no le agrega
reglas que el motor no tenga.

**Por qué:** es el patrón de Atlassian y ServiceNow: un motor sirve a todas las áreas sin duplicarse.
Si el núcleo conoce un dominio, el segundo dominio obliga a reescribirlo.

## 3. Las extensiones se conectan por eventos; el núcleo no depende de ellas

Releases, integración con Git y CI/CD, portal para externos y activos son módulos opcionales con sus
tablas en un esquema propio. Ellas apuntan al núcleo; el núcleo no tiene llaves foráneas hacia ellas.

**Por qué:** ninguna área carga con lo que no usa, y una extensión se activa o se retira sin migrar el
núcleo.

## 4. Los estados tienen nombre configurable y categoría fija

Cinco categorías: backlog, sin iniciar, en curso, terminado y cancelado. Cada estado pertenece a una.
Métricas, políticas y reglas del motor usan la categoría, nunca el nombre. El issue guarda una copia de
la categoría para filtrar y medir sin joins.

**Por qué:** cada equipo nombra sus estados como quiere sin romper los reportes; un issue que cambia
de equipo o de workflow se mapea por categoría.

## 5. El estado solo cambia por una transición explícita

No hay un campo «estado» editable: el estado cambia por comandos con nombre (aceptar, iniciar, enviar
a revisión) que solo existen si el workflow los declara. No hay atajos: «aceptar e iniciar» son dos
comandos. El workflow se guarda como datos y cada versión publicada es inmutable. Detalle en
[workflow.md](workflow.md).

**Por qué:** reglas como «nadie se salta la revisión» solo se garantizan si el camino es explícito y
ninguna edición genérica puede rodearlo. Leer el workflow como datos desde el primer día permite
abrir la configuración por equipo sin reescribir el motor.

## 6. Estado y resolución son cosas distintas; la resolución tiene clase

El estado dice dónde está el issue; la resolución, cómo terminó. Toda resolución es de éxito (se hizo
el trabajo) o de no éxito (duplicado, no se hará, obsoleto). Entrar a terminado o cancelado exige
resolución de la clase correcta y salir la limpia. El éxito solo se alcanza pasando por un paso de
validación: revisión o aprobación, según la plantilla.

**Por qué:** «cerrado» no es «hecho». Si cualquier cierre cuenta como entregado, el throughput mide
cuánto se descarta. Es la misma idea que el motivo de cierre de GitHub (completado o no planificado).

## 7. El bloqueo es una condición derivada, no un estado

Un issue bloqueado sigue en su estado; el bloqueo se deriva de una relación «bloquea» desde un issue
abierto, con motivo y fecha. Cuando el bloqueante termina, el bloqueo desaparece solo. El bloqueo
avisa, no impide transiciones.

**Por qué:** un estado «Bloqueado» borra dónde estaba el trabajo, no dice qué lo bloquea ni desde
cuándo, y obliga a alguien a acordarse de sacarlo. Una etiqueta «blocked» tiene los mismos problemas.

## 8. Aggregates pequeños; lo que cruza aggregates va por eventos

Issue, relación, comentario y workflow son aggregates separados que se referencian por ID. Una
transacción modifica un aggregate y guarda su evento en el outbox. Cerrar el último hijo no cierra al
padre en la misma transacción: una política reacciona al evento. La excepción documentada es crear una
relación, que lee el grafo para detectar ciclos con bloqueo sobre los dos issues. Detalle en
[dominio.md](dominio.md#aggregates-y-límites-transaccionales).

**Por qué:** es la recomendación de Vaughn Vernon para evitar conflictos cuando varias personas editan a
la vez: comentar nunca bloquea al issue y las transacciones son cortas.

## 9. Las invariantes viven en el aggregate; las políticas reaccionan y usan los mismos comandos

Una invariante se comprueba en cada comando y, si falla, no hay cambio ni evento. Una política
(cancelar por falta de respuesta, avisar de un desbloqueo) escucha eventos o el paso del tiempo y,
cuando cambia algo, ejecuta un comando con actor «sistema» que pasa por las mismas condiciones y
validadores que una persona. Ninguna política cierra un issue como éxito.

**Por qué:** una automatización que escribe el estado directo se salta las reglas y deja un historial
que no se puede explicar.

## 10. Prioridad, severidad y orden son datos distintos

La prioridad es el orden de atención frente a otros issues; la severidad, la gravedad técnica (solo en
bugs e incidentes); el orden del backlog, cuál va primero entre iguales. La prioridad es manual, o se
deriva de impacto × urgencia si se adopta la matriz de ITIL, pero nunca se editan los tres a la vez.

**Por qué:** un bug grave en un módulo que nadie usa puede ser poco prioritario; dos issues P1 igual
necesitan un orden. Cuatro campos libres terminan contradiciéndose.

## 11. Nadie aprueba su propio trabajo

En un paso de revisión, quien trabajó el issue no lo aprueba: ni el admin, ni un agente. El reviewer
es una persona con permiso de revisión. La aprobación es otro tipo de paso: autoriza una solicitud o
un cambio antes de hacerlo, con aprobador por regla y resultado registrado, y no tiene esa restricción.

**Por qué:** es la separación de funciones que exige cualquier marco de control interno. Mezclar
revisión y aprobación obliga a que el solicitante no pueda atender su propia solicitud aprobada, o a
que el autor pueda validar su propio trabajo.

## 12. La interfaz pregunta qué se puede hacer; no replica las reglas

El backend devuelve las transiciones disponibles para cada issue y usuario. La interfaz oculta lo que
el usuario no tiene permiso de hacer y deshabilita, con el motivo, lo que le falta cumplir. Los datos
que pide un validador se piden antes de ejecutar. Detalle en [ux.md](ux.md#transiciones-y-permisos-en-la-interfaz).

**Por qué:** si las reglas viven en dos lugares, discrepan; una regla nueva no debe obligar a tocar el
frontend.

## 13. La planificación organiza; nunca cambia el estado del issue

Ciclos, proyectos, hitos, iniciativas y releases referencian issues. Entrar o salir de un ciclo, cerrar
un ciclo o revertir un release no cambia el estado de ningún issue. Staging y producción son datos del
release, no estados del issue. Detalle en [planificacion.md](planificacion.md).

**Por qué:** el issue termina cuando se valida; el despliegue es de un conjunto de cambios. Si el
sprint fuera un atributo del issue, el historial de compromisos se pierde al moverlo.

## 14. Las fechas del ciclo de vida las fija el motor

Inicio, resolución y última transición se derivan de la categoría del estado al transicionar. El
usuario no las edita. Al reabrir, la fecha de inicio se conserva y la de resolución se limpia.

**Por qué:** si las fechas se editan, las métricas de flujo miden lo que alguien escribió. Conservar el
inicio hace que el cycle time incluya el retrabajo, que es parte del costo real.

## 15. Todo comando lleva la versión esperada y es idempotente

Cada comando indica la versión del issue que vio quien lo envía; si cambió, se rechaza por conflicto
en lugar de pisar el cambio del otro. Un comando repetido con el mismo identificador de petición se
aplica una sola vez.

**Por qué:** dos personas editan el mismo issue, y las redes reintentan. Sin versión, gana el último
que guarda; sin idempotencia, un reintento dispara dos eventos.

## 16. Configurable de un catálogo, nunca con código

Condiciones, validadores, acciones de transición, políticas y reglas de automatización se eligen de
catálogos que el producto mantiene. Un equipo ajusta parámetros (plazos, campos obligatorios), no
escribe scripts. Los campos personalizados son JSON validado contra un esquema, no un modelo libre.

**Por qué:** seguridad, pruebas y actualizaciones controladas. Los scripts libres por cliente vuelven
imposible probar o actualizar el producto.

## 17. Automatización, IA y agentes pasan por los mismos comandos

Una regla, un modelo o un agente cambia un issue igual que una persona: con permisos, condiciones,
validadores y evento, y con su actor registrado. La IA sugiere y la persona decide; un agente es un
miembro con identidad, dueño y permisos propios, y nunca aprueba ni libera. Detalle en
[automatizacion-e-ia.md](automatizacion-e-ia.md).

**Por qué:** lo que no pasa por las reglas no se puede auditar ni revocar, y una sugerencia aplicada
sola convierte cada error del modelo en un cambio real.

## 18. Se mide el sistema, no a las personas

Los tiempos se reportan en percentiles sobre categorías; toda métrica de velocidad se muestra junto a
una de calidad; no hay rankings de personas. La velocidad es del equipo. Detalle en
[metricas-y-sla.md](metricas-y-sla.md#uso-responsable).

**Por qué:** ley de Goodhart: si se premia cerrar rápido, se parten issues y se cierran sin validar.

## 19. El mínimo viable es un subconjunto del modelo completo

Aunque el MVP no tenga editor de workflows, el workflow ya es datos versionados; aunque no use
releases, el issue ya termina en Hecho y el release es aparte; aunque no muestre métricas, el historial
ya registra cada cambio de categoría; aunque haya un solo equipo, el issue ya tiene equipo dueño.

**Por qué:** así cada mejora es aditiva. Las migraciones siguen
[plataforma-knowledge › patrones.md › 16](../plataforma-knowledge/patrones.md#16-las-migraciones-son-expand--contract-y-se-orquestan-por-tenant).

**Lo que sí es difícil de deshacer** y conviene decidir bien desde el inicio:
- el estado como campo editable, o un estado «Bloqueado»;
- estados sin categoría, o el cierre sin resolución con clase;
- workflow escrito en código en vez de datos;
- el sprint o el release como campo del issue;
- historial que no registra valor anterior, valor nuevo y actor;
- un núcleo que conoce el dominio de su primer cliente.

## 20. Cada contenedor responde una sola pregunta y es una entidad propia

El equipo responde de quién es el trabajo; el proyecto y la iniciativa, para qué resultado; el ciclo y
el release, cuándo. Cada uno es una tabla con su ciclo de vida y sus funciones. El issue vive siempre en
un equipo; el proyecto lo agrupa sin moverlo y pertenece al menos a un equipo. Detalle en
[planificacion.md › Contenedores](planificacion.md#contenedores).

**Por qué:** una sola tabla con una «categoría» que oculta campos es la señal clásica de dos conceptos
mezclados. Si un contenedor no trae funciones propias (salud, hitos, cierre, cruzar equipos), la gente
usa el más simple y el otro queda vacío. Un proyecto permanente es un equipo mal nombrado.
