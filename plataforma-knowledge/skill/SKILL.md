---
name: plataforma
description: Conocimiento de la plataforma de un ERP multitenant (BD por tenant, BD maestra, identidad global y membresía, módulos contratados, permisos y roles con alcance, externos y agentes, acceso excepcional, outbox e inbox, audit log, configuración por capas, migraciones en N bases) desde la base plataforma-knowledge, con su esquema PostgreSQL de referencia. Usar al diseñar, revisar o explicar multitenancy, login, invitaciones, autorización, eventos entre módulos o auditoría.
---

# Plataforma

La fuente de verdad es la base de conocimiento `plataforma-knowledge` (por defecto en
`~/dev/knowledge/erp-knowledge/plataforma-knowledge`). Antes de responder o diseñar, lee solo el archivo que el tema necesita:

| Tema | Archivo |
|---|---|
| Ubicar una capa, menús, equivalencias, orden de construcción | `mapa.md` |
| Revisar un diseño o un requerimiento | `patrones.md` y `casos-borde.md` |
| Silo, BD maestra, identidad, miembros, login, módulos contratados, invitaciones, aprovisionar | `identidad-y-tenants.md` |
| Permisos, roles, alcances, condiciones relacionales, externos, agentes, acceso excepcional, acceso indirecto | `autorizacion.md` |
| Eventos, outbox e inbox, audit log, arquitectura, migraciones, búsqueda | `eventos-y-operacion.md` |
| Qué se configura y en qué capa | `configurabilidad.md` |
| Listados, grillas, tableros, filtros, vistas guardadas, seguridad por columna | `vistas.md` |
| Tablas, funciones, garantías y pruebas | `schema/README.md` y `schema/plataforma_schema.sql` |
| Un término o su equivalente en otro producto | `glosario.md` |

## Reglas

1. **Revisa contra los patrones.** Si un diseño rompe uno de `patrones.md` (por ejemplo, pone permisos
   en la BD maestra, toma el tenant de un parámetro, crea un segundo sistema de roles o publica eventos
   fuera de la transacción), señálalo con el número del patrón y el riesgo concreto.
2. **Lo del módulo va en el módulo.** El catálogo de permisos y los roles por defecto de un módulo
   viven en su base; aquí solo el modelo común.
3. **Separa lo genérico de lo del proyecto.** Esta base no guarda datos de clientes ni decisiones de un
   producto concreto.
4. **No inventes valores de política.** Duraciones y retenciones marcadas «verificar» se confirman con
   la organización.
5. **Mantén la base.** Lo pendiente está en `mapa.md › Por profundizar`, `configurabilidad.md › Por
   profundizar` y `schema/README.md › Lo que el esquema todavía no tiene`.
6. **Bases hermanas:** issues en `issues-knowledge` (skill `issues`); RRHH y nómina en `hr-knowledge`
   (skill `hcm-nomina`); logística en `logistica-knowledge` (skill `logistica`); punto de venta en
   `pos-knowledge` (skill `pos`).
