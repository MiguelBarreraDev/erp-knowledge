# Configurabilidad

Esqueleto: qué se configura, en qué capa y con qué límites, para cualquier módulo del ERP. Lo decidido
está escrito; lo demás está marcado «por profundizar».

## Capas

([patrones.md › 15](patrones.md#15-la-configuración-tiene-capas-con-dueño))

| Capa | Qué define | Dueño | Ejemplo |
|---|---|---|---|
| Producto | Catálogos, límites y valores de partida que trae el software | El proveedor, por migración | Categorías de estado, catálogo de validadores, permisos |
| Tenant | Políticas de la organización | Admin del tenant | Duración máxima del acceso excepcional, vigencia de invitaciones, retención del audit log |
| Módulo y alcance | Ajustes dentro de lo que el tenant permite | Responsable del alcance | Plazos de políticas de un equipo, calendario de un almacén |
| Usuario | Preferencias | La persona | Idioma, zona horaria, notificaciones |

Cada capa solo ajusta lo que la anterior le permite. Todo cambio de configuración del tenant o de un
alcance queda en el audit log.

## Lo decidido

1. **El comportamiento configurable es dato, no código.** Workflows, tipos, campos y políticas se
   guardan en tablas que el motor lee; habilitar la edición es abrir una pantalla, no reescribir.
2. **Se elige de un catálogo.** Condiciones, validadores, acciones y políticas tienen códigos que trae
   el producto; no hay scripts por cliente. Un elemento nuevo se agrega al producto.
3. **Los catálogos de valores son tablas** (tipos, estados, resoluciones, prioridades): se filtran y
   relacionan. Lo que se lee completo y se valida contra un esquema (definición de un formulario,
   condiciones de una transición) va en `jsonb`.
4. **Campos configurables validados con JSON Schema**, en un subconjunto acotado (tipos, `enum`,
   `required`), al guardar.
5. **Versionado inmutable:** una configuración publicada no se edita; se publica una versión nueva y
   lo que vive con la anterior se migra con un mapeo explícito.
6. **Plantillas:** una configuración completa de un módulo para un caso de uso; aplicarla copia los
   datos al alcance, y cambiar la plantilla después no cambia los alcances existentes.
7. **Valores sin estándar se marcan «verificar»** con su fuente (ver `platform_setting`).

Cómo se muestran y se filtran los datos configurables está en [vistas.md](vistas.md).

## Por profundizar

- Herencia y precedencia exacta entre capas cuando un valor existe en varias.
- Pantalla común de administración y cómo un módulo declara sus ajustes.
- Exportar e importar configuración entre tenants (sandbox → producción).
- Validación de una configuración contra datos existentes antes de publicarla.
- Plantillas creadas por la organización: límites y revisión.
- Feature flags por tenant y su relación con módulos contratados.
