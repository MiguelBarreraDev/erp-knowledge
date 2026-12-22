# Automatización, IA y agentes

Qué se automatiza, con qué mecanismo y con qué límites. Llega al final del orden de construcción, pero
sus límites se fijan desde el inicio para que el núcleo no cambie después
([patrones.md › 17](patrones.md#17-automatización-ia-y-agentes-pasan-por-los-mismos-comandos)).

## Índice

1. [Principios](#principios)
2. [Niveles de automatización](#niveles-de-automatización)
3. [Reglas configurables](#reglas-configurables)
4. [Casos de uso de IA](#casos-de-uso-de-ia)
5. [Agentes](#agentes)
6. [Datos, privacidad y seguridad](#datos-privacidad-y-seguridad)
7. [Evaluación y calidad](#evaluación-y-calidad)
8. [Referentes y fuentes](#referentes-y-fuentes)

---

## Principios

1. **Todo pasa por los mismos comandos:** regla, modelo o agente cambian un issue igual que una
   persona, con condiciones, validadores, permisos y evento.
2. **La IA sugiere; la persona decide:** lo que cambia el estado o compromete a alguien pide
   confirmación, salvo autonomía activada para un caso concreto.
3. **Sobre datos limpios:** categorías estables, historial completo y resoluciones con clase.
4. **Cada actor es identificable:** el historial distingue `member`, `system`, `rule` y `agent`.
5. **Los datos del cliente son del cliente:** no entrenan modelos ni salen de su ámbito sin permiso.

---

## Niveles de automatización

| Nivel | Quién lo define | Qué hace | Control |
|---|---|---|---|
| 1. Políticas | El producto | Reacciones fijas ([workflow.md](workflow.md#políticas)) | Activar y ajustar plazos por equipo |
| 2. Reglas | El equipo | Disparador, condiciones y acciones de catálogo | Registro de ejecuciones; límites contra bucles |
| 3. Sugerencias de IA | El producto, activable por equipo | Clasificación, prioridad, duplicados, resúmenes, borradores | Nada se aplica sin aceptar |
| 4. Agentes | El equipo los habilita | Comandos con identidad y permisos propios | Permisos mínimos, aprobación humana para lo irreversible, auditoría |

Cuanta más autonomía, más permisos acotados, más auditoría y más aprobación humana.

---

## Reglas configurables

«Cuando pasa algo, si se cumplen condiciones, haz estas acciones», sin código (como Jira Automation).

| Parte | Catálogo |
|---|---|
| Disparador | Evento de dominio (creado, transición, comentario, campo cambiado) u horario |
| Condiciones | Tipo, prioridad, etiqueta, equipo, campo, quién lo hizo |
| Acciones | Asignar, etiquetar, cambiar prioridad, ejecutar transición, comentar, crear relacionado, notificar, webhook |

1. Cada acción es un comando con actor `rule`; si falla queda registrado sin romper las demás.
2. Corre con los permisos de quien la creó, nunca más.
3. Sin bucles: no se dispara por un evento propio; las cadenas tienen límite de profundidad.
4. Límite de ejecuciones por regla y periodo.
5. Cada ejecución queda registrada (`automation_run`): disparador, condiciones, acciones, resultado.
6. Se prueba contra un issue existente sin aplicar cambios.

---

## Casos de uso de IA

Ordenados por valor y riesgo. El primero es la detección de duplicados: mayor ahorro en triage con
el menor riesgo, porque solo sugiere.

| Caso | Salida | Autonomía | Cómo se mide |
|---|---|---|---|
| Duplicados | Issues parecidos al crear | Sugerencia antes de guardar | Duplicados evitados; falsos positivos |
| Clasificación | Tipo, equipo, etiquetas | Sugerencia en triage | Aceptación por campo |
| Prioridad | Prioridad con su porqué | Sugerencia en triage | Cambios posteriores |
| Resumen | Estado y decisiones de un hilo | Bajo demanda | Valoración |
| Criterios de aceptación | Lista editable | Sugerencia | Aceptados sin cambios |
| Búsqueda semántica | Issues relevantes | Directo (solo lectura) | Clics en primeros resultados |
| Respuesta sugerida | Borrador para quien atiende | Se edita y envía | Pocas ediciones |
| Creación desde correo o chat | Issue con campos llenos | Se confirma | Creados sin corrección |

Dos capacidades técnicas: embeddings guardados en la BD del tenant (por ejemplo, pgvector) y un modelo
de lenguaje por API, detrás de una capa que permita cambiar de proveedor. Sin modelo propio. La IA
es un complemento que cada organización activa. Las sugerencias quedan en `ai_suggestion` con su
resultado (aceptada, editada, descartada).

---

## Agentes

Un agente es software que trabaja issues, interno o externo (por ejemplo, un agente de código que
prepara un PR). Es un miembro de tipo `agent` de la plataforma
([autorizacion.md](../plataforma-knowledge/autorizacion.md#externos-y-agentes)).

| Aspecto | Regla |
|---|---|
| Identidad | Miembro `agent` con nombre, dueño humano y credenciales propias |
| Permisos | Rol propio mínimo; nunca administración, revisión ni `release.approve` |
| Asignación | Puede ser assignee; el reviewer siempre es una persona (`REVIEWER_MUST_BE_PERSON`) |
| Acciones | Los mismos comandos, con actor `agent` |
| Aprobación | Lo irreversible o con efecto externo espera aprobación humana |
| Límites | Tope de acciones por periodo; pausa por equipo |
| Trazabilidad | Cada acción enlaza la ejecución del agente cuando la provee |

**Acceso externo:** API pública y servidor MCP (Model Context Protocol), con la misma autenticación y
permisos.

**Flujo en software:** el triager asigna al agente → el agente inicia (T07), prepara rama y PR y
envía a revisión (T09) con el PR como evidencia → una persona aprueba (T11). El agente nunca aprueba
ni libera.

---

## Datos, privacidad y seguridad

Referencia: OWASP Top 10 para aplicaciones con LLM.

| Riesgo | Control |
|---|---|
| Inyección de instrucciones en un issue o correo | El contenido es dato, nunca instrucción; acciones solo de catálogo y con permisos; lo irreversible pide aprobación |
| Fuga entre permisos | El contexto del modelo se arma con la misma decisión de acceso que la búsqueda, issue por issue |
| Fuga entre tenants | Embeddings y contexto en la BD de cada tenant |
| Entrenamiento con datos del cliente | Proveedor con contrato de no entrenamiento y retención mínima |
| Datos sensibles (RRHH, legal) | La plantilla marca tipos o campos excluidos de la IA |
| Exceso de autonomía | Niveles por caso; topes; pausa por equipo |
| Respuestas incorrectas | Toda sugerencia se muestra como sugerencia, con su porqué o fuentes |

El audit log registra cada ejecución de agentes y cada cambio de configuración de IA.

---

## Evaluación y calidad

Medir antes y después (NIST AI RMF).

**Antes de lanzar:** conjunto de evaluación con issues reales resueltos; precisión y cobertura con
umbral mínimo; repetir al cambiar de modelo o instrucciones.

**En uso:**

| Señal | Indica |
|---|---|
| Tasa de aceptación | Utilidad real |
| Correcciones después de aceptar | Sugerencias que parecían buenas |
| Descartes repetidos de un equipo | La función no encaja en su plantilla |
| Costo y latencia | Si es sostenible |

- Bajo el umbral de confianza, la sugerencia no se muestra.
- Aceptar, editar o descartar alimenta el conjunto de evaluación.
- Si una función cae bajo su umbral, se apaga sola para ese equipo y se avisa al líder.

---

## Referentes y fuentes

| Referente | Qué se toma |
|---|---|
| Jira Automation, GitHub Actions | Disparador, condiciones y acciones; registro de ejecuciones |
| OWASP Top 10 for LLM | Inyección, fuga, exceso de autonomía |
| NIST AI RMF | Medir, gestionar, gobernar |
| Model Context Protocol | Estándar para que agentes usen las herramientas |

- [OWASP: Top 10 for LLM Applications](https://owasp.org/www-project-top-10-for-large-language-model-applications/)
- [NIST: AI Risk Management Framework](https://www.nist.gov/itl/ai-risk-management-framework)
- [Model Context Protocol](https://modelcontextprotocol.io/)
