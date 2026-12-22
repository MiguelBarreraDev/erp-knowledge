# plataforma-knowledge

Base de conocimiento de lo transversal a un ERP multitenant: identidad y tenants, módulos contratados,
autorización (permisos, roles con alcance, externos, agentes, acceso excepcional), eventos, auditoría,
configuración, vistas y operación con una base de datos por tenant. Todo módulo del ERP se apoya en ella. Es
independiente de cualquier producto o cliente.

Es hermana de [issues-knowledge](../issues-knowledge/README.md), [hr-knowledge](../hr-knowledge/README.md),
[logistica-knowledge](../logistica-knowledge/README.md) y [pos-knowledge](../pos-knowledge/README.md), y
sigue sus mismas reglas. Para cada una es el nivel 0 de su mapa.

## Qué hay

| Archivo | Para qué sirve | Léelo cuando… |
|---|---|---|
| [mapa.md](mapa.md) | Capas en orden de dependencia, menús, equivalencias, orden de construcción | Empiezas, o necesitas ubicar algo |
| [patrones.md](patrones.md) | Diecinueve decisiones transversales y su porqué | Tomas una decisión de arquitectura o revisas un diseño |
| [identidad-y-tenants.md](identidad-y-tenants.md) | Silo, BD maestra y de tenant, identidad y membresía, login, módulos contratados, invitaciones, aprovisionamiento | Diseñas el alta de clientes, usuarios o el login |
| [autorizacion.md](autorizacion.md) | Modelo RBAC + relaciones, orden de decisión, alcances, cómo registra un módulo sus permisos, externos y agentes, acceso excepcional, acceso indirecto, auditoría | Defines permisos de un módulo o revisas un acceso |
| [eventos-y-operacion.md](eventos-y-operacion.md) | Contrato de eventos, outbox e inbox, tres registros, arquitectura, migraciones en N bases, búsqueda | Integras módulos, migras o escalas |
| [configurabilidad.md](configurabilidad.md) | Capas de configuración y lo decidido (esqueleto) | Haces algo configurable |
| [vistas.md](vistas.md) | Motor común de listados: catálogo de campos, tipos de vista, filtros, vistas guardadas, seguridad por columna, edición por comandos | Diseñas un listado, una grilla o un tablero en cualquier módulo |
| [casos-borde.md](casos-borde.md) | Checklist de situaciones difíciles y cómo se tratan | Revisas un diseño o un spec |
| [schema/](schema/README.md) | Esquema PostgreSQL de referencia en dos partes (maestra y tenant) y sus pruebas | Necesitas el modelo de datos concreto |
| [glosario.md](glosario.md) | Términos y su equivalente en Microsoft, Salesforce, Atlassian y AWS | Una palabra no te queda clara |
| [skill/SKILL.md](skill/SKILL.md) | Instrucciones para que un agente use esta base | Configuras Claude, Cursor u otro agente |

## Reglas para que crezca sin desordenarse

1. **Un dato vive en un solo archivo.** Lo propio de un módulo (su catálogo de permisos, sus roles)
   vive en la base del módulo; aquí solo el modelo común.
2. **Cada recomendación tiene fuente:** estándar (NIST, OWASP, RFC, OIDC) o práctica documentada de un
   referente, con el problema que resuelve.
3. **Nada de clientes ni de proyectos.** Las decisiones de un producto concreto viven en su repo.
4. **Se actualiza, no se acumula:** lo nuevo va al archivo que corresponde; no se numeran decisiones.
5. **Lo que el esquema puede comprobar, lo prueba** en `schema/pruebas/`.
6. **Lo que no se sabe se marca** como «verificar» o «por profundizar».

## Cómo usarlo

- **Para estudiar:** sigue el orden de `mapa.md` › «Orden de estudio».
- **Para un módulo nuevo:** registra su módulo, alcances, permisos y roles como en
  [autorizacion.md › Cómo registra un módulo lo suyo](autorizacion.md#cómo-registra-un-módulo-lo-suyo).
- **Para revisar un diseño:** `patrones.md` y `casos-borde.md`.
- **Con agentes:** instala la skill de `skill/SKILL.md`.

## Relación con las bases hermanas

- **issues-knowledge:** el primer módulo construido sobre este modelo; su esquema se carga encima de
  la parte B y sirve de ejemplo de registro de permisos, alcances y roles.
- **hr-knowledge, logistica-knowledge, pos-knowledge:** su nivel 0 «Plataforma» remite aquí. Sus
  patrones propios (libro mayor, lo hecho no se edita) se mantienen en cada base.

## Aviso

Los valores de partida de `platform_setting` (duración del acceso excepcional, vigencia de
invitaciones, retención del audit log) no son estándares: confírmalos con la política de seguridad y
las obligaciones legales de cada organización.
