-- =============================================================================
-- ISSUES – GESTIÓN DE TRABAJO – ERP MULTITENANT (DB POR TENANT) – PostgreSQL 15+
-- Esquema de referencia: núcleo genérico de issues, workflow como datos, plantillas por dominio,
-- relaciones, comentarios, aprobaciones, SLA, planificación y la extensión de releases.
-- =============================================================================
-- Decisiones de diseño:
--  * DB por tenant => NO hay columna tenant_id.
--  * Depende de la parte B de ../../plataforma-knowledge/schema/plataforma_schema.sql (schema
--    `platform`): miembros, roles, permisos, outbox y audit log viven allí. Este esquema solo
--    referencia `platform.member` y registra sus permisos y su alcance (`issues.team`).
--  * El núcleo no nombra ningún dominio (patrón 2): bug, solicitud o vacaciones solo existen en las
--    plantillas, que son datos (sección 1).
--  * El workflow se lee como datos y el estado solo cambia por fn_transition (patrones 4 y 5).
--  * Estados con categoría fija (enum status_category); el issue guarda una copia de la categoría.
--  * Aggregates pequeños: issue, relación, comentario y workflow en tablas separadas (patrón 8).
--  * Bloqueo optimista con `version`; comandos idempotentes con request_id (patrón 15).
--  * La extensión de releases vive en su propio schema (`issues_releases`) y el núcleo no tiene
--    FK hacia ella (patrón 3).
--  * Tablas marcadas [MVP] o [F2] (fase 2: se agregan sin romper nada).
--
-- Variables de sesión: las de plataforma (app.member_id, app.reason, app.correlation_id).
-- Variable interna: issues.engine = 'on' solo dentro de las funciones del motor.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS issues;
SET search_path = issues, public;

-- =============================================================================
-- 0. REGISTRO DEL MÓDULO EN LA PLATAFORMA
-- =============================================================================
INSERT INTO platform.tenant_module(module) VALUES ('issues') ON CONFLICT DO NOTHING;
INSERT INTO platform.scope_type(code, module, name) VALUES ('issues.team', 'issues', 'Equipo')
ON CONFLICT DO NOTHING;

-- Catálogo de permisos del módulo. Los «_own» son la variante limitada a lo propio (lo que reportó o sigue)
INSERT INTO platform.permission(code, module, description, allowed_for_external, allowed_for_agent) VALUES
  ('issues.issue.read',        'issues', 'Ver issues, su actividad, comentarios y adjuntos',            false, true),
  ('issues.issue.read_own',    'issues', 'Ver solo los issues que reportó o sigue',                    true,  false),
  ('issues.issue.create',      'issues', 'Reportar issues en el equipo',                               true,  true),
  ('issues.issue.update',      'issues', 'Editar título, descripción, etiquetas, tipo y campos',       false, true),
  ('issues.issue.update_own',  'issues', 'Editar los issues que reportó',                              true,  false),
  ('issues.issue.triage',      'issues', 'Aceptar, rechazar, pedir información, devolver, priorizar',  false, false),
  ('issues.issue.assign',      'issues', 'Asignar o reasignar a otra persona',                         false, false),
  ('issues.issue.assign_self', 'issues', 'Autoasignarse un issue sin assignee que no empezó',          false, false),
  ('issues.issue.work',        'issues', 'Iniciar, detener y entregar issues propios',                 false, true),
  ('issues.issue.review',      'issues', 'Ser reviewer y aprobar o rechazar revisiones',               false, false),
  ('issues.issue.approve',     'issues', 'Aprobar o rechazar pasos de aprobación',                     false, false),
  ('issues.issue.reopen',      'issues', 'Reabrir issues terminados o cancelados',                     false, false),
  ('issues.issue.reopen_own',  'issues', 'Reabrir los issues que reportó',                             true,  false),
  ('issues.issue.cancel',      'issues', 'Cancelar desde cualquier estado no terminal',                false, false),
  ('issues.issue.delete',      'issues', 'Archivar y restaurar (borrado lógico)',                      false, false),
  ('issues.issue.comment',     'issues', 'Comentar y mencionar',                                       true,  true),
  ('issues.issue.attach',      'issues', 'Subir y retirar adjuntos propios',                           true,  true),
  ('issues.issue.relate',      'issues', 'Crear y retirar relaciones entre issues',                    false, true),
  ('issues.team.manage',       'issues', 'Miembros, roles del equipo, plazos de políticas, vistas del equipo', false, false),
  ('issues.workflow.manage',   'issues', 'Editar el workflow del equipo (cuando sea configurable)',    false, false),
  ('issues.config.manage',     'issues', 'Equipos y catálogos: tipos, prioridades, resoluciones, etiquetas, plantillas', false, false),
  ('issues.release.approve',   'issues', 'Aprobar el paso de un release a producción',                 false, false)
ON CONFLICT DO NOTHING;

-- Roles por defecto: plantillas editables (patrón 10 de plataforma)
INSERT INTO platform.role(code, name, is_system, allowed_for_external, allowed_for_agent) VALUES
  ('team_lead',    'Líder de equipo', true, false, false),
  ('team_member',  'Miembro',         true, false, false),
  ('guest',        'Invitado',        true, true,  false),
  ('issues_agent', 'Agente',          true, false, true)
ON CONFLICT (code) DO NOTHING;
INSERT INTO platform.role_permission(role_id, permission_code)
SELECT r.id, p FROM platform.role r
CROSS JOIN LATERAL unnest(CASE r.code
  WHEN 'org_admin' THEN ARRAY['issues.issue.read','issues.issue.create','issues.issue.update','issues.issue.triage',
       'issues.issue.assign','issues.issue.assign_self','issues.issue.work','issues.issue.review','issues.issue.approve',
       'issues.issue.reopen','issues.issue.cancel','issues.issue.delete','issues.issue.comment','issues.issue.attach',
       'issues.issue.relate','issues.team.manage','issues.workflow.manage','issues.config.manage','issues.release.approve']
  WHEN 'team_lead' THEN ARRAY['issues.issue.read','issues.issue.create','issues.issue.update','issues.issue.triage',
       'issues.issue.assign','issues.issue.assign_self','issues.issue.work','issues.issue.review','issues.issue.approve',
       'issues.issue.reopen','issues.issue.cancel','issues.issue.delete','issues.issue.comment','issues.issue.attach',
       'issues.issue.relate','issues.team.manage','issues.workflow.manage','issues.release.approve']
  WHEN 'team_member' THEN ARRAY['issues.issue.read','issues.issue.create','issues.issue.update','issues.issue.assign_self',
       'issues.issue.work','issues.issue.review','issues.issue.reopen_own','issues.issue.comment','issues.issue.attach',
       'issues.issue.relate']
  WHEN 'guest' THEN ARRAY['issues.issue.read_own','issues.issue.create','issues.issue.update_own','issues.issue.reopen_own',
       'issues.issue.comment','issues.issue.attach']
  WHEN 'issues_agent' THEN ARRAY['issues.issue.read','issues.issue.create','issues.issue.update','issues.issue.work',
       'issues.issue.comment','issues.issue.attach','issues.issue.relate']
END) p
WHERE r.code IN ('org_admin', 'team_lead', 'team_member', 'guest', 'issues_agent')
ON CONFLICT DO NOTHING;

CREATE TYPE status_category AS ENUM ('backlog', 'unstarted', 'started', 'completed', 'canceled');

-- =============================================================================
-- 1. CATÁLOGOS Y PLANTILLAS (configuración como datos)
-- =============================================================================
CREATE TABLE template (                   -- [MVP] plantilla por dominio; viene del producto
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  code        text NOT NULL,
  version     integer NOT NULL DEFAULT 1,
  name        text NOT NULL,
  archetype   text NOT NULL CHECK (archetype IN ('planned', 'request', 'incident', 'change')),
  definition  jsonb NOT NULL,             -- tipos, estados, transiciones, resoluciones, políticas
  vocabulary  jsonb NOT NULL DEFAULT '{}',-- etiquetas de interfaz: {"issue":"solicitud","assignee":"agente"}
  extensions  text[] NOT NULL DEFAULT '{}',-- releases, git, portal, assets…
  UNIQUE (code, version)
);

CREATE TABLE issue_type (                 -- [MVP] catálogo de la organización; lo cargan las plantillas
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  code          text NOT NULL UNIQUE,
  name          text NOT NULL,
  uses_severity boolean NOT NULL DEFAULT false,
  fields_schema jsonb NOT NULL DEFAULT '{"type":"object","properties":{}}', -- subconjunto de JSON Schema
  form          jsonb NOT NULL DEFAULT '{}',  -- orden y ayudas del formulario de creación
  excluded_from_ai boolean NOT NULL DEFAULT false,
  is_active     boolean NOT NULL DEFAULT true
);

CREATE TABLE priority (                   -- [MVP] P0 (más urgente) a P4
  id    uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  code  text NOT NULL UNIQUE,
  name  text NOT NULL,
  rank  integer NOT NULL UNIQUE           -- menor = más importante
);
INSERT INTO priority(code, name, rank) VALUES
  ('P0', 'Crítica', 0), ('P1', 'Alta', 1), ('P2', 'Media', 2), ('P3', 'Baja', 3), ('P4', 'Sin prioridad', 4);

CREATE TABLE severity (                   -- [MVP] solo tipos con uses_severity
  id    uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  code  text NOT NULL UNIQUE,
  name  text NOT NULL,
  rank  integer NOT NULL UNIQUE
);
INSERT INTO severity(code, name, rank) VALUES
  ('S1', 'Crítica', 1), ('S2', 'Mayor', 2), ('S3', 'Menor', 3), ('S4', 'Cosmética', 4);

CREATE TABLE resolution (                 -- [MVP] cómo terminó; toda resolución declara su clase
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  code        text NOT NULL UNIQUE,
  name        text NOT NULL,
  class       text NOT NULL CHECK (class IN ('success', 'failure')),
  type_codes  text[],                     -- null = cualquier tipo; si no, solo esos tipos
  needs_original boolean NOT NULL DEFAULT false -- «duplicado» exige el issue original
);

CREATE TABLE label (                      -- [MVP] clasificación libre y transversal
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  name        text NOT NULL,
  color       text,
  archived_at timestamptz
);
CREATE UNIQUE INDEX label_name_uk ON label (lower(name));

CREATE TABLE policy (                     -- [MVP] catálogo de políticas del producto; los equipos solo ajustan
  code            text PRIMARY KEY,
  name            text NOT NULL,
  default_params  jsonb NOT NULL DEFAULT '{}',
  configurable    boolean NOT NULL DEFAULT true
);
INSERT INTO policy(code, name, default_params, configurable) VALUES
  ('reporter_reply',      'Respuesta del reporter devuelve a triage',      '{}',                                  true),
  ('info_timeout',        'Plazo de información vencido cancela',          '{"days":14,"warn_days_before":3}',    true),
  ('unblocked',           'Aviso al desbloquearse',                        '{}',                                  false),
  ('children_done',       'Aviso al padre cuando terminan sus hijos',      '{}',                                  false),
  ('canceled_leaves_cycle','El cancelado sale del ciclo activo',           '{}',                                  false),
  ('reopened',            'Aviso al triager al reabrir',                   '{}',                                  false),
  ('stale_work',          'Aviso de trabajo envejecido',                   '{"days":14}',                         true),
  ('review_pending',      'Recordatorio de revisión pendiente',            '{"days":3}',                          true);

CREATE TABLE work_calendar (              -- [MVP] calendario laboral de la organización o de un equipo
  id        uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  name      text NOT NULL,
  timezone  text NOT NULL,                -- America/Lima; los cortes por día usan esta zona
  week      jsonb NOT NULL,               -- {"1":["09:00","18:00"],…,"6":null,"7":null}
  is_default boolean NOT NULL DEFAULT false
);
CREATE UNIQUE INDEX work_calendar_default_uk ON work_calendar (is_default) WHERE is_default;

CREATE TABLE calendar_holiday (           -- [MVP]
  calendar_id uuid NOT NULL REFERENCES work_calendar(id),
  day         date NOT NULL,
  name        text NOT NULL,
  PRIMARY KEY (calendar_id, day)
);

-- =============================================================================
-- 2. EQUIPOS Y WORKFLOWS
-- =============================================================================
CREATE TABLE team (                       -- [MVP] dueño del trabajo y de su triage; la membresía es un rol en platform
  id               uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  key              text NOT NULL UNIQUE CHECK (key ~ '^[A-Z][A-Z0-9]{1,9}$'),
  name             text NOT NULL,
  visibility       text NOT NULL DEFAULT 'public' CHECK (visibility IN ('public', 'private')),
  template_id      uuid REFERENCES template(id),
  issue_counter    integer NOT NULL DEFAULT 0,
  estimation_scale text NOT NULL DEFAULT 'none' CHECK (estimation_scale IN ('none', 'fibonacci', 'tshirt')),
  cycles_enabled   boolean NOT NULL DEFAULT false,
  cycle_days       integer CHECK (cycle_days BETWEEN 1 AND 56),
  calendar_id      uuid REFERENCES work_calendar(id),  -- null = el de la organización
  created_at       timestamptz NOT NULL DEFAULT now(),
  archived_at      timestamptz,
  CHECK (NOT cycles_enabled OR cycle_days IS NOT NULL)
);

CREATE TABLE team_issue_type (            -- [MVP] tipos que usa el equipo (los trae su plantilla)
  team_id  uuid NOT NULL REFERENCES team(id),
  type_id  uuid NOT NULL REFERENCES issue_type(id),
  PRIMARY KEY (team_id, type_id)
);

CREATE TABLE workflow (                   -- [MVP] uno por equipo; apunta a su versión activa
  id                uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  team_id           uuid NOT NULL UNIQUE REFERENCES team(id),
  active_version_id uuid
);

CREATE TABLE workflow_version (           -- [MVP] inmutable una vez publicada
  id           uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  workflow_id  uuid NOT NULL REFERENCES workflow(id),
  version      integer NOT NULL,
  source_template_id uuid REFERENCES template(id),
  published_at timestamptz,
  UNIQUE (workflow_id, version)
);
ALTER TABLE workflow ADD FOREIGN KEY (active_version_id) REFERENCES workflow_version(id);

CREATE TABLE status (                     -- [MVP] nombre configurable, categoría fija
  id                  uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  workflow_version_id uuid NOT NULL REFERENCES workflow_version(id),
  code                text NOT NULL,
  name                text NOT NULL,
  category            status_category NOT NULL,
  is_initial          boolean NOT NULL DEFAULT false,
  is_waiting          boolean NOT NULL DEFAULT false, -- pausa el reloj de SLA (esperando información)
  sort                integer NOT NULL DEFAULT 0,
  UNIQUE (workflow_version_id, code),
  CHECK (NOT is_initial OR category = 'backlog')
);
CREATE UNIQUE INDEX status_initial_uk ON status (workflow_version_id) WHERE is_initial;

CREATE TABLE transition (                 -- [MVP] de qué estado a cuál, con qué comando y qué reglas
  id                  uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  workflow_version_id uuid NOT NULL REFERENCES workflow_version(id),
  code                text NOT NULL,      -- T01…
  command             text NOT NULL,      -- accept, start, submit_review…
  from_status_id      uuid REFERENCES status(id), -- null = desde cualquier estado no terminal
  to_status_id        uuid NOT NULL REFERENCES status(id),
  step_type           text NOT NULL DEFAULT 'normal' CHECK (step_type IN ('normal', 'review', 'approval')),
  event               text NOT NULL,      -- nombre del evento de dominio
  conditions          jsonb NOT NULL DEFAULT '{}', -- {"any_of":[{"permission":"…","relation":"…"}],"allow_system":bool}
  validators          jsonb NOT NULL DEFAULT '[]', -- códigos del catálogo (sección 13)
  actions             jsonb NOT NULL DEFAULT '[]', -- códigos del catálogo (sección 13)
  UNIQUE (workflow_version_id, code),
  CHECK (from_status_id IS DISTINCT FROM to_status_id)
);
CREATE UNIQUE INDEX transition_command_uk ON transition
  (workflow_version_id, command, coalesce(from_status_id, '00000000-0000-0000-0000-000000000000'));

CREATE TABLE policy_setting (             -- [MVP] políticas activas por equipo y sus plazos
  team_id      uuid NOT NULL REFERENCES team(id),
  policy_code  text NOT NULL REFERENCES policy(code),
  enabled      boolean NOT NULL DEFAULT true,
  params       jsonb NOT NULL DEFAULT '{}',
  PRIMARY KEY (team_id, policy_code)
);

-- =============================================================================
-- 3. PLANIFICACIÓN POR RESULTADO (fase 3 del producto; el modelo existe desde el inicio)
-- =============================================================================
CREATE TABLE initiative (                 -- [F2] objetivo de mediano plazo
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  name          text NOT NULL,
  owner_id      uuid NOT NULL REFERENCES platform.member(id),
  horizon_start date,
  horizon_end   date,
  status        text NOT NULL DEFAULT 'active' CHECK (status IN ('planned', 'active', 'completed', 'canceled')),
  CHECK (horizon_end IS NULL OR horizon_start IS NULL OR horizon_end >= horizon_start)
);

CREATE TABLE project (                    -- [F2] resultado concreto; una épica es un proyecto
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  name          text NOT NULL,
  description   text,
  owner_id      uuid NOT NULL REFERENCES platform.member(id),
  status        text NOT NULL DEFAULT 'planned'
                CHECK (status IN ('planned', 'started', 'paused', 'completed', 'canceled')),
  status_reason text,
  starts_on     date,
  target_on     date,
  created_at    timestamptz NOT NULL DEFAULT now(),
  CHECK (status NOT IN ('paused', 'canceled') OR status_reason IS NOT NULL)
);

CREATE TABLE initiative_project (         -- [F2] un proyecto puede estar en varias iniciativas
  initiative_id uuid NOT NULL REFERENCES initiative(id),
  project_id    uuid NOT NULL REFERENCES project(id),
  PRIMARY KEY (initiative_id, project_id)
);

CREATE TABLE project_team (               -- [F2] equipos que participan
  project_id uuid NOT NULL REFERENCES project(id),
  team_id    uuid NOT NULL REFERENCES team(id),
  PRIMARY KEY (project_id, team_id)
);

CREATE TABLE project_update (             -- [F2] la salud la declara el responsable, con nota
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  project_id  uuid NOT NULL REFERENCES project(id),
  health      text NOT NULL CHECK (health IN ('on_track', 'at_risk', 'off_track')),
  note        text NOT NULL,
  author_id   uuid NOT NULL REFERENCES platform.member(id),
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE milestone (                  -- [F2] solo dentro de proyectos
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  project_id  uuid NOT NULL REFERENCES project(id),
  name        text NOT NULL,
  target_on   date NOT NULL
);

-- =============================================================================
-- 4. ISSUE
-- =============================================================================
CREATE TABLE issue (                      -- [MVP] aggregate root: solo sus propios datos
  id                  uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  team_id             uuid NOT NULL REFERENCES team(id),
  number              integer NOT NULL,   -- clave visible = team.key || '-' || number
  type_id             uuid NOT NULL REFERENCES issue_type(id),
  title               text NOT NULL CHECK (btrim(title) <> ''),
  description         text,
  acceptance_criteria text,
  workflow_version_id uuid NOT NULL REFERENCES workflow_version(id),
  status_id           uuid NOT NULL REFERENCES status(id),
  status_category     status_category NOT NULL, -- copia de la categoría del estado
  resolution_id       uuid REFERENCES resolution(id),
  priority_id         uuid REFERENCES priority(id),
  severity_id         uuid REFERENCES severity(id),
  reporter_id         uuid NOT NULL REFERENCES platform.member(id),
  assignee_id         uuid REFERENCES platform.member(id),
  reviewer_id         uuid REFERENCES platform.member(id),
  project_id          uuid REFERENCES project(id),
  milestone_id        uuid REFERENCES milestone(id),
  parent_id           uuid REFERENCES issue(id),
  rank                text COLLATE "C",   -- orden del backlog: índice fraccional
  estimate            numeric(6,2) CHECK (estimate >= 0),
  due_date            date,
  custom_fields       jsonb NOT NULL DEFAULT '{}',
  review_rejections   integer NOT NULL DEFAULT 0,
  reopen_count        integer NOT NULL DEFAULT 0,
  created_at          timestamptz NOT NULL DEFAULT now(),
  started_at          timestamptz,        -- primera entrada a «en curso»; se conserva al reabrir
  resolved_at         timestamptz,        -- entrada a terminado o cancelado; se limpia al reabrir
  last_transition_at  timestamptz NOT NULL DEFAULT now(),
  version             integer NOT NULL DEFAULT 1,
  archived_at         timestamptz,
  search_vector       tsvector GENERATED ALWAYS AS (
                        setweight(to_tsvector('spanish', coalesce(title, '')), 'A') ||
                        setweight(to_tsvector('spanish', coalesce(description, '')), 'B')) STORED,
  UNIQUE (team_id, number),
  CONSTRAINT issue_resolution_iff_terminal
    CHECK ((status_category IN ('completed', 'canceled')) = (resolution_id IS NOT NULL)),
  CONSTRAINT issue_resolved_at_iff_terminal
    CHECK ((status_category IN ('completed', 'canceled')) = (resolved_at IS NOT NULL)),
  CONSTRAINT issue_reviewer_not_assignee CHECK (reviewer_id <> assignee_id),
  CONSTRAINT issue_not_own_parent CHECK (parent_id IS DISTINCT FROM id),
  CONSTRAINT issue_milestone_needs_project CHECK (milestone_id IS NULL OR project_id IS NOT NULL)
);
CREATE INDEX issue_backlog_ix  ON issue (team_id, status_category, rank) WHERE archived_at IS NULL;
CREATE INDEX issue_assignee_ix ON issue (assignee_id, status_category) WHERE archived_at IS NULL;
CREATE INDEX issue_reviewer_ix ON issue (reviewer_id) WHERE status_category = 'started' AND archived_at IS NULL;
CREATE INDEX issue_triage_ix   ON issue (team_id, status_id) WHERE status_category = 'backlog' AND archived_at IS NULL;
CREATE INDEX issue_project_ix  ON issue (project_id) WHERE project_id IS NOT NULL;
CREATE INDEX issue_parent_ix   ON issue (parent_id) WHERE parent_id IS NOT NULL;
CREATE INDEX issue_custom_ix   ON issue USING gin (custom_fields);
CREATE INDEX issue_search_ix   ON issue USING gin (search_vector);

CREATE TABLE issue_key_alias (            -- [MVP] claves anteriores: el enlace viejo sigue funcionando
  key        text PRIMARY KEY,
  issue_id   uuid NOT NULL REFERENCES issue(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE issue_label (                -- [MVP]
  issue_id uuid NOT NULL REFERENCES issue(id),
  label_id uuid NOT NULL REFERENCES label(id),
  PRIMARY KEY (issue_id, label_id)
);

CREATE TABLE issue_watcher (              -- [MVP]
  issue_id   uuid NOT NULL REFERENCES issue(id),
  member_id  uuid NOT NULL REFERENCES platform.member(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (issue_id, member_id)
);

CREATE TABLE issue_relation (             -- [MVP] aggregate propio; «bloqueado por» es la lectura inversa de blocks
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  source_id   uuid NOT NULL REFERENCES issue(id),
  target_id   uuid NOT NULL REFERENCES issue(id),
  type        text NOT NULL CHECK (type IN ('blocks', 'duplicates', 'causes', 'relates')),
  reason      text,                       -- motivo del bloqueo
  created_by  uuid REFERENCES platform.member(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (source_id, target_id, type)
);
CREATE INDEX issue_relation_target_ix ON issue_relation (target_id, type);

CREATE TABLE comment (                    -- [MVP] aggregate propio; un issue cerrado acepta comentarios
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  issue_id    uuid NOT NULL REFERENCES issue(id),
  author_id   uuid NOT NULL REFERENCES platform.member(id),
  body        text NOT NULL CHECK (btrim(body) <> ''),
  mentions    uuid[] NOT NULL DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now(),
  edited_at   timestamptz,
  deleted_at  timestamptz
);
CREATE INDEX comment_issue_ix ON comment (issue_id, created_at);

CREATE TABLE attachment (                 -- [MVP] el archivo vive en almacenamiento de objetos
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  issue_id      uuid NOT NULL REFERENCES issue(id),
  object_key    text NOT NULL UNIQUE,     -- con prefijo del tenant en el bucket
  filename      text NOT NULL,
  content_type  text NOT NULL,
  size_bytes    bigint NOT NULL CHECK (size_bytes > 0),
  scan_status   text NOT NULL DEFAULT 'pending' CHECK (scan_status IN ('pending', 'clean', 'infected')),
  uploaded_by   uuid NOT NULL REFERENCES platform.member(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  deleted_at    timestamptz
);

CREATE TABLE approval (                   -- [MVP] pasos de aprobación (arquetipos solicitud y cambio)
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  issue_id      uuid NOT NULL REFERENCES issue(id),
  transition_id uuid NOT NULL REFERENCES transition(id),
  approver_id   uuid NOT NULL REFERENCES platform.member(id),
  decision      text NOT NULL CHECK (decision IN ('approved', 'rejected')),
  reason        text,
  decided_at    timestamptz NOT NULL DEFAULT now(),
  superseded_at timestamptz,              -- una reapertura invalida las aprobaciones anteriores
  CHECK (decision = 'approved' OR reason IS NOT NULL)
);

CREATE TABLE issue_activity (             -- [MVP] historial visible; read model reconstruible desde eventos
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  issue_id      uuid NOT NULL REFERENCES issue(id),
  occurred_at   timestamptz NOT NULL DEFAULT now(),
  actor_type    text NOT NULL CHECK (actor_type IN ('member', 'agent', 'rule', 'system')),
  actor_id      uuid,
  kind          text NOT NULL,            -- created, transition, field, moved
  field         text,
  old_value     jsonb,
  new_value     jsonb,
  from_category status_category,
  to_category   status_category,
  reason        text
);
CREATE INDEX issue_activity_issue_ix ON issue_activity (issue_id, occurred_at);

CREATE TABLE command_request (            -- [MVP] idempotencia de comandos (reintentos de red)
  request_id   uuid PRIMARY KEY,
  issue_id     uuid NOT NULL REFERENCES issue(id),
  command      text NOT NULL,
  result_version integer NOT NULL,
  executed_at  timestamptz NOT NULL DEFAULT now()
);

-- =============================================================================
-- 5. SLA
-- =============================================================================
CREATE TABLE sla_policy (                 -- [MVP] objetivos por tipo y prioridad
  id                     uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  team_id                uuid REFERENCES team(id),     -- null = toda la organización
  type_id                uuid REFERENCES issue_type(id),-- null = cualquier tipo
  priority_id            uuid NOT NULL REFERENCES priority(id),
  first_response_minutes integer CHECK (first_response_minutes > 0),
  resolution_minutes     integer CHECK (resolution_minutes > 0),
  calendar_id            uuid REFERENCES work_calendar(id), -- null = el del equipo o de la organización
  warn_at_pct            integer NOT NULL DEFAULT 75 CHECK (warn_at_pct BETWEEN 1 AND 99),
  CHECK (first_response_minutes IS NOT NULL OR resolution_minutes IS NOT NULL)
);
CREATE UNIQUE INDEX sla_policy_uk ON sla_policy
  (coalesce(team_id, '00000000-0000-0000-0000-000000000000'),
   coalesce(type_id, '00000000-0000-0000-0000-000000000000'), priority_id);

CREATE TABLE sla_timer (                  -- [MVP] reloj por issue; lo mantiene el consumidor de SLA
  id              uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  issue_id        uuid NOT NULL REFERENCES issue(id),
  kind            text NOT NULL CHECK (kind IN ('first_response', 'resolution')),
  sla_policy_id   uuid NOT NULL REFERENCES sla_policy(id),
  target_minutes  integer NOT NULL,       -- minutos laborables
  elapsed_minutes integer NOT NULL DEFAULT 0,
  status          text NOT NULL DEFAULT 'running' CHECK (status IN ('running', 'paused', 'met', 'breached')),
  started_at      timestamptz NOT NULL,
  paused_at       timestamptz,
  warned_at       timestamptz,
  due_at          timestamptz,            -- proyección con el calendario; se recalcula al pausar o repriorizar
  stopped_at      timestamptz,
  UNIQUE (issue_id, kind)
);

-- =============================================================================
-- 6. PLANIFICACIÓN POR TIEMPO: CICLOS
-- =============================================================================
CREATE TABLE cycle (                      -- [MVP] ventana fija del equipo (sprint); opcional por equipo
  id         uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  team_id    uuid NOT NULL REFERENCES team(id),
  number     integer NOT NULL,
  starts_on  date NOT NULL,
  ends_on    date NOT NULL,
  status     text NOT NULL DEFAULT 'planned' CHECK (status IN ('planned', 'active', 'closed')),
  started_at timestamptz,
  closed_at  timestamptz,
  UNIQUE (team_id, number),
  CHECK (ends_on > starts_on)
);
CREATE UNIQUE INDEX cycle_one_active_uk ON cycle (team_id) WHERE status = 'active';

CREATE TABLE cycle_issue (                -- [MVP] historial completo de qué entró y salió de cada ciclo
  id             uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  cycle_id       uuid NOT NULL REFERENCES cycle(id),
  issue_id       uuid NOT NULL REFERENCES issue(id),
  added_at       timestamptz NOT NULL DEFAULT now(),
  removed_at     timestamptz,
  is_commitment  boolean NOT NULL DEFAULT false, -- estaba al iniciar el ciclo (foto del compromiso)
  carried_over   boolean NOT NULL DEFAULT false, -- viene arrastrado del ciclo anterior
  carried_to     uuid REFERENCES cycle(id)       -- pasó al siguiente al cerrar
);
CREATE INDEX cycle_issue_cycle_ix ON cycle_issue (cycle_id);
CREATE INDEX cycle_issue_issue_ix ON cycle_issue (issue_id) WHERE removed_at IS NULL;

CREATE TABLE team_daily_snapshot (        -- [F2] foto diaria por equipo para el flujo acumulado
  team_id   uuid NOT NULL REFERENCES team(id),
  day       date NOT NULL,                -- en la zona horaria del equipo
  category  status_category NOT NULL,
  issues    integer NOT NULL,
  PRIMARY KEY (team_id, day, category)
);

-- =============================================================================
-- 7. AUTOMATIZACIÓN (fase 5 del producto)
-- =============================================================================
CREATE TABLE automation_rule (            -- [F2] cuando pasa X, si se cumple Y, haz Z; todo de catálogo
  id             uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  team_id        uuid REFERENCES team(id),-- null = organización
  name           text NOT NULL,
  trigger        jsonb NOT NULL,          -- {"event":"issues.IssueReportado"} o {"cron":"0 9 * * 1"}
  conditions     jsonb NOT NULL DEFAULT '[]',
  actions        jsonb NOT NULL,
  run_as         uuid NOT NULL REFERENCES platform.member(id), -- nunca más permisos que quien la creó
  max_runs_per_hour integer NOT NULL DEFAULT 100,
  enabled        boolean NOT NULL DEFAULT true,
  created_by     uuid NOT NULL REFERENCES platform.member(id)
);

CREATE TABLE automation_run (             -- [F2] registro de cada ejecución
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  rule_id       uuid NOT NULL REFERENCES automation_rule(id),
  event_id      uuid,                     -- evento que la disparó
  chain_depth   integer NOT NULL DEFAULT 0 CHECK (chain_depth <= 3),
  conditions_ok boolean NOT NULL,
  actions       jsonb NOT NULL,           -- acción, resultado y motivo de cada una
  dry_run       boolean NOT NULL DEFAULT false,
  ran_at        timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE ai_suggestion (              -- [F2] la IA sugiere, la persona decide
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  issue_id    uuid NOT NULL REFERENCES issue(id),
  feature     text NOT NULL,              -- duplicates, classification, priority, summary, criteria
  suggestion  jsonb NOT NULL,
  confidence  numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  model       text NOT NULL,
  outcome     text CHECK (outcome IN ('accepted', 'edited', 'dismissed')),
  decided_by  uuid REFERENCES platform.member(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  decided_at  timestamptz
);


-- =============================================================================
-- 8. EXTENSIÓN DE RELEASES (schema propio; el núcleo no la conoce)
-- =============================================================================
CREATE SCHEMA IF NOT EXISTS issues_releases;

CREATE TABLE issues_releases.product (    -- [F2] lo que se despliega
  id    uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  code  text NOT NULL UNIQUE,
  name  text NOT NULL
);

CREATE TABLE issues_releases.component (  -- [F2]
  id          uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  product_id  uuid NOT NULL REFERENCES issues_releases.product(id),
  code        text NOT NULL,
  name        text NOT NULL,
  UNIQUE (product_id, code)
);

CREATE TABLE issues_releases.release (    -- [F2] un release liberado no se reescribe
  id            uuid PRIMARY KEY DEFAULT platform.uuid_v7(),
  product_id    uuid NOT NULL REFERENCES issues_releases.product(id),
  component_id  uuid REFERENCES issues_releases.component(id),
  version       text NOT NULL,
  status        text NOT NULL DEFAULT 'preparing'
                CHECK (status IN ('preparing', 'staging', 'approved', 'production', 'discarded', 'reverted')),
  approved_by   uuid REFERENCES platform.member(id),
  approved_at   timestamptz,
  deployed_at   timestamptz,
  reverted_at   timestamptz,
  UNIQUE (product_id, component_id, version),
  CHECK (status NOT IN ('approved', 'production', 'reverted') OR approved_by IS NOT NULL)
);

CREATE TABLE issues_releases.release_issue (-- [F2] un issue puede estar en varios releases
  release_id uuid NOT NULL REFERENCES issues_releases.release(id),
  issue_id   uuid NOT NULL REFERENCES issues.issue(id),
  added_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (release_id, issue_id)
);


-- =============================================================================
-- 9. LÓGICA: utilidades
-- =============================================================================
CREATE FUNCTION fn_engine_on() RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT coalesce(current_setting('issues.engine', true), '') = 'on'
$$;

CREATE FUNCTION fn_issue_key(p_issue uuid) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT t.key || '-' || i.number FROM issue i JOIN team t ON t.id = i.team_id WHERE i.id = p_issue
$$;

-- Abrir por clave: la actual o una anterior (alias)
CREATE FUNCTION fn_find_by_key(p_key text) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT coalesce(
    (SELECT i.id FROM issue i JOIN team t ON t.id = i.team_id
     WHERE t.key = split_part(upper(p_key), '-', 1) AND i.number::text = split_part(p_key, '-', 2)),
    (SELECT issue_id FROM issue_key_alias WHERE key = upper(p_key)))
$$;

-- Índice fraccional: una clave entre a y b (a < b; null = extremo). Letras a–z, comparación en "C"
CREATE FUNCTION fn_rank_between(p_a text, p_b text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE a text := coalesce(p_a, ''); b text := p_b; i int := 1; prefix text := ''; da int; db int;
BEGIN
  IF b IS NOT NULL AND (a COLLATE "C") >= (b COLLATE "C") THEN
    RAISE EXCEPTION 'RANK_ORDER: % no es menor que %', a, b;
  END IF;
  LOOP
    da := CASE WHEN i <= length(a) THEN ascii(substr(a, i, 1)) - 97 ELSE 0 END;
    db := CASE WHEN b IS NULL THEN 26 ELSE ascii(substr(b, i, 1)) - 97 END;
    IF db - da > 1 THEN RETURN prefix || chr(97 + (da + db) / 2); END IF;
    prefix := prefix || chr(97 + da);
    IF db - da = 1 THEN b := NULL; END IF;  -- desde aquí el límite superior ya no restringe
    i := i + 1;
  END LOOP;
END $$;

-- Valida custom_fields contra un subconjunto de JSON Schema: properties con type y enum, required.
-- Devuelve el motivo del error o null.
CREATE FUNCTION fn_custom_fields_error(p_schema jsonb, p_data jsonb, p_check_required boolean)
RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE k text; v jsonb; prop jsonb; t text;
BEGIN
  IF jsonb_typeof(p_data) <> 'object' THEN RETURN 'custom_fields no es un objeto'; END IF;
  FOR k, v IN SELECT * FROM jsonb_each(p_data) LOOP
    prop := p_schema->'properties'->k;
    IF prop IS NULL THEN RETURN format('campo desconocido: %s', k); END IF;
    IF jsonb_typeof(v) = 'null' THEN CONTINUE; END IF;
    t := prop->>'type';
    IF t = 'integer' THEN
      IF jsonb_typeof(v) <> 'number' OR (v::text)::numeric <> trunc((v::text)::numeric) THEN
        RETURN format('%s debe ser entero', k); END IF;
    ELSIF t IS NOT NULL AND jsonb_typeof(v) <> t THEN
      RETURN format('%s debe ser %s', k, t);
    END IF;
    IF prop ? 'enum' AND NOT (prop->'enum') @> jsonb_build_array(v) THEN
      RETURN format('%s no admite el valor %s', k, v);
    END IF;
  END LOOP;
  IF p_check_required THEN
    FOR k IN SELECT jsonb_array_elements_text(coalesce(p_schema->'required', '[]')) LOOP
      IF NOT p_data ? k OR jsonb_typeof(p_data->k) = 'null' OR p_data->>k = '' THEN
        RETURN format('falta el campo obligatorio %s', k);
      END IF;
    END LOOP;
  END IF;
  RETURN NULL;
END $$;

CREATE FUNCTION fn_actor_type(p_actor uuid) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_actor IS NULL THEN 'system'
              WHEN (SELECT type FROM platform.member WHERE id = p_actor) = 'agent' THEN 'agent'
              ELSE 'member' END
$$;

-- =============================================================================
-- 10. LÓGICA: autorización del módulo (orden: tenant → visibilidad → rol → relación)
-- =============================================================================
-- ¿Tiene el permiso en el equipo? En un equipo privado no cuentan los roles de alcance tenant:
-- el admin entra con acceso excepcional (que es un rol de alcance equipo, con vencimiento)
CREATE FUNCTION fn_can(p_member uuid, p_permission text, p_team uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT platform.fn_has_permission(p_member, p_permission, 'issues.team', p_team, now(),
                                    (SELECT visibility = 'public' FROM team WHERE id = p_team))
$$;

-- ¿Puede ver el issue? Visibilidad del equipo; los invitados solo lo propio
CREATE FUNCTION fn_can_read(p_member uuid, p_issue uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM issue i JOIN team t ON t.id = i.team_id JOIN platform.member m ON m.id = p_member
    WHERE i.id = p_issue AND m.status = 'active' AND i.archived_at IS NULL
      AND (
        -- equipo público: cualquier miembro interno con lectura en el tenant o en algún equipo
        (t.visibility = 'public' AND m.type <> 'external' AND EXISTS (
           SELECT 1 FROM platform.role_assignment ra JOIN platform.role_permission rp ON rp.role_id = ra.role_id
           WHERE ra.member_id = m.id AND rp.permission_code = 'issues.issue.read' AND ra.revoked_at IS NULL
             AND (ra.expires_at IS NULL OR ra.expires_at > now())
             AND ra.scope_type IN ('tenant', 'issues.team')))
        OR issues.fn_can(m.id, 'issues.issue.read', t.id)
        OR (issues.fn_can(m.id, 'issues.issue.read_own', t.id)
            AND (i.reporter_id = m.id
                 OR EXISTS (SELECT 1 FROM issue_watcher w WHERE w.issue_id = i.id AND w.member_id = m.id)))
      ))
$$;

-- Evalúa la condición de una transición: alguna alternativa debe cumplirse completa
CREATE FUNCTION fn_condition_ok(p_cond jsonb, p_issue issue, p_actor uuid) RETURNS boolean
LANGUAGE plpgsql STABLE AS $$
DECLARE alt jsonb; ok boolean;
BEGIN
  IF p_actor IS NULL THEN RETURN coalesce((p_cond->>'allow_system')::boolean, false); END IF;
  IF NOT (p_cond ? 'any_of') THEN RETURN true; END IF;
  FOR alt IN SELECT * FROM jsonb_array_elements(p_cond->'any_of') LOOP
    ok := true;
    IF alt ? 'permission' THEN
      ok := ok AND fn_can(p_actor, alt->>'permission', p_issue.team_id);
    END IF;
    IF alt ? 'relation' THEN
      ok := ok AND CASE alt->>'relation'
        WHEN 'assignee'               THEN p_issue.assignee_id = p_actor
        WHEN 'assignee_or_unassigned' THEN p_issue.assignee_id IS NULL OR p_issue.assignee_id = p_actor
        WHEN 'reporter'               THEN p_issue.reporter_id = p_actor
        WHEN 'reviewer'               THEN p_issue.reviewer_id = p_actor
        ELSE false END;
    END IF;
    IF ok THEN RETURN true; END IF;
  END LOOP;
  RETURN false;
END $$;

-- =============================================================================
-- 11. LÓGICA: garantías del issue
-- =============================================================================
CREATE FUNCTION trg_issue_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE ty issue_type; v_err text; v_reviewer_type text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ISSUE_DELETE_FORBIDDEN: un issue se archiva, no se borra';
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF NOT fn_engine_on() THEN
      IF (NEW.status_id, NEW.status_category, NEW.resolution_id, NEW.started_at, NEW.resolved_at,
          NEW.last_transition_at, NEW.workflow_version_id, NEW.team_id, NEW.number, NEW.created_at,
          NEW.review_rejections, NEW.reopen_count)
         IS DISTINCT FROM
         (OLD.status_id, OLD.status_category, OLD.resolution_id, OLD.started_at, OLD.resolved_at,
          OLD.last_transition_at, OLD.workflow_version_id, OLD.team_id, OLD.number, OLD.created_at,
          OLD.review_rejections, OLD.reopen_count) THEN
        RAISE EXCEPTION 'ISSUE_STATE_REQUIRES_TRANSITION: el estado, la resolución y las fechas derivadas solo cambian por una transición';
      END IF;
      IF OLD.status_category IN ('completed', 'canceled')
         AND (to_jsonb(NEW) - 'archived_at' - 'version' - 'search_vector')
             IS DISTINCT FROM (to_jsonb(OLD) - 'archived_at' - 'version' - 'search_vector') THEN
        RAISE EXCEPTION 'ISSUE_CLOSED_IMMUTABLE: un issue cerrado solo acepta comentarios y la reapertura';
      END IF;
    END IF;
    NEW.version := OLD.version + 1;
  END IF;

  SELECT * INTO ty FROM issue_type WHERE id = NEW.type_id;
  IF NEW.severity_id IS NOT NULL AND NOT ty.uses_severity THEN
    RAISE EXCEPTION 'SEVERITY_NOT_APPLICABLE: el tipo % no usa severidad', ty.code;
  END IF;
  IF TG_OP = 'INSERT' OR NEW.type_id IS DISTINCT FROM OLD.type_id OR NEW.custom_fields IS DISTINCT FROM OLD.custom_fields THEN
    IF NOT EXISTS (SELECT 1 FROM team_issue_type WHERE team_id = NEW.team_id AND type_id = NEW.type_id) THEN
      RAISE EXCEPTION 'TYPE_NOT_IN_TEAM: el equipo no usa el tipo %', ty.code;
    END IF;
    -- Tipos y valores siempre; los obligatorios solo al crear (o antes de la siguiente transición si cambia el tipo)
    v_err := fn_custom_fields_error(ty.fields_schema, NEW.custom_fields, TG_OP = 'INSERT');
    IF v_err IS NOT NULL THEN RAISE EXCEPTION 'CUSTOM_FIELD_INVALID: %', v_err; END IF;
  END IF;

  IF NEW.parent_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.parent_id IS DISTINCT FROM OLD.parent_id) THEN
    IF EXISTS (SELECT 1 FROM issue WHERE id = NEW.parent_id AND parent_id IS NOT NULL)
       OR (TG_OP = 'UPDATE' AND EXISTS (SELECT 1 FROM issue WHERE parent_id = NEW.id)) THEN
      RAISE EXCEPTION 'PARENT_DEPTH_EXCEEDED: un solo nivel de sub-issues';
    END IF;
  END IF;
  IF NEW.milestone_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM milestone WHERE id = NEW.milestone_id AND project_id = NEW.project_id) THEN
    RAISE EXCEPTION 'MILESTONE_PROJECT_MISMATCH: el hito no es del proyecto del issue';
  END IF;

  IF NEW.assignee_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.assignee_id IS DISTINCT FROM OLD.assignee_id) THEN
    IF NOT fn_can(NEW.assignee_id, 'issues.issue.work', NEW.team_id) THEN
      RAISE EXCEPTION 'ASSIGNEE_NOT_IN_TEAM: el assignee no puede trabajar issues de este equipo';
    END IF;
  END IF;
  IF NEW.reviewer_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.reviewer_id IS DISTINCT FROM OLD.reviewer_id) THEN
    SELECT type INTO v_reviewer_type FROM platform.member WHERE id = NEW.reviewer_id;
    IF v_reviewer_type = 'agent' THEN
      RAISE EXCEPTION 'REVIEWER_MUST_BE_PERSON: un agente no revisa';
    END IF;
    IF NOT fn_can(NEW.reviewer_id, 'issues.issue.review', NEW.team_id) THEN
      RAISE EXCEPTION 'REVIEWER_WITHOUT_PERMISSION: el reviewer no tiene issues.issue.review en el equipo';
    END IF;
  END IF;
  IF NEW.reviewer_id IS NOT NULL AND NEW.reviewer_id = NEW.assignee_id THEN
    RAISE EXCEPTION 'REVIEWER_IS_ASSIGNEE: quien trabaja el issue no lo revisa';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER issue_guard BEFORE INSERT OR UPDATE OR DELETE ON issue
  FOR EACH ROW EXECUTE FUNCTION trg_issue_guard();

-- Historial de campos editados fuera del motor (el motor escribe el suyo)
CREATE FUNCTION trg_issue_field_activity() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE f text;
BEGIN
  IF fn_engine_on() THEN RETURN NULL; END IF;
  FOREACH f IN ARRAY ARRAY['title', 'description', 'acceptance_criteria', 'type_id', 'priority_id', 'severity_id',
                           'assignee_id', 'reviewer_id', 'project_id', 'milestone_id', 'parent_id', 'estimate',
                           'due_date', 'custom_fields', 'archived_at'] LOOP
    IF to_jsonb(NEW)->f IS DISTINCT FROM to_jsonb(OLD)->f THEN
      INSERT INTO issue_activity(issue_id, actor_type, actor_id, kind, field, old_value, new_value, reason)
      VALUES (NEW.id, fn_actor_type(platform.fn_current_member()), platform.fn_current_member(), 'field', f,
              to_jsonb(OLD)->f, to_jsonb(NEW)->f, nullif(current_setting('app.reason', true), ''));
    END IF;
  END LOOP;
  RETURN NULL;
END $$;
CREATE TRIGGER issue_field_activity AFTER UPDATE ON issue
  FOR EACH ROW EXECUTE FUNCTION trg_issue_field_activity();

-- Relaciones: sin autorreferencia, sin duplicados, sin ciclos en bloqueos ni duplicados
CREATE FUNCTION trg_relation_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_cycle boolean;
BEGIN
  IF NEW.source_id = NEW.target_id THEN
    RAISE EXCEPTION 'RELATION_SELF: un issue no se relaciona consigo mismo';
  END IF;
  -- Se bloquean ambos issues en orden fijo: la detección de ciclos lee el grafo en la misma transacción
  PERFORM 1 FROM issue WHERE id IN (NEW.source_id, NEW.target_id) ORDER BY id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM issue_relation
             WHERE type = NEW.type
               AND ((source_id = NEW.source_id AND target_id = NEW.target_id)
                    OR (NEW.type = 'relates' AND source_id = NEW.target_id AND target_id = NEW.source_id))) THEN
    RAISE EXCEPTION 'RELATION_DUPLICATE: la relación ya existe';
  END IF;
  IF NEW.type IN ('blocks', 'duplicates') THEN
    WITH RECURSIVE reach(id) AS (
      SELECT NEW.target_id
      UNION
      SELECT r.target_id FROM issue_relation r JOIN reach ON r.source_id = reach.id WHERE r.type = NEW.type
    )
    SELECT EXISTS (SELECT 1 FROM reach WHERE id = NEW.source_id) INTO v_cycle;
    IF v_cycle THEN
      RAISE EXCEPTION 'RELATION_CYCLE: la relación % formaría un ciclo', NEW.type;
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER relation_guard BEFORE INSERT ON issue_relation
  FOR EACH ROW EXECUTE FUNCTION trg_relation_guard();

CREATE FUNCTION trg_relation_event() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r issue_relation := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
BEGIN
  PERFORM platform.fn_emit(CASE TG_OP WHEN 'INSERT' THEN 'issues.RelacionCreada' ELSE 'issues.RelacionEliminada' END,
                           'issue_relation', r.id,
                           jsonb_build_object('source_id', r.source_id, 'target_id', r.target_id, 'type', r.type,
                                              'reason', r.reason),
                           fn_actor_type(platform.fn_current_member()));
  RETURN NULL;
END $$;
CREATE TRIGGER relation_event AFTER INSERT OR DELETE ON issue_relation
  FOR EACH ROW EXECUTE FUNCTION trg_relation_event();

-- Comentarios: solo el autor edita; nunca se borran físicamente
CREATE FUNCTION trg_comment_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'COMMENT_DELETE_FORBIDDEN: se marca deleted_at'; END IF;
  IF NEW.issue_id <> OLD.issue_id OR NEW.author_id <> OLD.author_id OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'COMMENT_IMMUTABLE_FIELDS: autor, issue y fecha no cambian';
  END IF;
  IF platform.fn_current_member() IS DISTINCT FROM OLD.author_id THEN
    RAISE EXCEPTION 'COMMENT_AUTHOR_ONLY: solo el autor edita su comentario';
  END IF;
  NEW.edited_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER comment_guard BEFORE UPDATE OR DELETE ON comment
  FOR EACH ROW EXECUTE FUNCTION trg_comment_guard();

-- Workflows: una versión publicada no se edita; una versión nueva se valida al publicar
CREATE FUNCTION trg_workflow_version_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_version uuid := CASE WHEN TG_OP = 'DELETE' THEN OLD.workflow_version_id ELSE NEW.workflow_version_id END;
BEGIN
  IF EXISTS (SELECT 1 FROM workflow_version WHERE id = v_version AND published_at IS NOT NULL) THEN
    RAISE EXCEPTION 'WORKFLOW_VERSION_IMMUTABLE: la versión ya está publicada; crea una nueva';
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER status_immutable BEFORE INSERT OR UPDATE OR DELETE ON status
  FOR EACH ROW EXECUTE FUNCTION trg_workflow_version_immutable();
CREATE TRIGGER transition_immutable BEFORE INSERT OR UPDATE OR DELETE ON transition
  FOR EACH ROW EXECUTE FUNCTION trg_workflow_version_immutable();

-- Ciclos: un issue a lo sumo en un ciclo planificado o activo
CREATE FUNCTION trg_cycle_issue_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM cycle_issue ci JOIN cycle c ON c.id = ci.cycle_id
             WHERE ci.issue_id = NEW.issue_id AND ci.removed_at IS NULL AND ci.carried_to IS NULL
               AND c.status <> 'closed' AND ci.id <> NEW.id) THEN
    RAISE EXCEPTION 'CYCLE_ISSUE_ALREADY_PLANNED: el issue ya está en un ciclo planificado o activo';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM cycle c JOIN issue i ON i.team_id = c.team_id
                 WHERE c.id = NEW.cycle_id AND i.id = NEW.issue_id) THEN
    RAISE EXCEPTION 'CYCLE_TEAM_MISMATCH: el ciclo es de otro equipo';
  END IF;
  IF EXISTS (SELECT 1 FROM cycle WHERE id = NEW.cycle_id AND status = 'closed') THEN
    RAISE EXCEPTION 'CYCLE_CLOSED: un ciclo cerrado no cambia';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER cycle_issue_guard BEFORE INSERT ON cycle_issue
  FOR EACH ROW EXECUTE FUNCTION trg_cycle_issue_guard();

-- Releases: solo issues terminados; lo liberado no se reescribe; aprobar exige permiso
CREATE FUNCTION issues_releases.trg_release_issue_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NOT EXISTS (SELECT 1 FROM issues.issue WHERE id = NEW.issue_id AND status_category = 'completed') THEN
    RAISE EXCEPTION 'RELEASE_ISSUE_NOT_DONE: solo entran issues terminados';
  END IF;
  IF EXISTS (SELECT 1 FROM issues_releases.release
             WHERE id = CASE WHEN TG_OP = 'DELETE' THEN OLD.release_id ELSE NEW.release_id END
               AND status IN ('production', 'reverted')) THEN
    RAISE EXCEPTION 'RELEASE_IMMUTABLE: un release liberado no se reescribe; la corrección viaja en otro';
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER release_issue_guard BEFORE INSERT OR DELETE ON issues_releases.release_issue
  FOR EACH ROW EXECUTE FUNCTION issues_releases.trg_release_issue_guard();

CREATE FUNCTION issues_releases.trg_release_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status IN ('production', 'reverted', 'discarded') AND NOT (OLD.status = 'production' AND NEW.status = 'reverted') THEN
    RAISE EXCEPTION 'RELEASE_IMMUTABLE: un release liberado o descartado no cambia (solo se revierte)';
  END IF;
  IF NEW.status = 'approved' AND OLD.status <> 'approved' THEN
    IF NOT platform.fn_has_permission(platform.fn_current_member(), 'issues.release.approve') THEN
      RAISE EXCEPTION 'RELEASE_APPROVAL_DENIED: liberar exige issues.release.approve';
    END IF;
    NEW.approved_by := platform.fn_current_member();
    NEW.approved_at := now();
  END IF;
  IF NEW.status = 'production' AND OLD.status <> 'approved' THEN
    RAISE EXCEPTION 'RELEASE_NOT_APPROVED: solo un release aprobado pasa a producción';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER release_guard BEFORE UPDATE ON issues_releases.release
  FOR EACH ROW EXECUTE FUNCTION issues_releases.trg_release_guard();


-- =============================================================================
-- 12. LÓGICA: plantillas y workflows
-- =============================================================================
-- Valida una versión de workflow y la publica (invariantes de todo workflow válido)
CREATE FUNCTION fn_publish_workflow_version(p_version uuid) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_bad text;
BEGIN
  IF (SELECT count(*) FROM status WHERE workflow_version_id = p_version AND is_initial) <> 1 THEN
    RAISE EXCEPTION 'WORKFLOW_INVALID: debe haber un solo estado inicial, de categoría backlog';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM status WHERE workflow_version_id = p_version AND category = 'completed')
     OR NOT EXISTS (SELECT 1 FROM status WHERE workflow_version_id = p_version AND category = 'canceled') THEN
    RAISE EXCEPTION 'WORKFLOW_INVALID: faltan estados terminados o cancelados';
  END IF;
  -- Todo estado alcanzable desde el inicial (una transición sin origen sale de todo no terminal)
  WITH RECURSIVE reach(id) AS (
    SELECT id FROM status WHERE workflow_version_id = p_version AND is_initial
    UNION
    SELECT t.to_status_id FROM transition t JOIN status s ON s.workflow_version_id = p_version
    JOIN reach ON reach.id = s.id
    WHERE t.workflow_version_id = p_version
      AND (t.from_status_id = s.id OR (t.from_status_id IS NULL AND s.category NOT IN ('completed', 'canceled')))
  )
  SELECT string_agg(s.code, ', ') INTO v_bad FROM status s
  WHERE s.workflow_version_id = p_version AND s.id NOT IN (SELECT id FROM reach);
  IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'WORKFLOW_INVALID: estados inalcanzables: %', v_bad; END IF;
  -- Desde todo no terminal se puede cancelar
  SELECT string_agg(s.code, ', ') INTO v_bad FROM status s
  WHERE s.workflow_version_id = p_version AND s.category NOT IN ('completed', 'canceled')
    AND NOT EXISTS (SELECT 1 FROM transition t JOIN status d ON d.id = t.to_status_id
                    WHERE t.workflow_version_id = p_version AND d.category = 'canceled'
                      AND (t.from_status_id = s.id OR t.from_status_id IS NULL));
  IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'WORKFLOW_INVALID: no se puede cancelar desde: %', v_bad; END IF;
  -- Condiciones, validadores y acciones solo del catálogo
  SELECT string_agg(DISTINCT x, ', ') INTO v_bad FROM transition t,
    LATERAL (SELECT jsonb_array_elements_text(t.validators) x
             UNION ALL SELECT a->>'code' FROM jsonb_array_elements(t.actions) a) c
  WHERE t.workflow_version_id = p_version
    AND x NOT IN ('classified', 'template_fields', 'comment', 'reason', 'resolution', 'assignee',
                  'acceptance_criteria', 'evidence', 'reviewer', 'no_open_children',
                  'self_assign', 'set_resolution', 'increment_review_rejections', 'increment_reopens',
                  'rank_in_priority_group');
  IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'WORKFLOW_INVALID: códigos fuera del catálogo: %', v_bad; END IF;
  UPDATE workflow_version SET published_at = now() WHERE id = p_version;
END $$;

-- Aplica una plantilla a un equipo: tipos, resoluciones, workflow (versión publicada) y políticas
CREATE FUNCTION fn_apply_template(p_team uuid, p_template_code text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE tp template; v_wf uuid; v_ver uuid; v_n int; x jsonb;
BEGIN
  SELECT * INTO tp FROM template WHERE code = p_template_code ORDER BY version DESC LIMIT 1;
  IF tp.id IS NULL THEN RAISE EXCEPTION 'TEMPLATE_NOT_FOUND: %', p_template_code; END IF;

  FOR x IN SELECT * FROM jsonb_array_elements(tp.definition->'types') LOOP
    INSERT INTO issue_type(code, name, uses_severity, fields_schema)
    VALUES (x->>'code', x->>'name', coalesce((x->>'uses_severity')::boolean, false),
            coalesce(x->'fields_schema', '{"type":"object","properties":{}}'))
    ON CONFLICT (code) DO NOTHING;
    INSERT INTO team_issue_type(team_id, type_id) SELECT p_team, id FROM issue_type WHERE code = x->>'code'
    ON CONFLICT DO NOTHING;
  END LOOP;
  FOR x IN SELECT * FROM jsonb_array_elements(tp.definition->'resolutions') LOOP
    INSERT INTO resolution(code, name, class, type_codes, needs_original)
    VALUES (x->>'code', x->>'name', x->>'class',
            CASE WHEN x ? 'type_codes' THEN ARRAY(SELECT jsonb_array_elements_text(x->'type_codes')) END,
            coalesce((x->>'needs_original')::boolean, false))
    ON CONFLICT (code) DO NOTHING;
  END LOOP;

  INSERT INTO workflow(team_id) VALUES (p_team)
  ON CONFLICT (team_id) DO UPDATE SET team_id = EXCLUDED.team_id RETURNING id INTO v_wf;
  SELECT coalesce(max(version), 0) + 1 INTO v_n FROM workflow_version WHERE workflow_id = v_wf;
  INSERT INTO workflow_version(workflow_id, version, source_template_id) VALUES (v_wf, v_n, tp.id) RETURNING id INTO v_ver;
  INSERT INTO status(workflow_version_id, code, name, category, is_initial, is_waiting, sort)
  SELECT v_ver, s->>'code', s->>'name', (s->>'category')::status_category,
         coalesce((s->>'initial')::boolean, false), coalesce((s->>'waiting')::boolean, false), o::int
  FROM jsonb_array_elements(tp.definition->'statuses') WITH ORDINALITY AS e(s, o);
  INSERT INTO transition(workflow_version_id, code, command, from_status_id, to_status_id, step_type, event,
                         conditions, validators, actions)
  SELECT v_ver, t->>'code', t->>'command',
         (SELECT id FROM status WHERE workflow_version_id = v_ver AND code = t->>'from'),
         (SELECT id FROM status WHERE workflow_version_id = v_ver AND code = t->>'to'),
         coalesce(t->>'step', 'normal'), t->>'event', coalesce(t->'conditions', '{}'),
         coalesce(t->'validators', '[]'), coalesce(t->'actions', '[]')
  FROM jsonb_array_elements(tp.definition->'transitions') t;
  PERFORM fn_publish_workflow_version(v_ver);
  UPDATE workflow SET active_version_id = v_ver WHERE id = v_wf;

  INSERT INTO policy_setting(team_id, policy_code, enabled, params)
  SELECT p_team, p.code, true, p.default_params FROM policy p
  WHERE p.code IN (SELECT jsonb_array_elements_text(tp.definition->'policies'))
  ON CONFLICT DO NOTHING;
  UPDATE team SET template_id = tp.id,
                  estimation_scale = coalesce(tp.definition->>'estimation_scale', estimation_scale)
  WHERE id = p_team;
  RETURN v_ver;
END $$;


-- =============================================================================
-- 13. LÓGICA: el motor de transiciones
-- =============================================================================
-- Validadores del catálogo:  classified, template_fields, comment, reason, resolution, assignee,
--   acceptance_criteria, evidence, reviewer, no_open_children
-- Acciones del catálogo (solo sobre el propio issue): self_assign, set_resolution{value},
--   increment_review_rejections, increment_reopens, rank_in_priority_group
-- Invariantes del motor (no configurables): solo transiciones declaradas; versión esperada;
--   idempotencia por request_id; entrar a terminal exige resolución de la clase correcta y salir la
--   limpia; el éxito solo por un paso de validación (revisión o aprobación); en un paso de revisión
--   quien aprueba no es el assignee; un evento por transición, en el outbox, en la misma transacción.
CREATE FUNCTION fn_transition(p_issue uuid, p_command text, p_actor uuid, p_expected_version integer,
                              p_request_id uuid DEFAULT NULL, p_params jsonb DEFAULT '{}')
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
  i issue; t transition; s_from status; s_to status; ty issue_type; res resolution;
  v text; a jsonb; v_reason text := nullif(btrim(p_params->>'reason'), '');
  v_res_code text := p_params->>'resolution'; v_original uuid := (p_params->>'duplicate_of')::uuid;
  v_actor_type text := fn_actor_type(p_actor); v_err text; v_lo text; v_hi text; v_prank int;
BEGIN
  IF p_request_id IS NOT NULL THEN
    SELECT result_version INTO v_prank FROM command_request WHERE request_id = p_request_id;
    IF FOUND THEN RETURN v_prank; END IF;  -- el mismo comando repetido no se aplica dos veces
  END IF;

  SELECT * INTO i FROM issue WHERE id = p_issue FOR UPDATE;
  IF i.id IS NULL OR (p_actor IS NOT NULL AND NOT fn_can_read(p_actor, p_issue)) THEN
    RAISE EXCEPTION 'ISSUE_NOT_FOUND: el issue no existe o no es visible';  -- no revela que existe
  END IF;
  IF i.archived_at IS NOT NULL THEN RAISE EXCEPTION 'ISSUE_ARCHIVED: restaura el issue primero'; END IF;
  IF i.version <> p_expected_version THEN
    RAISE EXCEPTION 'ISSUE_VERSION_CONFLICT: el issue cambió (versión % y se esperaba %)', i.version, p_expected_version;
  END IF;

  SELECT * INTO s_from FROM status WHERE id = i.status_id;
  SELECT * INTO t FROM transition
  WHERE workflow_version_id = i.workflow_version_id AND command = p_command
    AND (from_status_id = i.status_id
         OR (from_status_id IS NULL AND i.status_category NOT IN ('completed', 'canceled')))
  ORDER BY from_status_id NULLS LAST LIMIT 1;
  IF t.id IS NULL THEN
    RAISE EXCEPTION 'TRANSITION_NOT_ALLOWED: «%» no existe desde %', p_command, s_from.name;
  END IF;
  SELECT * INTO s_to FROM status WHERE id = t.to_status_id;
  SELECT * INTO ty FROM issue_type WHERE id = i.type_id;

  -- 1. Condición: ¿puede este actor?
  IF NOT fn_condition_ok(t.conditions, i, p_actor) THEN
    RAISE EXCEPTION 'TRANSITION_FORBIDDEN: no puedes ejecutar «%» en este issue', p_command;
  END IF;
  IF t.step_type = 'review' AND p_actor = i.assignee_id THEN
    RAISE EXCEPTION 'SELF_REVIEW_FORBIDDEN: quien trabajó el issue no aprueba su propia revisión';
  END IF;

  -- 2. Acciones previas que alimentan validadores (sobre la copia en memoria)
  FOR a IN SELECT * FROM jsonb_array_elements(t.actions) LOOP
    CASE a->>'code'
      WHEN 'self_assign' THEN
        IF i.assignee_id IS NULL THEN i.assignee_id := p_actor; END IF;
      WHEN 'set_resolution' THEN v_res_code := coalesce(v_res_code, a->>'value');
      WHEN 'increment_review_rejections' THEN i.review_rejections := i.review_rejections + 1;
      WHEN 'increment_reopens' THEN i.reopen_count := i.reopen_count + 1;
      ELSE NULL;
    END CASE;
  END LOOP;
  IF p_params ? 'reviewer' THEN i.reviewer_id := (p_params->>'reviewer')::uuid; END IF;
  IF p_params ? 'priority' THEN i.priority_id := (SELECT id FROM priority WHERE code = p_params->>'priority'); END IF;

  -- 3. Validadores: ¿están los datos?
  FOR v IN SELECT jsonb_array_elements_text(t.validators) LOOP
    CASE v
      WHEN 'classified' THEN
        IF i.priority_id IS NULL THEN RAISE EXCEPTION 'CLASSIFICATION_REQUIRED: falta la prioridad'; END IF;
      WHEN 'template_fields' THEN
        v_err := fn_custom_fields_error(ty.fields_schema, i.custom_fields, true);
        IF v_err IS NOT NULL THEN RAISE EXCEPTION 'TEMPLATE_FIELDS_REQUIRED: %', v_err; END IF;
      WHEN 'comment' THEN
        IF nullif(btrim(p_params->>'comment'), '') IS NULL THEN
          RAISE EXCEPTION 'COMMENT_REQUIRED: esta transición se registra con un comentario'; END IF;
      WHEN 'reason' THEN
        IF v_reason IS NULL THEN RAISE EXCEPTION 'REASON_REQUIRED: indica el motivo'; END IF;
      WHEN 'resolution' THEN
        IF v_res_code IS NULL THEN RAISE EXCEPTION 'RESOLUTION_REQUIRED: indica cómo terminó'; END IF;
      WHEN 'assignee' THEN
        IF i.assignee_id IS NULL THEN RAISE EXCEPTION 'ASSIGNEE_REQUIRED: no se inicia trabajo sin assignee'; END IF;
      WHEN 'acceptance_criteria' THEN
        IF nullif(btrim(i.acceptance_criteria), '') IS NULL THEN
          RAISE EXCEPTION 'ACCEPTANCE_CRITERIA_REQUIRED: define los criterios de aceptación'; END IF;
      WHEN 'evidence' THEN
        IF nullif(btrim(p_params->>'evidence'), '') IS NULL THEN
          RAISE EXCEPTION 'EVIDENCE_REQUIRED: adjunta la evidencia (PR, rama o nota)'; END IF;
      WHEN 'reviewer' THEN
        IF i.reviewer_id IS NULL THEN RAISE EXCEPTION 'REVIEWER_REQUIRED: elige quién revisa'; END IF;
        IF i.reviewer_id = i.assignee_id THEN
          RAISE EXCEPTION 'REVIEWER_IS_ASSIGNEE: quien trabaja el issue no lo revisa'; END IF;
      WHEN 'no_open_children' THEN
        IF EXISTS (SELECT 1 FROM issue c WHERE c.parent_id = i.id AND c.archived_at IS NULL
                   AND c.status_category NOT IN ('completed', 'canceled')) THEN
          RAISE EXCEPTION 'OPEN_CHILDREN: el padre no se resuelve con sub-issues abiertos'; END IF;
      ELSE RAISE EXCEPTION 'VALIDATOR_UNKNOWN: %', v;
    END CASE;
  END LOOP;

  -- 4. Invariantes de resolución
  IF s_to.category IN ('completed', 'canceled') THEN
    IF v_res_code IS NULL THEN RAISE EXCEPTION 'RESOLUTION_REQUIRED: indica cómo terminó'; END IF;
    SELECT * INTO res FROM resolution WHERE code = v_res_code;
    IF res.id IS NULL THEN RAISE EXCEPTION 'RESOLUTION_NOT_FOUND: %', v_res_code; END IF;
    IF (s_to.category = 'completed') <> (res.class = 'success') THEN
      RAISE EXCEPTION 'RESOLUTION_CLASS_MISMATCH: «%» no corresponde a un estado %', res.name, s_to.category;
    END IF;
    IF res.type_codes IS NOT NULL AND NOT ty.code = ANY (res.type_codes) THEN
      RAISE EXCEPTION 'RESOLUTION_NOT_FOR_TYPE: «%» no aplica a %', res.name, ty.name;
    END IF;
    IF res.class = 'success' AND t.step_type = 'normal'
       AND NOT EXISTS (SELECT 1 FROM approval WHERE issue_id = i.id AND decision = 'approved' AND superseded_at IS NULL) THEN
      RAISE EXCEPTION 'SUCCESS_REQUIRES_VALIDATION: el éxito pasa por revisión o aprobación';
    END IF;
    IF res.needs_original THEN
      IF v_original IS NULL THEN RAISE EXCEPTION 'DUPLICATE_OF_REQUIRED: indica el issue original'; END IF;
      INSERT INTO issue_relation(source_id, target_id, type, created_by) VALUES (i.id, v_original, 'duplicates', p_actor);
    END IF;
    i.resolution_id := res.id;
    i.resolved_at := now();
  ELSIF s_from.category IN ('completed', 'canceled') THEN
    i.resolution_id := NULL;               -- salir de un terminal limpia resolución y fecha
    i.resolved_at := NULL;
  END IF;

  -- 5. Pasos de aprobación quedan registrados; una reapertura invalida las anteriores
  IF t.step_type = 'approval' THEN
    INSERT INTO approval(issue_id, transition_id, approver_id, decision, reason)
    VALUES (i.id, t.id, p_actor, CASE WHEN s_to.category = 'canceled' THEN 'rejected' ELSE 'approved' END, v_reason);
  END IF;
  IF t.actions @> '[{"code":"increment_reopens"}]' THEN
    UPDATE approval SET superseded_at = now() WHERE issue_id = i.id AND superseded_at IS NULL;
  END IF;

  -- 6. Orden del backlog: entra al final de su grupo de prioridad
  IF t.actions @> '[{"code":"rank_in_priority_group"}]' THEN
    v_prank := coalesce((SELECT rank FROM priority WHERE id = i.priority_id), 99);
    SELECT max(x.rank) INTO v_lo FROM issue x LEFT JOIN priority p ON p.id = x.priority_id
    WHERE x.team_id = i.team_id AND x.status_category = 'unstarted' AND x.id <> i.id AND x.archived_at IS NULL
      AND coalesce(p.rank, 99) <= v_prank;
    SELECT min(x.rank) INTO v_hi FROM issue x LEFT JOIN priority p ON p.id = x.priority_id
    WHERE x.team_id = i.team_id AND x.status_category = 'unstarted' AND x.id <> i.id AND x.archived_at IS NULL
      AND coalesce(p.rank, 99) > v_prank AND (v_lo IS NULL OR x.rank > v_lo);
    i.rank := fn_rank_between(v_lo, v_hi);
  END IF;

  -- 7. Cambio de estado y fechas derivadas por categoría
  IF s_to.category = 'started' AND i.started_at IS NULL THEN i.started_at := now(); END IF;
  PERFORM set_config('issues.engine', 'on', true);
  UPDATE issue SET status_id = s_to.id, status_category = s_to.category, resolution_id = i.resolution_id,
                   resolved_at = i.resolved_at, started_at = i.started_at, last_transition_at = now(),
                   assignee_id = i.assignee_id, reviewer_id = i.reviewer_id, priority_id = i.priority_id,
                   review_rejections = i.review_rejections, reopen_count = i.reopen_count, rank = i.rank
  WHERE id = i.id RETURNING version INTO v_prank;
  PERFORM set_config('issues.engine', 'off', true);

  IF p_params ? 'comment' AND p_actor IS NOT NULL THEN
    INSERT INTO comment(issue_id, author_id, body) VALUES (i.id, p_actor, p_params->>'comment');
  END IF;
  INSERT INTO issue_activity(issue_id, actor_type, actor_id, kind, field, old_value, new_value,
                             from_category, to_category, reason)
  VALUES (i.id, v_actor_type, p_actor, 'transition', 'status', to_jsonb(s_from.name), to_jsonb(s_to.name),
          s_from.category, s_to.category, v_reason);
  PERFORM platform.fn_emit('issues.' || t.event, 'issue', i.id,
    jsonb_build_object('key', fn_issue_key(i.id), 'command', p_command, 'transition', t.code,
                       'from', s_from.code, 'to', s_to.code, 'from_category', s_from.category,
                       'to_category', s_to.category, 'resolution', v_res_code, 'reason', v_reason,
                       'evidence', p_params->>'evidence'),
    v_actor_type, p_actor);
  IF p_request_id IS NOT NULL THEN
    INSERT INTO command_request(request_id, issue_id, command, result_version) VALUES (p_request_id, i.id, p_command, v_prank);
  END IF;
  RETURN v_prank;
END $$;

-- Transiciones disponibles para un actor: lo que la interfaz muestra (ADR: la interfaz pregunta, no replica)
CREATE FUNCTION fn_available_transitions(p_issue uuid, p_actor uuid)
RETURNS TABLE (command text, to_status text, step_type text, validators jsonb) LANGUAGE sql STABLE AS $$
  SELECT t.command, s.name, t.step_type, t.validators
  FROM issue i
  JOIN transition t ON t.workflow_version_id = i.workflow_version_id
   AND (t.from_status_id = i.status_id OR (t.from_status_id IS NULL AND i.status_category NOT IN ('completed', 'canceled')))
  JOIN status s ON s.id = t.to_status_id
  WHERE i.id = p_issue AND fn_can_read(p_actor, p_issue) AND fn_condition_ok(t.conditions, i, p_actor)
    AND NOT (t.step_type = 'review' AND i.assignee_id = p_actor)
  ORDER BY t.code
$$;


-- =============================================================================
-- 14. LÓGICA: comandos sobre el issue fuera del workflow
-- =============================================================================
CREATE FUNCTION fn_create_issue(p_team uuid, p_type_code text, p_title text, p_reporter uuid,
                                p_params jsonb DEFAULT '{}') RETURNS uuid
LANGUAGE plpgsql AS $$
DECLARE v_id uuid; v_number int; v_ver uuid; st status;
BEGIN
  IF NOT fn_can(p_reporter, 'issues.issue.create', p_team) THEN
    RAISE EXCEPTION 'PERMISSION_DENIED: no puedes reportar issues en este equipo';
  END IF;
  SELECT active_version_id INTO v_ver FROM workflow WHERE team_id = p_team;
  SELECT * INTO st FROM status WHERE workflow_version_id = v_ver AND is_initial;
  UPDATE team SET issue_counter = issue_counter + 1 WHERE id = p_team AND archived_at IS NULL
  RETURNING issue_counter INTO v_number;
  IF v_number IS NULL THEN RAISE EXCEPTION 'TEAM_NOT_FOUND: el equipo no existe o está archivado'; END IF;
  INSERT INTO issue(team_id, number, type_id, title, description, acceptance_criteria, workflow_version_id,
                    status_id, status_category, priority_id, severity_id, reporter_id, parent_id, custom_fields, due_date)
  VALUES (p_team, v_number, (SELECT id FROM issue_type WHERE code = p_type_code), p_title,
          p_params->>'description', p_params->>'acceptance_criteria', v_ver, st.id, st.category,
          (SELECT id FROM priority WHERE code = p_params->>'priority'),
          (SELECT id FROM severity WHERE code = p_params->>'severity'),
          p_reporter, (p_params->>'parent_id')::uuid, coalesce(p_params->'custom_fields', '{}'),
          (p_params->>'due_date')::date)
  RETURNING id INTO v_id;
  INSERT INTO issue_watcher(issue_id, member_id) VALUES (v_id, p_reporter);
  INSERT INTO issue_activity(issue_id, actor_type, actor_id, kind, to_category)
  VALUES (v_id, fn_actor_type(p_reporter), p_reporter, 'created', st.category);
  PERFORM platform.fn_emit('issues.IssueReportado', 'issue', v_id,
    jsonb_build_object('key', fn_issue_key(v_id), 'type', p_type_code, 'title', p_title),
    fn_actor_type(p_reporter), p_reporter);
  RETURN v_id;
END $$;

-- Asignar: con issues.issue.assign, o autoasignarse lo que no tiene assignee y no empezó
CREATE FUNCTION fn_assign(p_issue uuid, p_assignee uuid, p_actor uuid, p_expected_version integer)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE i issue; v_new int;
BEGIN
  SELECT * INTO i FROM issue WHERE id = p_issue FOR UPDATE;
  IF i.id IS NULL OR NOT fn_can_read(p_actor, p_issue) THEN RAISE EXCEPTION 'ISSUE_NOT_FOUND: el issue no existe o no es visible'; END IF;
  IF i.version <> p_expected_version THEN RAISE EXCEPTION 'ISSUE_VERSION_CONFLICT: el issue cambió'; END IF;
  IF NOT (fn_can(p_actor, 'issues.issue.assign', i.team_id)
          OR (fn_can(p_actor, 'issues.issue.assign_self', i.team_id) AND p_assignee = p_actor
              AND i.assignee_id IS NULL AND i.status_category IN ('backlog', 'unstarted'))) THEN
    RAISE EXCEPTION 'ASSIGN_FORBIDDEN: no puedes asignar este issue';
  END IF;
  PERFORM set_config('app.member_id', coalesce(p_actor::text, ''), true);
  UPDATE issue SET assignee_id = p_assignee WHERE id = p_issue RETURNING version INTO v_new;
  PERFORM platform.fn_emit('issues.IssueAsignado', 'issue', p_issue,
    jsonb_build_object('key', fn_issue_key(p_issue), 'from', i.assignee_id, 'to', p_assignee),
    fn_actor_type(p_actor), p_actor);
  RETURN v_new;
END $$;

-- Elegir reviewer: el assignee lo elige la primera vez; cambiarlo es del triager o líder
CREATE FUNCTION fn_set_reviewer(p_issue uuid, p_reviewer uuid, p_actor uuid, p_expected_version integer)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE i issue; v_new int;
BEGIN
  SELECT * INTO i FROM issue WHERE id = p_issue FOR UPDATE;
  IF i.id IS NULL OR NOT fn_can_read(p_actor, p_issue) THEN RAISE EXCEPTION 'ISSUE_NOT_FOUND: el issue no existe o no es visible'; END IF;
  IF i.version <> p_expected_version THEN RAISE EXCEPTION 'ISSUE_VERSION_CONFLICT: el issue cambió'; END IF;
  IF NOT (fn_can(p_actor, 'issues.issue.triage', i.team_id) OR (i.reviewer_id IS NULL AND i.assignee_id = p_actor)) THEN
    RAISE EXCEPTION 'REVIEWER_CHANGE_FORBIDDEN: elige el assignee; cambiarlo es del triager';
  END IF;
  PERFORM set_config('app.member_id', coalesce(p_actor::text, ''), true);
  UPDATE issue SET reviewer_id = p_reviewer WHERE id = p_issue RETURNING version INTO v_new;
  RETURN v_new;
END $$;

-- Comentar: avisa a quién se mencionó sin acceso (la mención no da acceso)
CREATE FUNCTION fn_comment(p_issue uuid, p_actor uuid, p_body text, p_mentions uuid[] DEFAULT '{}')
RETURNS TABLE (comment_id uuid, mentioned_without_access uuid[]) LANGUAGE plpgsql AS $$
DECLARE v_team uuid; v_id uuid;
BEGIN
  SELECT team_id INTO v_team FROM issue WHERE id = p_issue;
  IF v_team IS NULL OR NOT fn_can_read(p_actor, p_issue) THEN RAISE EXCEPTION 'ISSUE_NOT_FOUND: el issue no existe o no es visible'; END IF;
  IF NOT fn_can(p_actor, 'issues.issue.comment', v_team) THEN
    RAISE EXCEPTION 'PERMISSION_DENIED: no puedes comentar en este equipo';
  END IF;
  INSERT INTO comment(issue_id, author_id, body, mentions) VALUES (p_issue, p_actor, p_body, p_mentions)
  RETURNING id INTO v_id;
  PERFORM platform.fn_emit('issues.ComentarioAgregado', 'comment', v_id,
    jsonb_build_object('issue_id', p_issue, 'mentions', p_mentions), fn_actor_type(p_actor), p_actor);
  RETURN QUERY SELECT v_id, coalesce(array_agg(m) FILTER (WHERE NOT fn_can_read(m, p_issue)), '{}')
               FROM unnest(p_mentions) m;
END $$;

-- Relacionar: ambos visibles y permiso; las garantías del grafo las pone trg_relation_guard
CREATE FUNCTION fn_relate(p_source uuid, p_target uuid, p_type text, p_actor uuid, p_reason text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT fn_can_read(p_actor, p_source) OR NOT fn_can_read(p_actor, p_target) THEN
    RAISE EXCEPTION 'ISSUE_NOT_FOUND: el issue no existe o no es visible';
  END IF;
  IF NOT fn_can(p_actor, 'issues.issue.relate', (SELECT team_id FROM issue WHERE id = p_source)) THEN
    RAISE EXCEPTION 'PERMISSION_DENIED: no puedes relacionar issues en este equipo';
  END IF;
  PERFORM set_config('app.member_id', coalesce(p_actor::text, ''), true);
  INSERT INTO issue_relation(source_id, target_id, type, reason, created_by)
  VALUES (p_source, p_target, p_type, p_reason, p_actor) RETURNING id INTO v_id;
  RETURN v_id;
END $$;

-- Relaciones de un issue vistas por un actor: la relación se muestra, el issue sin acceso no
CREATE FUNCTION fn_issue_relations(p_issue uuid, p_actor uuid)
RETURNS TABLE (relation text, other_key text, other_title text) LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN r.source_id = p_issue OR r.type = 'relates' THEN r.type
              ELSE CASE r.type WHEN 'blocks' THEN 'blocked_by' WHEN 'duplicates' THEN 'duplicated_by'
                               ELSE 'caused_by' END END,
         CASE WHEN fn_can_read(p_actor, o.id) THEN fn_issue_key(o.id) END,
         CASE WHEN fn_can_read(p_actor, o.id) THEN o.title ELSE 'Issue sin acceso' END
  FROM issue_relation r
  JOIN issue o ON o.id = CASE WHEN r.source_id = p_issue THEN r.target_id ELSE r.source_id END
  WHERE (r.source_id = p_issue OR r.target_id = p_issue) AND fn_can_read(p_actor, p_issue)
  ORDER BY 1, 2
$$;

-- Búsqueda: el filtro de visibilidad va en la consulta, antes de contar y paginar
CREATE FUNCTION fn_search(p_actor uuid, p_text text, p_limit int DEFAULT 50)
RETURNS TABLE (key text, title text, total bigint) LANGUAGE sql STABLE AS $$
  WITH hits AS (
    SELECT i.id, i.title, ts_rank(i.search_vector, q) AS rnk
    FROM issue i, websearch_to_tsquery('spanish', p_text) q
    WHERE i.search_vector @@ q AND fn_can_read(p_actor, i.id)
  )
  SELECT fn_issue_key(id), title, count(*) OVER () FROM hits ORDER BY rnk DESC, id LIMIT p_limit
$$;

-- Mover a otro equipo: toma su workflow; el estado se mapea por categoría; la clave vieja redirige
CREATE FUNCTION fn_move_to_team(p_issue uuid, p_team uuid, p_actor uuid, p_expected_version integer)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE i issue; v_ver uuid; st status; v_old_key text; v_number int; v_last text;
BEGIN
  SELECT * INTO i FROM issue WHERE id = p_issue FOR UPDATE;
  IF i.id IS NULL OR NOT fn_can_read(p_actor, p_issue) THEN RAISE EXCEPTION 'ISSUE_NOT_FOUND: el issue no existe o no es visible'; END IF;
  IF i.version <> p_expected_version THEN RAISE EXCEPTION 'ISSUE_VERSION_CONFLICT: el issue cambió'; END IF;
  IF i.status_category IN ('completed', 'canceled') THEN RAISE EXCEPTION 'ISSUE_CLOSED_IMMUTABLE: reábrelo antes de moverlo'; END IF;
  IF NOT (fn_can(p_actor, 'issues.issue.triage', i.team_id) AND fn_can(p_actor, 'issues.issue.create', p_team)) THEN
    RAISE EXCEPTION 'PERMISSION_DENIED: mover exige triage en el origen y crear en el destino';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM team_issue_type WHERE team_id = p_team AND type_id = i.type_id) THEN
    RAISE EXCEPTION 'TYPE_NOT_IN_TEAM: el equipo destino no usa este tipo; cámbialo antes';
  END IF;
  SELECT active_version_id INTO v_ver FROM workflow WHERE team_id = p_team;
  SELECT * INTO st FROM status WHERE workflow_version_id = v_ver AND category = i.status_category
  ORDER BY sort LIMIT 1;
  IF st.id IS NULL THEN  -- el destino no tiene esa categoría: vuelve a su triage
    SELECT * INTO st FROM status WHERE workflow_version_id = v_ver AND is_initial;
  END IF;
  v_old_key := fn_issue_key(i.id);
  UPDATE team SET issue_counter = issue_counter + 1 WHERE id = p_team RETURNING issue_counter INTO v_number;
  SELECT max(rank) INTO v_last FROM issue WHERE team_id = p_team AND status_category = 'unstarted';
  PERFORM set_config('issues.engine', 'on', true);
  UPDATE issue SET team_id = p_team, number = v_number, workflow_version_id = v_ver, status_id = st.id,
                   status_category = st.category, last_transition_at = now(),
                   rank = CASE WHEN st.category = 'unstarted' THEN fn_rank_between(v_last, NULL) END,
                   assignee_id = CASE WHEN fn_can(assignee_id, 'issues.issue.work', p_team) THEN assignee_id END,
                   reviewer_id = CASE WHEN fn_can(reviewer_id, 'issues.issue.review', p_team) THEN reviewer_id END
  WHERE id = i.id;
  PERFORM set_config('issues.engine', 'off', true);
  INSERT INTO issue_key_alias(key, issue_id) VALUES (v_old_key, i.id);
  INSERT INTO issue_activity(issue_id, actor_type, actor_id, kind, field, old_value, new_value, from_category, to_category)
  VALUES (i.id, fn_actor_type(p_actor), p_actor, 'moved', 'team', to_jsonb(v_old_key), to_jsonb(fn_issue_key(i.id)),
          i.status_category, st.category);
  PERFORM platform.fn_emit('issues.IssueMovidoDeEquipo', 'issue', i.id,
    jsonb_build_object('from_key', v_old_key, 'to_key', fn_issue_key(i.id), 'to_status', st.code),
    fn_actor_type(p_actor), p_actor);
  RETURN fn_issue_key(i.id);
END $$;


-- =============================================================================
-- 15. LÓGICA: ciclos
-- =============================================================================
CREATE FUNCTION fn_start_cycle(p_cycle uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  UPDATE cycle SET status = 'active', started_at = now() WHERE id = p_cycle AND status = 'planned';
  IF NOT FOUND THEN RAISE EXCEPTION 'CYCLE_NOT_PLANNED: solo se inicia un ciclo planificado'; END IF;
  -- Foto del compromiso: lo que está al iniciar; lo que entre después es alcance agregado
  UPDATE cycle_issue SET is_commitment = true WHERE cycle_id = p_cycle AND removed_at IS NULL;
END $$;

-- Cerrar: lo no terminado pasa al siguiente ciclo marcado como arrastrado; ningún issue cambia de estado
CREATE FUNCTION fn_close_cycle(p_cycle uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE c cycle; v_next uuid; v_days int;
BEGIN
  SELECT * INTO c FROM cycle WHERE id = p_cycle FOR UPDATE;
  IF c.status <> 'active' THEN RAISE EXCEPTION 'CYCLE_NOT_ACTIVE: solo se cierra el ciclo activo'; END IF;
  SELECT coalesce(cycle_days, c.ends_on - c.starts_on) INTO v_days FROM team WHERE id = c.team_id;
  SELECT id INTO v_next FROM cycle WHERE team_id = c.team_id AND number = c.number + 1;
  IF v_next IS NULL THEN
    INSERT INTO cycle(team_id, number, starts_on, ends_on)
    VALUES (c.team_id, c.number + 1, c.ends_on, c.ends_on + v_days) RETURNING id INTO v_next;
  END IF;
  UPDATE cycle_issue ci SET carried_to = v_next
  FROM issue i WHERE i.id = ci.issue_id AND ci.cycle_id = p_cycle AND ci.removed_at IS NULL
    AND i.status_category NOT IN ('completed', 'canceled');
  UPDATE cycle SET status = 'closed', closed_at = now() WHERE id = p_cycle;
  INSERT INTO cycle_issue(cycle_id, issue_id, carried_over)
  SELECT v_next, issue_id, true FROM cycle_issue WHERE cycle_id = p_cycle AND carried_to = v_next;
  RETURN v_next;
END $$;


-- =============================================================================
-- 16. VISTAS
-- =============================================================================
CREATE VIEW v_issue AS
SELECT i.id, t.key || '-' || i.number AS key, t.key AS team, i.title, ty.code AS type, s.name AS status,
       i.status_category, r.code AS resolution, p.code AS priority, i.assignee_id, i.reviewer_id, i.rank,
       i.version, i.created_at, i.started_at, i.resolved_at
FROM issue i JOIN team t ON t.id = i.team_id JOIN issue_type ty ON ty.id = i.type_id
JOIN status s ON s.id = i.status_id LEFT JOIN resolution r ON r.id = i.resolution_id
LEFT JOIN priority p ON p.id = i.priority_id
WHERE i.archived_at IS NULL;

-- Bloqueo: condición derivada de relaciones, no un estado
CREATE VIEW v_blocked_issue AS
SELECT r.target_id AS issue_id, r.source_id AS blocker_id, r.reason, r.created_at AS blocked_since
FROM issue_relation r JOIN issue b ON b.id = r.source_id
WHERE r.type = 'blocks' AND b.status_category NOT IN ('completed', 'canceled');

-- Intervalos por categoría, derivados del historial (base de todas las métricas de tiempo)
CREATE VIEW v_category_interval AS
SELECT a.issue_id, a.to_category AS category, a.occurred_at AS entered_at,
       lead(a.occurred_at) OVER (PARTITION BY a.issue_id ORDER BY a.occurred_at, a.id) AS left_at
FROM issue_activity a
WHERE a.kind IN ('created', 'transition', 'moved') AND a.to_category IS NOT NULL;

-- Lead time y cycle time por issue terminado (los cancelados no cuentan)
CREATE VIEW v_issue_flow_time AS
SELECT i.id AS issue_id, i.team_id, i.created_at, i.started_at, i.resolved_at,
       i.resolved_at - i.created_at AS lead_time,
       i.resolved_at - i.started_at AS cycle_time
FROM issue i WHERE i.status_category = 'completed' AND i.archived_at IS NULL;

-- Percentiles 50, 85 y 95 del cycle time por equipo, en horas
CREATE VIEW v_team_cycle_time AS
SELECT team_id, count(*) AS issues,
       round((percentile_cont(0.50) WITHIN GROUP (ORDER BY extract(epoch FROM cycle_time)) / 3600)::numeric, 1) AS p50_h,
       round((percentile_cont(0.85) WITHIN GROUP (ORDER BY extract(epoch FROM cycle_time)) / 3600)::numeric, 1) AS p85_h,
       round((percentile_cont(0.95) WITHIN GROUP (ORDER BY extract(epoch FROM cycle_time)) / 3600)::numeric, 1) AS p95_h
FROM v_issue_flow_time WHERE cycle_time IS NOT NULL GROUP BY team_id;

-- Resumen del ciclo: comprometido, agregado, retirado, completado, arrastrado al siguiente y recibido del anterior
CREATE VIEW v_cycle_summary AS
SELECT c.id AS cycle_id, c.team_id, c.number, c.status,
       count(*) FILTER (WHERE ci.is_commitment) AS committed,
       count(*) FILTER (WHERE NOT ci.is_commitment AND NOT ci.carried_over AND c.started_at IS NOT NULL
                        AND ci.added_at > c.started_at) AS added,
       count(*) FILTER (WHERE ci.removed_at IS NOT NULL) AS removed,
       count(*) FILTER (WHERE i.status_category = 'completed' AND ci.removed_at IS NULL AND ci.carried_to IS NULL) AS completed,
       count(*) FILTER (WHERE ci.carried_to IS NOT NULL) AS carried,
       count(*) FILTER (WHERE ci.carried_over) AS carried_in,
       sum(i.estimate) FILTER (WHERE i.status_category = 'completed' AND ci.removed_at IS NULL AND ci.carried_to IS NULL) AS velocity
FROM cycle c LEFT JOIN cycle_issue ci ON ci.cycle_id = c.id LEFT JOIN issue i ON i.id = ci.issue_id
GROUP BY c.id;

-- =============================================================================
-- 16b. LÓGICA: proyectos (contenedor temporal que cruza equipos; el equipo es el hogar del issue)
-- =============================================================================
-- Un proyecto pertenece al menos a un equipo desde que nace y nunca se queda sin ninguno.
-- Restricción diferida: el proyecto y su primer equipo se crean en la misma transacción.
CREATE FUNCTION trg_project_needs_team() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_project uuid;
BEGIN
  IF TG_TABLE_NAME = 'project' THEN v_project := NEW.id; ELSE v_project := OLD.project_id; END IF;
  IF EXISTS (SELECT 1 FROM project WHERE id = v_project)
     AND NOT EXISTS (SELECT 1 FROM project_team WHERE project_id = v_project) THEN
    RAISE EXCEPTION 'PROJECT_TEAM_REQUIRED: un proyecto pertenece al menos a un equipo';
  END IF;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER project_needs_team AFTER INSERT ON project
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_project_needs_team();
CREATE CONSTRAINT TRIGGER project_team_last AFTER DELETE ON project_team
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_project_needs_team();

-- Un issue entra a un proyecto solo si su equipo participa; si no participa, se suma, con aviso
-- (evento) a los responsables. El issue no se mueve de equipo.
CREATE FUNCTION trg_issue_project_team() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.project_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM project_team WHERE project_id = NEW.project_id AND team_id = NEW.team_id) THEN
    INSERT INTO project_team(project_id, team_id) VALUES (NEW.project_id, NEW.team_id);
    PERFORM platform.fn_emit('issues.EquipoSumadoAProyecto', 'project', NEW.project_id,
                             jsonb_build_object('team_id', NEW.team_id, 'by_issue_id', NEW.id),
                             fn_actor_type(platform.fn_current_member()));
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER issue_project_team AFTER INSERT OR UPDATE OF project_id, team_id ON issue
  FOR EACH ROW EXECUTE FUNCTION trg_issue_project_team();

-- ¿Puede ver el proyecto? Si puede ver al menos uno de sus equipos. Los issues de un equipo
-- privado dentro del proyecto siguen la regla de fn_can_read (acceso indirecto).
CREATE FUNCTION fn_can_read_team(p_member uuid, p_team uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM team t JOIN platform.member m ON m.id = p_member
    WHERE t.id = p_team AND m.status = 'active'
      AND ((t.visibility = 'public' AND m.type <> 'external' AND EXISTS (
              SELECT 1 FROM platform.role_assignment ra JOIN platform.role_permission rp ON rp.role_id = ra.role_id
              WHERE ra.member_id = m.id AND rp.permission_code = 'issues.issue.read' AND ra.revoked_at IS NULL
                AND (ra.expires_at IS NULL OR ra.expires_at > now())
                AND ra.scope_type IN ('tenant', 'issues.team')))
           OR fn_can(m.id, 'issues.issue.read', t.id)))
$$;
CREATE FUNCTION fn_can_read_project(p_member uuid, p_project uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM project_team pt WHERE pt.project_id = p_project
                 AND fn_can_read_team(p_member, pt.team_id))
$$;

-- =============================================================================
-- 16c. VISTAS: lo que el módulo expone al motor común de plataforma
-- =============================================================================
-- El motor (platform.saved_view) valida y guarda vistas; el módulo declara qué se lista, con qué
-- campos y capacidades, y cómo se decide la lectura de un equipo. Editar desde una vista es siempre
-- un comando del módulo (edit_command): el estado se cambia con una transición, nunca en la celda.
INSERT INTO platform.view_entity(code, module, name, read_permission, scope_type, scope_read_check, layouts) VALUES
  ('issues.issue',   'issues', 'Issues',    'issues.issue.read', 'issues.team', 'issues.fn_can_read_team',
   ARRAY['list', 'table', 'board', 'calendar', 'chart']),
  ('issues.project', 'issues', 'Proyectos', 'issues.issue.read', 'issues.team', 'issues.fn_can_read_team',
   ARRAY['list', 'table', 'board', 'timeline']);
INSERT INTO platform.view_field(entity_code, code, name, data_type, source, filterable, sortable, groupable, aggregable, edit_command)
VALUES
  ('issues.issue', 'key',             'Clave',             'text',          'computed', true,  true,  false, false, NULL),
  ('issues.issue', 'title',           'Título',            'text',          'column',   true,  true,  false, false, 'issues.update_fields'),
  ('issues.issue', 'status',          'Estado',            'single_select', 'column',   true,  true,  true,  false, 'issues.transition'),
  ('issues.issue', 'status_category', 'Categoría',         'single_select', 'column',   true,  true,  true,  false, NULL),
  ('issues.issue', 'type',            'Tipo',              'single_select', 'column',   true,  true,  true,  false, 'issues.update_fields'),
  ('issues.issue', 'priority',        'Prioridad',         'single_select', 'column',   true,  true,  true,  false, 'issues.update_fields'),
  ('issues.issue', 'assignee',        'Responsable',       'person',        'column',   true,  true,  true,  false, 'issues.assign'),
  ('issues.issue', 'reporter',        'Reportado por',     'person',        'column',   true,  true,  true,  false, NULL),
  ('issues.issue', 'reviewer',        'Revisor',           'person',        'column',   true,  true,  true,  false, 'issues.set_reviewer'),
  ('issues.issue', 'team',            'Equipo',            'relation',      'column',   true,  true,  true,  false, 'issues.move_to_team'),
  ('issues.issue', 'project',         'Proyecto',          'relation',      'column',   true,  true,  true,  false, 'issues.update_fields'),
  ('issues.issue', 'milestone',       'Hito',              'relation',      'column',   true,  true,  true,  false, 'issues.update_fields'),
  ('issues.issue', 'cycle',           'Ciclo',             'relation',      'computed', true,  true,  true,  false, 'issues.plan_cycle'),
  ('issues.issue', 'labels',          'Etiquetas',         'multi_select',  'column',   true,  false, true,  false, 'issues.update_fields'),
  ('issues.issue', 'estimate',        'Estimación',        'number',        'column',   true,  true,  false, true,  'issues.update_fields'),
  ('issues.issue', 'due_date',        'Fecha límite',      'date',          'column',   true,  true,  true,  false, 'issues.update_fields'),
  ('issues.issue', 'blocked',         'Bloqueado',         'boolean',       'computed', true,  false, true,  false, NULL),
  ('issues.issue', 'rank',            'Orden manual',      'text',          'column',   false, true,  false, false, 'issues.rank'),
  ('issues.issue', 'created_at',      'Creado',            'datetime',      'column',   true,  true,  false, false, NULL),
  ('issues.issue', 'resolved_at',     'Resuelto',          'datetime',      'column',   true,  true,  false, false, NULL),
  ('issues.project', 'name',          'Nombre',            'text',          'column',   true,  true,  false, false, 'issues.update_project'),
  ('issues.project', 'status',        'Estado',            'single_select', 'column',   true,  true,  true,  false, 'issues.update_project'),
  ('issues.project', 'health',        'Salud',             'single_select', 'computed', true,  true,  true,  false, NULL),
  ('issues.project', 'owner',         'Responsable',       'person',        'column',   true,  true,  true,  false, 'issues.update_project'),
  ('issues.project', 'teams',         'Equipos',           'multi_select',  'computed', true,  false, true,  false, NULL),
  ('issues.project', 'starts_on',     'Inicio',            'date',          'column',   true,  true,  true,  false, 'issues.update_project'),
  ('issues.project', 'target_on',     'Fecha objetivo',    'date',          'column',   true,  true,  true,  false, 'issues.update_project'),
  ('issues.project', 'progress',      'Avance',            'number',        'computed', true,  true,  false, true,  NULL);

-- Los líderes publican vistas para su equipo
INSERT INTO platform.role_permission(role_id, permission_code)
SELECT id, 'platform.view.publish' FROM platform.role WHERE code = 'team_lead' ON CONFLICT DO NOTHING;

-- Cada campo configurable de un tipo es un campo del catálogo (cf.<clave>): se puede mostrar, filtrar,
-- ordenar y agrupar. La misma clave en dos tipos debe tener el mismo tipo de dato.
CREATE FUNCTION trg_issue_type_view_fields() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE k text; d jsonb; t text;
BEGIN
  FOR k, d IN SELECT * FROM jsonb_each(coalesce(NEW.fields_schema->'properties', '{}')) LOOP
    t := CASE
           WHEN d ? 'enum' THEN 'single_select'
           WHEN d->>'type' = 'array' AND d->'items' ? 'enum' THEN 'multi_select'
           WHEN d->>'type' = 'string' AND d->>'format' = 'date' THEN 'date'
           WHEN d->>'type' IN ('number', 'integer') THEN 'number'
           WHEN d->>'type' = 'boolean' THEN 'boolean'
           ELSE 'text' END;
    INSERT INTO platform.view_field(entity_code, code, name, data_type, source, sortable, groupable, aggregable, edit_command)
    VALUES ('issues.issue', 'cf.' || k, coalesce(d->>'title', k), t, 'custom', t <> 'multi_select',
            t IN ('single_select', 'multi_select', 'boolean', 'date'), t = 'number', 'issues.update_fields')
    ON CONFLICT (entity_code, code) DO UPDATE SET data_type = EXCLUDED.data_type, retired_at = NULL;
  END LOOP;
  RETURN NULL;
END $$;
CREATE TRIGGER issue_type_view_fields AFTER INSERT OR UPDATE OF fields_schema ON issue_type
  FOR EACH ROW EXECUTE FUNCTION trg_issue_type_view_fields();

-- Cada función resuelve sus tablas en su propio schema, sin depender del search_path de quien llama
DO $$ DECLARE f regprocedure; BEGIN
  FOR f IN SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'issues' LOOP
    EXECUTE format('ALTER FUNCTION %s SET search_path = issues, public', f);
  END LOOP;
END $$;

-- Cada función resuelve sus tablas en su propio schema, sin depender del search_path de quien llama
DO $$ DECLARE f regprocedure; BEGIN
  FOR f IN SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'issues_releases' LOOP
    EXECUTE format('ALTER FUNCTION %s SET search_path = issues, public', f);
  END LOOP;
END $$;


-- =============================================================================
-- 17. PLANTILLAS DE REFERENCIA (datos, no código)
-- =============================================================================
INSERT INTO template(code, name, archetype, extensions, vocabulary, definition) VALUES
('software', 'Desarrollo de software', 'planned', ARRAY['releases', 'git'], '{}', $json$
{
  "estimation_scale": "fibonacci",
  "types": [
    {"code": "bug", "name": "Bug", "uses_severity": true,
     "fields_schema": {"type": "object", "properties": {"environment": {"type": "string"}, "steps": {"type": "string"}}}},
    {"code": "feature", "name": "Feature"},
    {"code": "task", "name": "Tarea"},
    {"code": "improvement", "name": "Mejora"}
  ],
  "resolutions": [
    {"code": "completed", "name": "Completado", "class": "success"},
    {"code": "fixed", "name": "Corregido", "class": "success", "type_codes": ["bug", "incident"]},
    {"code": "duplicate", "name": "Duplicado", "class": "failure", "needs_original": true},
    {"code": "wont_do", "name": "No se hará", "class": "failure"},
    {"code": "cannot_reproduce", "name": "No reproducible", "class": "failure", "type_codes": ["bug", "incident"]},
    {"code": "obsolete", "name": "Obsoleto", "class": "failure"}
  ],
  "statuses": [
    {"code": "triage", "name": "Triage", "category": "backlog", "initial": true},
    {"code": "waiting_info", "name": "Esperando info", "category": "backlog", "waiting": true},
    {"code": "todo", "name": "Por hacer", "category": "unstarted"},
    {"code": "in_progress", "name": "En progreso", "category": "started"},
    {"code": "in_review", "name": "En revisión", "category": "started"},
    {"code": "done", "name": "Hecho", "category": "completed"},
    {"code": "canceled", "name": "Cancelado", "category": "canceled"}
  ],
  "transitions": [
    {"code": "T01", "command": "accept", "from": "triage", "to": "todo", "event": "IssueAceptado",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}]},
     "validators": ["classified", "template_fields"], "actions": [{"code": "rank_in_priority_group"}]},
    {"code": "T02", "command": "request_info", "from": "triage", "to": "waiting_info", "event": "InformacionSolicitada",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}]}, "validators": ["comment"]},
    {"code": "T03", "command": "provide_info", "from": "waiting_info", "to": "triage", "event": "InformacionAportada",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}, {"relation": "reporter"}]}, "validators": ["comment"]},
    {"code": "T04", "command": "reject", "from": "triage", "to": "canceled", "event": "IssueCancelado",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}]}, "validators": ["resolution"]},
    {"code": "T05", "command": "close_no_response", "from": "waiting_info", "to": "canceled", "event": "IssueCancelado",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}], "allow_system": true},
     "actions": [{"code": "set_resolution", "value": "obsolete"}]},
    {"code": "T06", "command": "return_to_triage", "from": "todo", "to": "triage", "event": "IssueDevueltoATriage",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}]}, "validators": ["reason"]},
    {"code": "T07", "command": "start", "from": "todo", "to": "in_progress", "event": "TrabajoIniciado",
     "conditions": {"any_of": [{"permission": "issues.issue.work", "relation": "assignee_or_unassigned"}]},
     "validators": ["assignee"], "actions": [{"code": "self_assign"}]},
    {"code": "T08", "command": "stop", "from": "in_progress", "to": "todo", "event": "TrabajoDetenido",
     "conditions": {"any_of": [{"permission": "issues.issue.work", "relation": "assignee"}, {"permission": "issues.issue.triage"}]},
     "validators": ["reason"]},
    {"code": "T09", "command": "submit_review", "from": "in_progress", "to": "in_review", "event": "EnviadoARevision",
     "conditions": {"any_of": [{"permission": "issues.issue.work", "relation": "assignee"}]},
     "validators": ["acceptance_criteria", "evidence", "reviewer"]},
    {"code": "T10", "command": "reject_review", "from": "in_review", "to": "in_progress", "event": "RevisionRechazada",
     "step": "review", "conditions": {"any_of": [{"permission": "issues.issue.review", "relation": "reviewer"}]},
     "validators": ["reason"], "actions": [{"code": "increment_review_rejections"}]},
    {"code": "T11", "command": "approve_review", "from": "in_review", "to": "done", "event": "IssueResuelto",
     "step": "review", "conditions": {"any_of": [{"permission": "issues.issue.review", "relation": "reviewer"}]},
     "validators": ["resolution", "no_open_children"]},
    {"code": "T12", "command": "reopen", "from": "done", "to": "triage", "event": "IssueReabierto",
     "conditions": {"any_of": [{"permission": "issues.issue.reopen"}, {"permission": "issues.issue.reopen_own", "relation": "reporter"}]},
     "validators": ["reason"], "actions": [{"code": "increment_reopens"}]},
    {"code": "T13", "command": "reopen", "from": "canceled", "to": "triage", "event": "IssueReabierto",
     "conditions": {"any_of": [{"permission": "issues.issue.reopen"}, {"permission": "issues.issue.reopen_own", "relation": "reporter"}]},
     "validators": ["reason"], "actions": [{"code": "increment_reopens"}]},
    {"code": "T14", "command": "cancel", "from": null, "to": "canceled", "event": "IssueCancelado",
     "conditions": {"any_of": [{"permission": "issues.issue.cancel"}]}, "validators": ["reason", "resolution"]}
  ],
  "policies": ["reporter_reply", "info_timeout", "unblocked", "children_done", "canceled_leaves_cycle",
               "reopened", "stale_work", "review_pending"]
}
$json$),
('internal_request', 'Solicitudes internas', 'request', '{}', '{"issue": "solicitud", "assignee": "agente", "team": "mesa"}', $json$
{
  "estimation_scale": "none",
  "types": [
    {"code": "access_request", "name": "Acceso a un sistema",
     "fields_schema": {"type": "object", "required": ["system"],
                       "properties": {"system": {"type": "string"}, "until": {"type": "string"}}}},
    {"code": "certificate_request", "name": "Constancia o certificado",
     "fields_schema": {"type": "object", "required": ["purpose"],
                       "properties": {"purpose": {"type": "string", "enum": ["banco", "visa", "otro"]}, "copies": {"type": "integer"}}}}
  ],
  "resolutions": [
    {"code": "fulfilled", "name": "Atendida", "class": "success"},
    {"code": "rejected", "name": "Rechazada", "class": "failure"},
    {"code": "duplicate", "name": "Duplicado", "class": "failure", "needs_original": true},
    {"code": "obsolete", "name": "Obsoleto", "class": "failure"},
    {"code": "wont_do", "name": "No se hará", "class": "failure"}
  ],
  "statuses": [
    {"code": "received", "name": "Recibida", "category": "backlog", "initial": true},
    {"code": "waiting_info", "name": "Esperando info", "category": "backlog", "waiting": true},
    {"code": "in_approval", "name": "En aprobación", "category": "unstarted"},
    {"code": "in_progress", "name": "En atención", "category": "started"},
    {"code": "fulfilled", "name": "Atendida", "category": "completed"},
    {"code": "canceled", "name": "Cancelada", "category": "canceled"}
  ],
  "transitions": [
    {"code": "R01", "command": "send_to_approval", "from": "received", "to": "in_approval", "event": "SolicitudEnviadaAAprobacion",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}]}, "validators": ["classified", "template_fields"]},
    {"code": "R02", "command": "request_info", "from": "received", "to": "waiting_info", "event": "InformacionSolicitada",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}]}, "validators": ["comment"]},
    {"code": "R03", "command": "provide_info", "from": "waiting_info", "to": "received", "event": "InformacionAportada",
     "conditions": {"any_of": [{"permission": "issues.issue.triage"}, {"relation": "reporter"}]}, "validators": ["comment"]},
    {"code": "R04", "command": "approve", "from": "in_approval", "to": "in_progress", "event": "AprobacionOtorgada",
     "step": "approval", "conditions": {"any_of": [{"permission": "issues.issue.approve"}]}},
    {"code": "R05", "command": "reject_approval", "from": "in_approval", "to": "canceled", "event": "AprobacionRechazada",
     "step": "approval", "conditions": {"any_of": [{"permission": "issues.issue.approve"}]},
     "validators": ["reason"], "actions": [{"code": "set_resolution", "value": "rejected"}]},
    {"code": "R06", "command": "fulfill", "from": "in_progress", "to": "fulfilled", "event": "IssueResuelto",
     "conditions": {"any_of": [{"permission": "issues.issue.work", "relation": "assignee_or_unassigned"}]},
     "validators": ["assignee"], "actions": [{"code": "self_assign"}, {"code": "set_resolution", "value": "fulfilled"}]},
    {"code": "R07", "command": "cancel", "from": null, "to": "canceled", "event": "IssueCancelado",
     "conditions": {"any_of": [{"permission": "issues.issue.cancel"}]}, "validators": ["reason", "resolution"]},
    {"code": "R08", "command": "reopen", "from": "fulfilled", "to": "received", "event": "IssueReabierto",
     "conditions": {"any_of": [{"permission": "issues.issue.reopen"}, {"permission": "issues.issue.reopen_own", "relation": "reporter"}]},
     "validators": ["reason"], "actions": [{"code": "increment_reopens"}]},
    {"code": "R09", "command": "reopen", "from": "canceled", "to": "received", "event": "IssueReabierto",
     "conditions": {"any_of": [{"permission": "issues.issue.reopen"}, {"permission": "issues.issue.reopen_own", "relation": "reporter"}]},
     "validators": ["reason"], "actions": [{"code": "increment_reopens"}]}
  ],
  "policies": ["reporter_reply", "info_timeout", "reopened", "stale_work"]
}
$json$);
