-- =============================================================================
-- PLATAFORMA – ERP MULTITENANT (BD MAESTRA + BD POR TENANT) – PostgreSQL 15+
-- Esquema de referencia: identidad, tenants, membresía, autorización, invitaciones,
-- eventos (outbox e inbox) y auditoría. Lo usan todos los módulos del ERP.
-- =============================================================================
-- Decisiones de diseño:
--  * Dos partes. PARTE A (schema `master`) vive en la BD maestra; PARTE B (schema `platform`)
--    vive en la BD de cada tenant. En producción son bases distintas: entre ellas no hay FK, solo
--    identificadores (patrón 1 de patrones.md). Para estudiar y probar, se cargan en una sola base.
--  * La BD maestra sabe quién es cada persona y a qué tenants puede entrar; nunca guarda datos
--    operativos ni permisos de un tenant (patrón 2).
--  * BD por tenant => la PARTE B no tiene tenant_id (patrón 3).
--  * Un solo catálogo de permisos con espacio de nombres por módulo (`issues.issue.triage`),
--    un solo sistema de roles; lo global o local lo da el alcance de la asignación (patrón 5).
--  * Los permisos solo se suman; lo no otorgado está denegado (patrón 6).
--  * Identificadores UUID v7 (ordenables por tiempo, RFC 9562); fechas en UTC (timestamptz).
--  * Tablas marcadas [MVP] (primer ERP en producción) o [F2] (se agregan sin romper nada).
--
-- Variables de sesión (SET LOCAL en cada transacción de la app):
--   app.member_id   miembro que actúa (auditoría); vacío = sistema
--   app.reason      motivo (acceso excepcional, revocaciones)
-- =============================================================================

-- #############################################################################
-- PARTE A. BD MAESTRA (schema master)
-- #############################################################################
CREATE SCHEMA IF NOT EXISTS master;
SET search_path = master, public;

CREATE FUNCTION uuid_v7() RETURNS uuid LANGUAGE sql VOLATILE AS $$
  -- 48 bits de milisegundos Unix + bits de versión 7 sobre un UUID aleatorio (RFC 9562).
  -- PostgreSQL 18 trae uuidv7(); esta función cubre 15 a 17.
  SELECT encode(set_bit(set_bit(overlay(uuid_send(gen_random_uuid())
           PLACING substring(int8send((extract(epoch FROM clock_timestamp()) * 1000)::bigint) FROM 3)
           FROM 1 FOR 6), 52, 1), 53, 1), 'hex')::uuid
$$;

CREATE TABLE identity (                   -- [MVP] una persona o un agente, una sola vez en todo el producto
  id            uuid PRIMARY KEY DEFAULT uuid_v7(),
  email         text NOT NULL,
  display_name  text NOT NULL,
  idp_issuer    text NOT NULL,            -- proveedor de identidad (OIDC): la contraseña vive allí
  idp_subject   text NOT NULL,
  is_agent      boolean NOT NULL DEFAULT false,
  created_at    timestamptz NOT NULL DEFAULT now(),
  disabled_at   timestamptz,              -- desactiva el login en todos los tenants
  UNIQUE (idp_issuer, idp_subject)
);
CREATE UNIQUE INDEX identity_email_uk ON identity (lower(email));

CREATE TABLE tenant (                     -- [MVP] cliente del ERP y cómo llegar a su BD
  id              uuid PRIMARY KEY DEFAULT uuid_v7(),
  slug            text NOT NULL UNIQUE,
  name            text NOT NULL,
  status          text NOT NULL DEFAULT 'provisioning'
                  CHECK (status IN ('provisioning', 'active', 'suspended', 'closed')),
  db_locator      text NOT NULL,          -- instancia y nombre de la BD; las credenciales van en un gestor de secretos
  region          text NOT NULL,          -- residencia de datos
  schema_version  integer NOT NULL DEFAULT 0,
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE tenant_access (              -- [MVP] índice para enrutar: qué identidad entra a qué tenant
  identity_id  uuid NOT NULL REFERENCES identity(id),
  tenant_id    uuid NOT NULL REFERENCES tenant(id),
  granted_at   timestamptz NOT NULL DEFAULT now(),
  revoked_at   timestamptz,
  PRIMARY KEY (identity_id, tenant_id)
);

CREATE TABLE tenant_entitlement (         -- [MVP] módulos contratados; se revisa antes que los permisos
  tenant_id   uuid NOT NULL REFERENCES tenant(id),
  module      text NOT NULL,              -- issues, rrhh, logistica, pos…
  valid_from  date NOT NULL,
  valid_to    date,
  PRIMARY KEY (tenant_id, module, valid_from),
  CHECK (valid_to IS NULL OR valid_to > valid_from)
);

CREATE TABLE invitation_index (           -- [MVP] invitaciones pendientes por email, para encontrarlas al iniciar sesión
  token_hash   bytea PRIMARY KEY,         -- el mismo hash que guarda la BD del tenant; nunca el token
  tenant_id    uuid NOT NULL REFERENCES tenant(id),
  email        text NOT NULL,
  expires_at   timestamptz NOT NULL,
  accepted_at  timestamptz
);
CREATE INDEX invitation_index_email_ix ON invitation_index (lower(email)) WHERE accepted_at IS NULL;

CREATE TABLE tenant_migration (           -- [MVP] migraciones aplicadas por tenant (orquestador)
  tenant_id   uuid NOT NULL REFERENCES tenant(id),
  version     integer NOT NULL,
  status      text NOT NULL CHECK (status IN ('running', 'applied', 'failed')),
  started_at  timestamptz NOT NULL DEFAULT now(),
  finished_at timestamptz,
  error       text,
  PRIMARY KEY (tenant_id, version)
);

-- Tenants a los que una identidad puede entrar (pantalla de selección tras el login)
CREATE FUNCTION fn_login_tenants(p_identity uuid)
RETURNS TABLE (tenant_id uuid, slug text, name text) LANGUAGE sql STABLE AS $$
  SELECT t.id, t.slug, t.name
  FROM tenant_access a
  JOIN tenant t ON t.id = a.tenant_id
  JOIN identity i ON i.id = a.identity_id
  WHERE a.identity_id = p_identity AND a.revoked_at IS NULL
    AND t.status = 'active' AND i.disabled_at IS NULL
  ORDER BY t.name
$$;

-- Resuelve la BD del tenant para una identidad. El tenant sale del token, nunca de un parámetro libre
CREATE FUNCTION fn_resolve_tenant(p_identity uuid, p_tenant uuid) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE v_status text; v_locator text;
BEGIN
  IF EXISTS (SELECT 1 FROM identity WHERE id = p_identity AND disabled_at IS NOT NULL) THEN
    RAISE EXCEPTION 'IDENTITY_DISABLED: la identidad está desactivada';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM tenant_access
                 WHERE identity_id = p_identity AND tenant_id = p_tenant AND revoked_at IS NULL) THEN
    RAISE EXCEPTION 'TENANT_ACCESS_DENIED: la identidad no tiene acceso a ese tenant';
  END IF;
  SELECT status, db_locator INTO v_status, v_locator FROM tenant WHERE id = p_tenant;
  IF v_status <> 'active' THEN
    RAISE EXCEPTION 'TENANT_NOT_ACTIVE: el tenant está %', v_status;
  END IF;
  RETURN v_locator;
END $$;

CREATE FUNCTION fn_has_module(p_tenant uuid, p_module text, p_on date DEFAULT current_date)
RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM tenant_entitlement
                 WHERE tenant_id = p_tenant AND module = p_module
                   AND valid_from <= p_on AND (valid_to IS NULL OR valid_to > p_on))
$$;

-- Cada función resuelve sus tablas en su propio schema, sin depender del search_path de quien llama
DO $$ DECLARE f regprocedure; BEGIN
  FOR f IN SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'master' LOOP
    EXECUTE format('ALTER FUNCTION %s SET search_path = master, public', f);
  END LOOP;
END $$;


-- #############################################################################
-- PARTE B. BD DE CADA TENANT (schema platform)
-- #############################################################################
CREATE SCHEMA IF NOT EXISTS platform;
SET search_path = platform, public;

CREATE FUNCTION uuid_v7() RETURNS uuid LANGUAGE sql VOLATILE AS $$
  SELECT encode(set_bit(set_bit(overlay(uuid_send(gen_random_uuid())
           PLACING substring(int8send((extract(epoch FROM clock_timestamp()) * 1000)::bigint) FROM 3)
           FROM 1 FOR 6), 52, 1), 53, 1), 'hex')::uuid
$$;

-- =============================================================================
-- B0. Configuración del tenant
-- =============================================================================
CREATE TABLE platform_setting (           -- [MVP] políticas del tenant (capa Tenant, patrón 15)
  code        text PRIMARY KEY,
  value       jsonb NOT NULL,
  description text
);
INSERT INTO platform_setting(code, value, description) VALUES
  ('EXCEPTIONAL_ACCESS_MAX_HOURS', '24',  'Duración máxima de un acceso excepcional (valor de partida; verificar con la política de cada cliente)'),
  ('INVITATION_TTL_DAYS',          '7',   'Vigencia de una invitación (valor de partida)'),
  ('AUDIT_RETENTION_DAYS',         'null','Retención del audit log; null = sin purga. Verificar con la política de la organización');

CREATE TABLE tenant_module (              -- [MVP] copia local de los módulos contratados (se sincroniza desde la maestra)
  module      text PRIMARY KEY,
  enabled     boolean NOT NULL DEFAULT true,
  synced_at   timestamptz NOT NULL DEFAULT now()
);
INSERT INTO tenant_module(module) VALUES ('platform');

-- =============================================================================
-- B1. Miembros
-- =============================================================================
CREATE TABLE member (                     -- [MVP] una identidad dentro de este tenant
  id           uuid PRIMARY KEY DEFAULT uuid_v7(),
  identity_id  uuid NOT NULL UNIQUE,      -- sin FK: la identidad vive en la BD maestra
  type         text NOT NULL CHECK (type IN ('internal', 'external', 'agent')),
  status       text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'disabled')),
  display_name text NOT NULL,             -- copia para mostrar; la fuente es la maestra
  email        text,
  owner_id     uuid REFERENCES member(id),-- dueño humano de un agente
  joined_at    timestamptz NOT NULL DEFAULT now(),
  disabled_at  timestamptz,
  CHECK ((type = 'agent') = (owner_id IS NOT NULL)),
  CHECK ((status = 'disabled') = (disabled_at IS NOT NULL))
);

-- =============================================================================
-- B2. Autorización: permisos, roles, alcances, asignaciones
-- =============================================================================
CREATE TABLE scope_type (                 -- [MVP] alcances posibles; cada módulo registra los suyos
  code    text PRIMARY KEY,               -- tenant, issues.team, rrhh.legal_entity, logistica.warehouse…
  module  text NOT NULL,
  name    text NOT NULL
);
INSERT INTO scope_type(code, module, name) VALUES ('tenant', 'platform', 'Todo el tenant');

CREATE TABLE permission (                 -- [MVP] catálogo único; el código lleva el módulo
  code                 text PRIMARY KEY CHECK (code ~ '^[a-z_]+\.[a-z_]+\.[a-z_]+$'),
  module               text NOT NULL,
  description          text NOT NULL,
  allowed_for_external boolean NOT NULL DEFAULT false,
  allowed_for_agent    boolean NOT NULL DEFAULT false,
  CHECK (split_part(code, '.', 1) = module)
);
INSERT INTO permission(code, module, description) VALUES
  ('platform.member.manage', 'platform', 'Invitar, desactivar y asignar roles a miembros'),
  ('platform.role.manage',   'platform', 'Crear y editar roles personalizados'),
  ('platform.audit.read',    'platform', 'Consultar el audit log');

CREATE TABLE role (                       -- [MVP] uno solo para todo el ERP; el alcance lo da la asignación
  id                   uuid PRIMARY KEY DEFAULT uuid_v7(),
  code                 text NOT NULL UNIQUE,
  name                 text NOT NULL,
  is_system            boolean NOT NULL DEFAULT false, -- plantilla aprovisionada; editable, no borrable
  allowed_for_external boolean NOT NULL DEFAULT false,
  allowed_for_agent    boolean NOT NULL DEFAULT false,
  created_at           timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE role_permission (            -- [MVP]
  role_id         uuid NOT NULL REFERENCES role(id) ON DELETE CASCADE,
  permission_code text NOT NULL REFERENCES permission(code),
  PRIMARY KEY (role_id, permission_code)
);

CREATE TABLE role_assignment (            -- [MVP] un rol, a un miembro, en un alcance
  id              uuid PRIMARY KEY DEFAULT uuid_v7(),
  member_id       uuid NOT NULL REFERENCES member(id),
  role_id         uuid NOT NULL REFERENCES role(id),
  scope_type      text NOT NULL REFERENCES scope_type(code),
  scope_id        uuid,                   -- sin FK: el recurso es de un módulo (un equipo, un almacén)
  is_exceptional  boolean NOT NULL DEFAULT false, -- acceso «break-glass»: motivo y vencimiento obligatorios
  reason          text,
  granted_by      uuid REFERENCES member(id),
  granted_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz,
  revoked_at      timestamptz,
  CHECK ((scope_type = 'tenant') = (scope_id IS NULL)),
  CHECK (expires_at IS NULL OR expires_at > granted_at)
);
CREATE UNIQUE INDEX role_assignment_active_uk ON role_assignment
  (member_id, role_id, scope_type, coalesce(scope_id, '00000000-0000-0000-0000-000000000000'))
  WHERE revoked_at IS NULL AND NOT is_exceptional;
CREATE INDEX role_assignment_member_ix ON role_assignment (member_id) WHERE revoked_at IS NULL;
CREATE INDEX role_assignment_scope_ix ON role_assignment (scope_type, scope_id) WHERE revoked_at IS NULL;

-- =============================================================================
-- B3. Invitaciones
-- =============================================================================
CREATE TABLE invitation (                 -- [MVP] al tenant; las asignaciones iniciales pueden apuntar a un solo equipo
  id                  uuid PRIMARY KEY DEFAULT uuid_v7(),
  email               text NOT NULL,
  member_type         text NOT NULL CHECK (member_type IN ('internal', 'external')),
  initial_assignments jsonb NOT NULL DEFAULT '[]', -- [{"role":"code","scope_type":"…","scope_id":"…"}]
  token_hash          bytea NOT NULL UNIQUE,      -- sha256 del token; el token solo viaja en el enlace
  invited_by          uuid NOT NULL REFERENCES member(id),
  created_at          timestamptz NOT NULL DEFAULT now(),
  expires_at          timestamptz NOT NULL,
  accepted_at         timestamptz,
  accepted_member_id  uuid REFERENCES member(id),
  revoked_at          timestamptz,
  CHECK (jsonb_typeof(initial_assignments) = 'array')
);

-- =============================================================================
-- B4. Eventos: outbox e inbox
-- =============================================================================
CREATE TABLE outbox (                     -- [MVP] eventos de dominio pendientes de publicar (patrón 13)
  event_id       uuid PRIMARY KEY DEFAULT uuid_v7(),
  event_type     text NOT NULL,           -- issues.IssueResuelto, rrhh.PlanillaCerrada…
  event_version  integer NOT NULL DEFAULT 1,
  aggregate_type text NOT NULL,
  aggregate_id   uuid NOT NULL,
  actor_type     text NOT NULL CHECK (actor_type IN ('member', 'agent', 'rule', 'system')),
  actor_id       uuid,
  occurred_at    timestamptz NOT NULL DEFAULT now(),
  correlation_id uuid,
  payload        jsonb NOT NULL DEFAULT '{}',
  published_at   timestamptz              -- lo marca el relay; el tenant lo agrega el relay al publicar
);
CREATE INDEX outbox_pending_ix ON outbox (occurred_at) WHERE published_at IS NULL;

CREATE TABLE processed_event (            -- [MVP] inbox: eventos ya procesados por cada consumidor
  consumer      text NOT NULL,
  event_id      uuid NOT NULL,
  processed_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (consumer, event_id)
);

-- =============================================================================
-- B5. Auditoría
-- =============================================================================
CREATE TABLE audit_log (                  -- [MVP] seguridad y cumplimiento; solo inserción (patrón 12)
  id           uuid PRIMARY KEY DEFAULT uuid_v7(),
  occurred_at  timestamptz NOT NULL DEFAULT now(),
  actor_id     uuid,                      -- miembro; null = sistema
  action       text NOT NULL,             -- role_assignment.granted, access.denied, export.bulk…
  target_type  text NOT NULL,
  target_id    uuid,
  reason       text,
  detail       jsonb NOT NULL DEFAULT '{}'
);
CREATE INDEX audit_log_target_ix ON audit_log (target_type, target_id, occurred_at);
CREATE INDEX audit_log_actor_ix ON audit_log (actor_id, occurred_at);


-- =============================================================================
-- B6. Lógica
-- =============================================================================
CREATE FUNCTION fn_current_member() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT nullif(current_setting('app.member_id', true), '')::uuid
$$;

CREATE FUNCTION fn_setting(p_code text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT value FROM platform_setting WHERE code = p_code
$$;

CREATE FUNCTION fn_audit(p_action text, p_target_type text, p_target_id uuid,
                         p_reason text DEFAULT NULL, p_detail jsonb DEFAULT '{}') RETURNS void
LANGUAGE sql AS $$
  INSERT INTO audit_log(actor_id, action, target_type, target_id, reason, detail)
  VALUES (fn_current_member(), p_action, p_target_type, p_target_id, p_reason, p_detail)
$$;

-- El audit log no se edita ni se borra
CREATE FUNCTION trg_audit_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'AUDIT_APPEND_ONLY: el audit log solo admite inserciones';
END $$;
CREATE TRIGGER audit_log_append_only BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW EXECUTE FUNCTION trg_audit_append_only();

-- Un rol permitido a externos o agentes solo contiene permisos permitidos para ellos
CREATE FUNCTION trg_role_permission_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r role; p permission;
BEGIN
  SELECT * INTO r FROM role WHERE id = NEW.role_id;
  SELECT * INTO p FROM permission WHERE code = NEW.permission_code;
  IF r.allowed_for_external AND NOT p.allowed_for_external THEN
    RAISE EXCEPTION 'PERMISSION_NOT_ALLOWED_FOR_EXTERNAL: % no se puede dar a externos', p.code;
  END IF;
  IF r.allowed_for_agent AND NOT p.allowed_for_agent THEN
    RAISE EXCEPTION 'PERMISSION_NOT_ALLOWED_FOR_AGENT: % no se puede dar a agentes', p.code;
  END IF;
  PERFORM fn_audit('role.permission_added', 'role', NEW.role_id, NULL, jsonb_build_object('permission', p.code));
  RETURN NEW;
END $$;
CREATE TRIGGER role_permission_guard BEFORE INSERT ON role_permission
  FOR EACH ROW EXECUTE FUNCTION trg_role_permission_guard();

CREATE FUNCTION trg_role_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.is_system THEN RAISE EXCEPTION 'ROLE_SYSTEM_UNDELETABLE: un rol por defecto se edita, no se borra'; END IF;
    IF EXISTS (SELECT 1 FROM role_assignment WHERE role_id = OLD.id AND revoked_at IS NULL) THEN
      RAISE EXCEPTION 'ROLE_IN_USE: revoca primero sus asignaciones';
    END IF;
    PERFORM fn_audit('role.deleted', 'role', OLD.id);
    RETURN OLD;
  END IF;
  IF NEW.allowed_for_external AND EXISTS (
       SELECT 1 FROM role_permission rp JOIN permission p ON p.code = rp.permission_code
       WHERE rp.role_id = NEW.id AND NOT p.allowed_for_external) THEN
    RAISE EXCEPTION 'PERMISSION_NOT_ALLOWED_FOR_EXTERNAL: el rol tiene permisos que no se dan a externos';
  END IF;
  IF NEW.allowed_for_agent AND EXISTS (
       SELECT 1 FROM role_permission rp JOIN permission p ON p.code = rp.permission_code
       WHERE rp.role_id = NEW.id AND NOT p.allowed_for_agent) THEN
    RAISE EXCEPTION 'PERMISSION_NOT_ALLOWED_FOR_AGENT: el rol tiene permisos que no se dan a agentes';
  END IF;
  PERFORM fn_audit(CASE TG_OP WHEN 'INSERT' THEN 'role.created' ELSE 'role.updated' END, 'role', NEW.id);
  RETURN NEW;
END $$;
CREATE TRIGGER role_guard BEFORE INSERT OR UPDATE OR DELETE ON role
  FOR EACH ROW EXECUTE FUNCTION trg_role_guard();

-- Asignaciones: tipo de miembro compatible, acceso excepcional con motivo y vencimiento, auditoría
CREATE FUNCTION trg_role_assignment_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE m member; r role; v_max_hours int;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ROLE_ASSIGNMENT_DELETE_FORBIDDEN: una asignación se revoca, no se borra';
  END IF;
  IF TG_OP = 'UPDATE' THEN
    IF OLD.revoked_at IS NOT NULL THEN
      RAISE EXCEPTION 'ROLE_ASSIGNMENT_REVOKED: una asignación revocada no cambia; crea otra';
    END IF;
    IF (NEW.member_id, NEW.role_id, NEW.scope_type, NEW.scope_id, NEW.is_exceptional, NEW.granted_at)
       IS DISTINCT FROM (OLD.member_id, OLD.role_id, OLD.scope_type, OLD.scope_id, OLD.is_exceptional, OLD.granted_at) THEN
      RAISE EXCEPTION 'ROLE_ASSIGNMENT_IMMUTABLE: solo se revoca o se ajusta el vencimiento';
    END IF;
    IF NEW.revoked_at IS NOT NULL THEN
      PERFORM fn_audit('role_assignment.revoked', 'member', NEW.member_id,
                       current_setting('app.reason', true), jsonb_build_object('assignment', NEW.id));
    END IF;
    RETURN NEW;
  END IF;

  SELECT * INTO m FROM member WHERE id = NEW.member_id;
  SELECT * INTO r FROM role WHERE id = NEW.role_id;
  IF m.status <> 'active' THEN
    RAISE EXCEPTION 'MEMBER_DISABLED: no se asignan roles a un miembro desactivado';
  END IF;
  IF m.type = 'external' AND NOT r.allowed_for_external THEN
    RAISE EXCEPTION 'ROLE_NOT_ALLOWED_FOR_EXTERNAL: el rol % no se puede dar a un externo', r.code;
  END IF;
  IF m.type = 'agent' AND NOT r.allowed_for_agent THEN
    RAISE EXCEPTION 'ROLE_NOT_ALLOWED_FOR_AGENT: el rol % no se puede dar a un agente', r.code;
  END IF;
  IF NEW.is_exceptional THEN
    IF coalesce(btrim(NEW.reason), '') = '' OR NEW.expires_at IS NULL THEN
      RAISE EXCEPTION 'EXCEPTIONAL_ACCESS_INCOMPLETE: el acceso excepcional exige motivo y vencimiento';
    END IF;
    v_max_hours := (fn_setting('EXCEPTIONAL_ACCESS_MAX_HOURS'))::text::int;
    IF NEW.expires_at > NEW.granted_at + make_interval(hours => v_max_hours) THEN
      RAISE EXCEPTION 'EXCEPTIONAL_ACCESS_TOO_LONG: el acceso excepcional dura como máximo % horas', v_max_hours;
    END IF;
  END IF;
  NEW.granted_by := coalesce(NEW.granted_by, fn_current_member());
  PERFORM fn_audit(CASE WHEN NEW.is_exceptional THEN 'access.exceptional_granted' ELSE 'role_assignment.granted' END,
                   'member', NEW.member_id, NEW.reason,
                   jsonb_build_object('assignment', NEW.id, 'role', r.code, 'scope_type', NEW.scope_type,
                                      'scope_id', NEW.scope_id, 'expires_at', NEW.expires_at));
  RETURN NEW;
END $$;
CREATE TRIGGER role_assignment_guard BEFORE INSERT OR UPDATE OR DELETE ON role_assignment
  FOR EACH ROW EXECUTE FUNCTION trg_role_assignment_guard();

-- Desactivar un miembro: deja de acceder; sus asignaciones se revocan; su identidad sigue existiendo
CREATE FUNCTION fn_disable_member(p_member uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  UPDATE member SET status = 'disabled', disabled_at = now() WHERE id = p_member AND status = 'active';
  PERFORM set_config('app.reason', 'member disabled', true);
  UPDATE role_assignment SET revoked_at = now() WHERE member_id = p_member AND revoked_at IS NULL;
  PERFORM fn_audit('member.disabled', 'member', p_member);
END $$;

-- ¿Algún rol vigente otorga el permiso en este alcance? Deny by default.
-- p_include_tenant: una asignación de alcance tenant cubre cualquier alcance del módulo, salvo que el
-- módulo diga que no (por ejemplo, la lectura de un equipo privado).
CREATE FUNCTION fn_has_permission(p_member uuid, p_permission text,
                                  p_scope_type text DEFAULT 'tenant', p_scope_id uuid DEFAULT NULL,
                                  p_at timestamptz DEFAULT now(), p_include_tenant boolean DEFAULT true)
RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1
    FROM member m
    JOIN role_assignment ra ON ra.member_id = m.id
    JOIN role_permission rp ON rp.role_id = ra.role_id
    JOIN permission p ON p.code = rp.permission_code
    JOIN tenant_module tm ON tm.module = p.module AND tm.enabled
    WHERE m.id = p_member AND m.status = 'active'
      AND rp.permission_code = p_permission
      AND ra.granted_at <= p_at
      AND (ra.revoked_at IS NULL OR ra.revoked_at > p_at)
      AND (ra.expires_at IS NULL OR ra.expires_at > p_at)
      AND ((p_include_tenant AND ra.scope_type = 'tenant')
           OR (ra.scope_type = p_scope_type AND ra.scope_id IS NOT DISTINCT FROM p_scope_id))
  )
$$;

-- ¿Pertenece el miembro al alcance (tiene algún rol vigente allí)? Es la «membresía» de un equipo
CREATE FUNCTION fn_in_scope(p_member uuid, p_scope_type text, p_scope_id uuid,
                            p_at timestamptz DEFAULT now(), p_include_exceptional boolean DEFAULT true)
RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM role_assignment ra JOIN member m ON m.id = ra.member_id
    WHERE ra.member_id = p_member AND m.status = 'active'
      AND ra.scope_type = p_scope_type AND ra.scope_id = p_scope_id
      AND ra.granted_at <= p_at
      AND (ra.revoked_at IS NULL OR ra.revoked_at > p_at)
      AND (ra.expires_at IS NULL OR ra.expires_at > p_at)
      AND (p_include_exceptional OR NOT ra.is_exceptional)
  )
$$;

-- Invitar: devuelve el token (solo esta vez); guarda su hash
CREATE FUNCTION fn_invite(p_email text, p_member_type text, p_initial_assignments jsonb,
                          p_invited_by uuid) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE v_token text := encode(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()), 'hex');
        a jsonb; r role;
BEGIN
  IF NOT fn_has_permission(p_invited_by, 'platform.member.manage') THEN
    RAISE EXCEPTION 'PERMISSION_DENIED: invitar exige platform.member.manage';
  END IF;
  FOR a IN SELECT * FROM jsonb_array_elements(p_initial_assignments) LOOP
    SELECT * INTO r FROM role WHERE code = a->>'role';
    IF r.id IS NULL THEN RAISE EXCEPTION 'ROLE_NOT_FOUND: %', a->>'role'; END IF;
    IF p_member_type = 'external' AND NOT r.allowed_for_external THEN
      RAISE EXCEPTION 'ROLE_NOT_ALLOWED_FOR_EXTERNAL: el rol % no se puede dar a un externo', r.code;
    END IF;
  END LOOP;
  INSERT INTO invitation(email, member_type, initial_assignments, token_hash, invited_by, expires_at)
  VALUES (p_email, p_member_type, p_initial_assignments, sha256(convert_to(v_token, 'UTF8')), p_invited_by,
          now() + make_interval(days => (fn_setting('INVITATION_TTL_DAYS'))::text::int));
  PERFORM fn_audit('invitation.created', 'invitation', NULL, NULL,
                   jsonb_build_object('email', p_email, 'member_type', p_member_type));
  RETURN v_token;
END $$;

-- Aceptar: crea el miembro y sus asignaciones. Se usa una sola vez y vence
CREATE FUNCTION fn_accept_invitation(p_token text, p_identity uuid, p_display_name text) RETURNS uuid
LANGUAGE plpgsql AS $$
DECLARE inv invitation; v_member uuid; a jsonb;
BEGIN
  SELECT * INTO inv FROM invitation WHERE token_hash = sha256(convert_to(p_token, 'UTF8')) FOR UPDATE;
  IF inv.id IS NULL THEN RAISE EXCEPTION 'INVITATION_NOT_FOUND: el enlace no es válido'; END IF;
  IF inv.accepted_at IS NOT NULL THEN RAISE EXCEPTION 'INVITATION_ALREADY_USED: la invitación ya se usó'; END IF;
  IF inv.revoked_at IS NOT NULL THEN RAISE EXCEPTION 'INVITATION_REVOKED: la invitación fue retirada'; END IF;
  IF inv.expires_at <= now() THEN RAISE EXCEPTION 'INVITATION_EXPIRED: la invitación venció'; END IF;

  SELECT id INTO v_member FROM member WHERE identity_id = p_identity;
  IF v_member IS NULL THEN
    INSERT INTO member(identity_id, type, display_name, email)
    VALUES (p_identity, inv.member_type, p_display_name, inv.email) RETURNING id INTO v_member;
  END IF;
  FOR a IN SELECT * FROM jsonb_array_elements(inv.initial_assignments) LOOP
    INSERT INTO role_assignment(member_id, role_id, scope_type, scope_id, granted_by)
    SELECT v_member, r.id, coalesce(a->>'scope_type', 'tenant'), (a->>'scope_id')::uuid, inv.invited_by
    FROM role r WHERE r.code = a->>'role';
  END LOOP;
  UPDATE invitation SET accepted_at = now(), accepted_member_id = v_member WHERE id = inv.id;
  -- El servicio de plataforma agrega la fila en master.tenant_access y marca master.invitation_index
  PERFORM fn_audit('invitation.accepted', 'member', v_member);
  RETURN v_member;
END $$;

-- Publicar un evento en la misma transacción que el cambio
CREATE FUNCTION fn_emit(p_event_type text, p_aggregate_type text, p_aggregate_id uuid, p_payload jsonb,
                        p_actor_type text DEFAULT 'member', p_actor_id uuid DEFAULT NULL,
                        p_event_version int DEFAULT 1, p_correlation uuid DEFAULT NULL) RETURNS uuid
LANGUAGE sql AS $$
  INSERT INTO outbox(event_type, event_version, aggregate_type, aggregate_id, actor_type, actor_id,
                     correlation_id, payload)
  VALUES (p_event_type, p_event_version, p_aggregate_type, p_aggregate_id, p_actor_type,
          coalesce(p_actor_id, fn_current_member()),
          coalesce(p_correlation, nullif(current_setting('app.correlation_id', true), '')::uuid), p_payload)
  RETURNING event_id
$$;

-- Consumidor idempotente: true si el evento es nuevo y debe procesarse; false si ya se procesó.
-- Se llama en la misma transacción que el efecto del consumidor.
CREATE FUNCTION fn_begin_processing(p_consumer text, p_event_id uuid) RETURNS boolean
LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO processed_event(consumer, event_id) VALUES (p_consumer, p_event_id)
  ON CONFLICT DO NOTHING;
  RETURN FOUND;
END $$;

-- Asignaciones vigentes, para pantallas de administración y auditoría
CREATE VIEW v_effective_assignment AS
SELECT ra.id, m.display_name AS member, m.type AS member_type, r.code AS role, ra.scope_type, ra.scope_id,
       ra.is_exceptional, ra.reason, ra.granted_at, ra.expires_at
FROM role_assignment ra JOIN member m ON m.id = ra.member_id JOIN role r ON r.id = ra.role_id
WHERE ra.revoked_at IS NULL AND (ra.expires_at IS NULL OR ra.expires_at > now()) AND m.status = 'active';

-- Accesos excepcionales: vigentes y vencidos, para revisarlos
CREATE VIEW v_exceptional_access AS
SELECT ra.id, m.display_name AS member, r.code AS role, ra.scope_type, ra.scope_id, ra.reason,
       ra.granted_at, ra.expires_at, (ra.expires_at > now() AND ra.revoked_at IS NULL) AS is_active
FROM role_assignment ra JOIN member m ON m.id = ra.member_id JOIN role r ON r.id = ra.role_id
WHERE ra.is_exceptional;

-- =============================================================================
-- B7. Vistas: catálogo de campos y vistas guardadas (motor común de listados)
-- =============================================================================
-- Cada módulo declara sus entidades listables y sus campos con lo que se puede hacer con cada uno.
-- El motor valida y guarda vistas; nunca lee las tablas del módulo. Una vista no da acceso a datos:
-- filas y columnas las decide el permiso de quien la abre.
INSERT INTO permission(code, module, description) VALUES
  ('platform.view.publish', 'platform', 'Publicar vistas para un alcance o para todo el tenant');

CREATE TABLE view_entity (                -- [MVP] lo que un módulo expone como listado
  code             text PRIMARY KEY CHECK (code ~ '^[a-z_]+\.[a-z_]+$'), -- issues.issue, rrhh.employee
  module           text NOT NULL,
  name             text NOT NULL,
  read_permission  text NOT NULL REFERENCES permission(code),
  scope_type       text REFERENCES scope_type(code), -- alcance de sus vistas compartidas; null = solo tenant
  scope_read_check regproc,               -- función (miembro, alcance) del módulo: ¿puede leer ese alcance?
  layouts          text[] NOT NULL CHECK (cardinality(layouts) > 0
                     AND layouts <@ ARRAY['list', 'table', 'board', 'calendar', 'timeline', 'chart']),
  CHECK (split_part(code, '.', 1) = module)
);

CREATE TABLE view_field (                 -- [MVP] un campo del catálogo: tipo y capacidades
  entity_code     text NOT NULL REFERENCES view_entity(code),
  code            text NOT NULL CHECK (code ~ '^[a-z_][a-z0-9_.]*$'), -- cf.<clave> para campos configurables
  name            text NOT NULL,
  data_type       text NOT NULL CHECK (data_type IN ('text', 'number', 'date', 'datetime', 'boolean',
                                                     'single_select', 'multi_select', 'person', 'relation')),
  source          text NOT NULL DEFAULT 'column' CHECK (source IN ('column', 'custom', 'computed')),
  filterable      boolean NOT NULL DEFAULT true,
  sortable        boolean NOT NULL DEFAULT false,
  groupable       boolean NOT NULL DEFAULT false,
  aggregable      boolean NOT NULL DEFAULT false,
  edit_command    text,                   -- comando del módulo que lo cambia; null = solo lectura
  read_permission text REFERENCES permission(code), -- seguridad por columna; null = basta leer la entidad
  retired_at      timestamptz,            -- no se borra: se retira y las vistas que lo usan se marcan
  PRIMARY KEY (entity_code, code),
  CHECK (NOT groupable OR data_type IN ('boolean', 'single_select', 'multi_select', 'person', 'relation', 'date')),
  CHECK (NOT aggregable OR data_type = 'number'),
  CHECK (NOT sortable OR data_type <> 'multi_select')
);

CREATE TABLE saved_view (                 -- [MVP] una consulta con nombre y una forma de mostrarla
  id           uuid PRIMARY KEY DEFAULT uuid_v7(),
  entity_code  text NOT NULL REFERENCES view_entity(code),
  name         text NOT NULL CHECK (btrim(name) <> ''),
  layout       text NOT NULL,
  definition   jsonb NOT NULL DEFAULT '{}', -- filter, sort, group_by, sub_group_by, columns, opciones del modo
  visibility   text NOT NULL DEFAULT 'personal' CHECK (visibility IN ('personal', 'scope', 'tenant')),
  owner_id     uuid NOT NULL REFERENCES member(id),
  scope_type   text REFERENCES scope_type(code),
  scope_id     uuid,                      -- sin FK: el alcance es de un módulo (un equipo)
  is_default   boolean NOT NULL DEFAULT false,
  version      integer NOT NULL DEFAULT 1,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  CHECK ((visibility = 'scope') = (scope_type IS NOT NULL AND scope_id IS NOT NULL)),
  CHECK (visibility = 'scope' OR (scope_type IS NULL AND scope_id IS NULL))
);
CREATE UNIQUE INDEX saved_view_default_personal_uk ON saved_view (entity_code, owner_id)
  WHERE is_default AND visibility = 'personal';
CREATE UNIQUE INDEX saved_view_default_scope_uk ON saved_view (entity_code, scope_type, scope_id)
  WHERE is_default AND visibility = 'scope';
CREATE UNIQUE INDEX saved_view_default_tenant_uk ON saved_view (entity_code)
  WHERE is_default AND visibility = 'tenant';

-- Un campo no se borra ni cambia de tipo: cambiar el tipo es crear otro campo y migrar
CREATE FUNCTION trg_view_field_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'VIEW_FIELD_UNDELETABLE: % se retira, no se borra', OLD.code;
  END IF;
  IF NEW.data_type <> OLD.data_type THEN
    RAISE EXCEPTION 'VIEW_FIELD_TYPE_IMMUTABLE: % es %, no %', OLD.code, OLD.data_type, NEW.data_type;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER view_field_guard BEFORE UPDATE OR DELETE ON view_field
  FOR EACH ROW EXECUTE FUNCTION trg_view_field_guard();

-- Operadores de filtro según el tipo del campo
CREATE FUNCTION fn_view_operator_ok(p_type text, p_op text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
  SELECT p_op IN ('is_empty', 'is_not_empty') OR CASE p_type
    WHEN 'text'          THEN p_op IN ('eq', 'neq', 'contains')
    WHEN 'number'        THEN p_op IN ('eq', 'neq', 'lt', 'lte', 'gt', 'gte', 'between')
    WHEN 'date'          THEN p_op IN ('eq', 'before', 'after', 'between', 'within_last', 'within_next')
    WHEN 'datetime'      THEN p_op IN ('before', 'after', 'between', 'within_last', 'within_next')
    WHEN 'boolean'       THEN p_op IN ('is_true', 'is_false')
    WHEN 'single_select' THEN p_op IN ('in', 'not_in')
    WHEN 'person'        THEN p_op IN ('in', 'not_in')
    WHEN 'relation'      THEN p_op IN ('in', 'not_in')
    WHEN 'multi_select'  THEN p_op IN ('has_any', 'has_all', 'has_none')
    ELSE false END
$$;

-- Filtro como árbol: {"and":[…]}, {"or":[…]} u hoja {"field","op","value"}. Nunca SQL
CREATE FUNCTION fn_view_filter_error(p_entity text, p_node jsonb, p_depth int DEFAULT 0) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE f view_field; k text; child jsonb; err text;
BEGIN
  IF p_depth > 4 THEN RETURN 'VIEW_FILTER_TOO_DEEP: más de 4 niveles de Y/O'; END IF;
  IF jsonb_typeof(p_node) <> 'object' THEN RETURN 'VIEW_FILTER_INVALID: nodo no es un objeto'; END IF;
  FOREACH k IN ARRAY ARRAY['and', 'or'] LOOP
    IF p_node ? k THEN
      IF jsonb_typeof(p_node->k) <> 'array' THEN RETURN 'VIEW_FILTER_INVALID: ' || k || ' sin lista'; END IF;
      FOR child IN SELECT * FROM jsonb_array_elements(p_node->k) LOOP
        err := fn_view_filter_error(p_entity, child, p_depth + 1);
        IF err IS NOT NULL THEN RETURN err; END IF;
      END LOOP;
      RETURN NULL;
    END IF;
  END LOOP;
  IF NOT p_node ? 'field' THEN RETURN 'VIEW_FILTER_INVALID: hoja sin campo'; END IF;
  SELECT * INTO f FROM view_field WHERE entity_code = p_entity AND code = p_node->>'field' AND retired_at IS NULL;
  IF NOT FOUND THEN RETURN 'VIEW_FIELD_UNKNOWN: ' || (p_node->>'field'); END IF;
  IF NOT f.filterable THEN RETURN 'VIEW_FIELD_NOT_FILTERABLE: ' || f.code; END IF;
  IF NOT fn_view_operator_ok(f.data_type, p_node->>'op') THEN
    RETURN format('VIEW_OPERATOR_INVALID: %s no aplica a %s (%s)', p_node->>'op', f.code, f.data_type);
  END IF;
  RETURN NULL;
END $$;

-- Valida una definición: campos que existen, capacidades y lo que exige cada modo
CREATE FUNCTION fn_view_definition_error(p_entity text, p_layout text, p_def jsonb) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE e view_entity; f view_field; x jsonb; k text; err text;
BEGIN
  SELECT * INTO e FROM view_entity WHERE code = p_entity;
  IF NOT FOUND THEN RETURN 'VIEW_ENTITY_UNKNOWN: ' || p_entity; END IF;
  IF NOT p_layout = ANY (e.layouts) THEN
    RETURN format('VIEW_LAYOUT_NOT_ALLOWED: %s no ofrece %s', p_entity, p_layout);
  END IF;
  IF p_def ? 'filter' THEN
    err := fn_view_filter_error(p_entity, p_def->'filter');
    IF err IS NOT NULL THEN RETURN err; END IF;
  END IF;
  FOR x IN SELECT * FROM jsonb_array_elements(coalesce(p_def->'sort', '[]')) LOOP
    SELECT * INTO f FROM view_field WHERE entity_code = p_entity AND code = x->>'field' AND retired_at IS NULL;
    IF NOT FOUND THEN RETURN 'VIEW_FIELD_UNKNOWN: ' || (x->>'field'); END IF;
    IF NOT f.sortable THEN RETURN 'VIEW_FIELD_NOT_SORTABLE: ' || f.code; END IF;
  END LOOP;
  FOREACH k IN ARRAY ARRAY['group_by', 'sub_group_by'] LOOP
    CONTINUE WHEN NOT p_def ? k;
    SELECT * INTO f FROM view_field WHERE entity_code = p_entity AND code = p_def->>k AND retired_at IS NULL;
    IF NOT FOUND THEN RETURN 'VIEW_FIELD_UNKNOWN: ' || (p_def->>k); END IF;
    IF NOT f.groupable THEN RETURN 'VIEW_FIELD_NOT_GROUPABLE: ' || f.code; END IF;
  END LOOP;
  FOR k IN SELECT * FROM jsonb_array_elements_text(coalesce(p_def->'columns', '[]')) LOOP
    IF NOT EXISTS (SELECT 1 FROM view_field WHERE entity_code = p_entity AND code = k AND retired_at IS NULL) THEN
      RETURN 'VIEW_FIELD_UNKNOWN: ' || k;
    END IF;
  END LOOP;
  -- Lo que exige cada modo
  IF p_layout IN ('board', 'chart') AND NOT EXISTS (
       SELECT 1 FROM view_field WHERE entity_code = p_entity AND code = p_def->>'group_by'
         AND (p_layout = 'chart' OR data_type IN ('boolean', 'single_select', 'person', 'relation'))) THEN
    RETURN format('VIEW_LAYOUT_REQUIRES_FIELD: %s agrupa por un campo de un solo valor', p_layout);
  END IF;
  IF p_layout = 'calendar' AND NOT EXISTS (
       SELECT 1 FROM view_field WHERE entity_code = p_entity AND code = p_def->>'date_field'
         AND retired_at IS NULL AND data_type IN ('date', 'datetime')) THEN
    RETURN 'VIEW_LAYOUT_REQUIRES_FIELD: calendar necesita date_field de tipo fecha';
  END IF;
  IF p_layout = 'timeline' AND (SELECT count(*) FROM view_field WHERE entity_code = p_entity AND retired_at IS NULL
       AND code IN (p_def->>'start_field', p_def->>'end_field') AND data_type IN ('date', 'datetime')) < 2 THEN
    RETURN 'VIEW_LAYOUT_REQUIRES_FIELD: timeline necesita start_field y end_field de tipo fecha';
  END IF;
  IF p_layout = 'chart' AND coalesce(p_def->'measure'->>'agg', 'count') <> 'count' AND NOT EXISTS (
       SELECT 1 FROM view_field WHERE entity_code = p_entity AND code = p_def->'measure'->>'field'
         AND retired_at IS NULL AND aggregable) THEN
    RETURN 'VIEW_LAYOUT_REQUIRES_FIELD: chart suma o promedia solo un campo numérico agregable';
  END IF;
  RETURN NULL;
END $$;

-- Campos que usa una definición (para seguridad por columna y para detectar vistas desactualizadas)
CREATE FUNCTION fn_view_fields_used(p_def jsonb, p_include_columns boolean DEFAULT true) RETURNS SETOF text
LANGUAGE sql IMMUTABLE AS $$
  SELECT DISTINCT v FROM (
    SELECT jsonb_path_query(coalesce(p_def->'filter', '{}'), 'strict $.**.field') #>> '{}'
    UNION ALL SELECT x->>'field' FROM jsonb_array_elements(coalesce(p_def->'sort', '[]')) x
    UNION ALL SELECT p_def->>k FROM unnest(ARRAY['group_by', 'sub_group_by', 'date_field', 'start_field', 'end_field']) k
    UNION ALL SELECT p_def->'measure'->>'field'
    UNION ALL SELECT c FROM jsonb_array_elements_text(coalesce(p_def->'columns', '[]')) c WHERE p_include_columns
  ) u(v) WHERE v IS NOT NULL
$$;

-- ¿Puede leer el alcance? Lo responde el módulo (visibilidad de equipos); si no declara, basta el permiso
CREATE FUNCTION fn_can_read_scope(p_member uuid, p_entity text, p_scope_type text, p_scope_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE AS $$
DECLARE e view_entity; ok boolean;
BEGIN
  SELECT * INTO e FROM view_entity WHERE code = p_entity;
  IF p_scope_id IS NULL THEN
    RETURN EXISTS (SELECT 1 FROM role_assignment ra JOIN role_permission rp ON rp.role_id = ra.role_id
                   JOIN member m ON m.id = ra.member_id
                   WHERE ra.member_id = p_member AND m.status = 'active' AND rp.permission_code = e.read_permission
                     AND ra.revoked_at IS NULL AND (ra.expires_at IS NULL OR ra.expires_at > now())
                     AND ra.scope_type IN ('tenant', e.scope_type));
  END IF;
  IF e.scope_read_check IS NOT NULL THEN
    EXECUTE format('SELECT %s($1, $2)', e.scope_read_check) INTO ok USING p_member, p_scope_id;
    RETURN coalesce(ok, false);
  END IF;
  RETURN fn_has_permission(p_member, e.read_permission, p_scope_type, p_scope_id);
END $$;

-- ¿Puede abrir la vista? Personal: solo su dueño. Compartida: quien puede leer su alcance
CREATE FUNCTION fn_can_read_view(p_member uuid, p_view uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT CASE v.visibility
           WHEN 'personal' THEN v.owner_id = p_member
           ELSE fn_can_read_scope(p_member, v.entity_code, v.scope_type, v.scope_id) END
  FROM saved_view v WHERE v.id = p_view
$$;

-- Columnas que el miembro puede ver en un alcance (seguridad por columna)
CREATE FUNCTION fn_visible_fields(p_member uuid, p_entity text, p_scope_type text DEFAULT 'tenant',
                                  p_scope_id uuid DEFAULT NULL) RETURNS SETOF text LANGUAGE sql STABLE AS $$
  SELECT code FROM view_field
  WHERE entity_code = p_entity AND retired_at IS NULL
    AND (read_permission IS NULL
         OR fn_has_permission(p_member, read_permission, coalesce(p_scope_type, 'tenant'), p_scope_id))
$$;

-- La vista tal como la recibe el miembro: 404 si no puede abrirla; las columnas que no puede ver se
-- omiten; si filtra, ordena o agrupa por un campo que no puede ver, no se ejecuta (revelaría valores)
CREATE FUNCTION fn_view_for(p_member uuid, p_view uuid) RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE v saved_view; hidden text;
BEGIN
  SELECT * INTO v FROM saved_view WHERE id = p_view;
  IF NOT FOUND OR NOT fn_can_read_view(p_member, p_view) THEN
    RAISE EXCEPTION 'VIEW_NOT_FOUND: la vista no existe o no tienes acceso';
  END IF;
  SELECT string_agg(u, ', ') INTO hidden FROM fn_view_fields_used(v.definition, false) u
  WHERE u NOT IN (SELECT fn_visible_fields(p_member, v.entity_code, v.scope_type, v.scope_id));
  IF hidden IS NOT NULL THEN
    RAISE EXCEPTION 'VIEW_FIELD_FORBIDDEN: la vista usa campos que no puedes ver (%)', hidden;
  END IF;
  RETURN jsonb_build_object('id', v.id, 'name', v.name, 'layout', v.layout, 'version', v.version,
           'definition', v.definition || jsonb_build_object('columns', coalesce((
             SELECT jsonb_agg(c ORDER BY o) FROM jsonb_array_elements_text(coalesce(v.definition->'columns', '[]'))
               WITH ORDINALITY AS t(c, o)
             WHERE c IN (SELECT fn_visible_fields(p_member, v.entity_code, v.scope_type, v.scope_id))), '[]')));
END $$;

-- Guardar una vista: definición válida, alcance del módulo y permiso de quien publica.
-- Sin miembro en sesión (instalación de un módulo) se aceptan las vistas de fábrica.
CREATE FUNCTION trg_saved_view_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE actor uuid := fn_current_member(); err text; r saved_view; rows saved_view[]; ok boolean;
BEGIN
  IF TG_OP = 'INSERT' THEN rows := ARRAY[NEW];
  ELSIF TG_OP = 'DELETE' THEN rows := ARRAY[OLD];
  ELSE rows := ARRAY[OLD, NEW]; END IF;
  IF actor IS NOT NULL THEN
    FOREACH r IN ARRAY rows LOOP
      ok := CASE r.visibility
              WHEN 'personal' THEN r.owner_id = actor
              WHEN 'scope'    THEN fn_has_permission(actor, 'platform.view.publish', r.scope_type, r.scope_id)
              ELSE fn_has_permission(actor, 'platform.view.publish') END;
      IF NOT ok THEN
        RAISE EXCEPTION 'VIEW_PERMISSION_DENIED: no puedes guardar ni borrar esta vista %', r.visibility;
      END IF;
    END LOOP;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  IF NEW.visibility = 'scope'
     AND NEW.scope_type IS DISTINCT FROM (SELECT scope_type FROM view_entity WHERE code = NEW.entity_code) THEN
    RAISE EXCEPTION 'VIEW_SCOPE_MISMATCH: % no se comparte por %', NEW.entity_code, NEW.scope_type;
  END IF;
  err := fn_view_definition_error(NEW.entity_code, NEW.layout, NEW.definition);
  IF err IS NOT NULL THEN RAISE EXCEPTION '%', err; END IF;
  IF TG_OP = 'UPDATE' THEN
    NEW.version := OLD.version + 1;
    NEW.updated_at := now();
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER saved_view_guard BEFORE INSERT OR UPDATE OR DELETE ON saved_view
  FOR EACH ROW EXECUTE FUNCTION trg_saved_view_guard();

-- Vistas que usan campos retirados: se muestran con aviso hasta que alguien las corrija
CREATE VIEW v_saved_view_stale AS
SELECT v.id, v.entity_code, v.name, v.visibility, array_agg(u ORDER BY u) AS missing_fields
FROM saved_view v CROSS JOIN LATERAL fn_view_fields_used(v.definition) u
WHERE NOT EXISTS (SELECT 1 FROM view_field f WHERE f.entity_code = v.entity_code AND f.code = u AND f.retired_at IS NULL)
GROUP BY v.id;

-- Roles por defecto de plataforma (cada módulo agrega sus permisos a estos roles al instalarse)
INSERT INTO role(code, name, is_system) VALUES ('org_admin', 'Admin de organización', true);
INSERT INTO role_permission(role_id, permission_code)
SELECT r.id, p.code FROM role r CROSS JOIN permission p WHERE r.code = 'org_admin' AND p.module = 'platform';

-- Cada función resuelve sus tablas en su propio schema, sin depender del search_path de quien llama
DO $$ DECLARE f regprocedure; BEGIN
  FOR f IN SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'platform' LOOP
    EXECUTE format('ALTER FUNCTION %s SET search_path = platform, public', f);
  END LOOP;
END $$;
