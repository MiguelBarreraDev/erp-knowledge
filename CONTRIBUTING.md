# Cómo se crea una base nueva

Una base pasa de «quiero construir X» a un diseño fundamentado antes de escribir código: primero cómo
se construye X profesionalmente, sin sesgo de producto; después, fuera de este repo, la aplicación al
producto real.

## Reglas

1. **Todo general y transferible.** Nada de clientes, proyectos ni decisiones de un producto concreto:
   eso vive en el repo o la wiki del producto.
2. **Cada recomendación con fuente verificable:** estándar (ISO, ITIL, NIIF, OWASP, NIST, W3C, normativa),
   práctica documentada de un referente o principio reconocido (DDD, Kanban, Scrum). Nunca «porque otro
   producto lo tiene»: se dice qué problema resuelve.
3. **Se separa** el consenso o estándar de la recomendación propia. Material externo se contrasta, no se
   copia.
4. **Se estudian las decisiones** detrás de los referentes, no su lista de funciones.
5. **Lo que no se sabe** se marca «verificar» o «por profundizar», con la pregunta concreta.
6. **Un dato vive en una sola base.** Lo que pertenece a otra se enlaza con ruta relativa; lo
   transversal (tenants, permisos, eventos) va a `plataforma-knowledge`.

## Proceso

1. **Guía base:** alcance, capas en orden de dependencia, dominio resumido, fases con su condición de
   avance y mínimo viable, referentes. Se vuelca en `README.md` y `mapa.md`.
2. **Profundizaciones,** una a la vez y ordenadas por dependencia. El dominio va siempre primero, en ocho
   piezas: lenguaje ubicuo, context map, aggregates y límites transaccionales, invariantes y políticas,
   ciclos de vida con categoría, casos de uso, eventos, decisiones. Las demás según el módulo: ciclos de
   vida y reglas, UX, datos, permisos, integraciones, configurabilidad, métricas, automatización y las
   propias del dominio (motor de cálculo, partida doble…).
3. **Revisión transversal** de cada diseño: historial, auditoría y logs separados · estado con
   categoría y separado del resultado · concurrencia optimista, outbox e idempotencia · borrado lógico y
   retención · aislamiento de tenants y configuración por alcance · permisos por recurso, acción y
   alcance, incluido el acceso indirecto · contratos versionados y migraciones sin downtime · qué no se
   posterga del mínimo viable.
4. **Aplicación al producto:** contrastar el producto con la base y decidir con su realidad. Fuera de
   este repo.

## Formato

Las sesiones de estudio producen borradores largos; en el repo se condensan al formato de las bases
hermanas. No se guardan documentos por sesión ni se numeran decisiones (ADR): una decisión es un patrón
con su porqué.

| Archivo | Contenido |
|---|---|
| `README.md` | Qué es, tabla «Qué hay», reglas, cómo usarlo, bases hermanas, aviso |
| `mapa.md` | Capas en orden de dependencia, detalle con sus tablas, menús, equivalencias con el mercado, orden de estudio, fases, «Por profundizar» |
| `patrones.md` | Decisiones numeradas (`## N. Título`) con **Por qué:** |
| Un archivo por área | Lo que la profundización dejó, condensado |
| `ux.md` | Pantallas, flujos y estados de la interfaz |
| `casos-borde.md` | Tablas «Situación / Tratamiento esperado»; ✔ si una prueba lo cubre |
| `glosario.md` | Términos y equivalencias con los productos de referencia |
| `schema/` | SQL ejecutable (PostgreSQL 15+, `[MVP]` / `[F2]`), `README.md` con secciones, diagrama ER, «Cargarlo y probarlo» con el resultado esperado y su fecha, códigos que hace cumplir, «Lo que el esquema todavía no tiene», y `pruebas/` |
| `skill/SKILL.md` | Frontmatter `name` y `description`, tabla Tema → Archivo, reglas |
| `.gitignore` | El mismo que las bases hermanas |

Al terminar: agrega la base y su skill a la tabla y al bucle de instalación del `README.md` raíz,
verifica enlaces y anclas, y corre las pruebas del esquema.
