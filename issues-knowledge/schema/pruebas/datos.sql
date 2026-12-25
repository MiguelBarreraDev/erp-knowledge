-- Datos ficticios para las pruebas: miembros, roles y tres equipos con sus plantillas.
-- SOP: software, público. RH: solicitudes internas, público. LEG: software, privado.
SET search_path = issues, public;
\set ON_ERROR_STOP on
\set QUIET on

-- Ayudas de prueba: miembro y equipo por nombre corto
CREATE SCHEMA prueba;
CREATE FUNCTION prueba.m(p text) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT id FROM platform.member WHERE email = p || '@ejemplo.com'
$$;
CREATE FUNCTION prueba.t(p text) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT id FROM issues.team WHERE key = p
$$;
CREATE FUNCTION prueba.v(p uuid) RETURNS int LANGUAGE sql STABLE AS $$
  SELECT version FROM issues.issue WHERE id = p
$$;

INSERT INTO platform.member(identity_id, type, display_name, email)
SELECT gen_random_uuid(), tp, n, lower(n) || '@ejemplo.com'
FROM (VALUES ('Admin', 'internal'), ('Lia', 'internal'), ('Max', 'internal'), ('Noe', 'internal'),
             ('Eva', 'internal'), ('Ian', 'internal'), ('Pia', 'internal'), ('Gus', 'external')) v(n, tp);
INSERT INTO platform.member(identity_id, type, display_name, email, owner_id)
VALUES (gen_random_uuid(), 'agent', 'Bot', 'bot@ejemplo.com', prueba.m('lia'));

INSERT INTO work_calendar(name, timezone, week, is_default)
VALUES ('Lima L-V', 'America/Lima', '{"1":["09:00","18:00"],"2":["09:00","18:00"],"3":["09:00","18:00"],"4":["09:00","18:00"],"5":["09:00","18:00"]}', true);
INSERT INTO team(key, name, visibility) VALUES
  ('SOP', 'Software de operaciones', 'public'),
  ('RH',  'Mesa de RRHH',            'public'),
  ('LEG', 'Legal',                   'private');
SELECT fn_apply_template(prueba.t('SOP'), 'software') \gset
SELECT fn_apply_template(prueba.t('RH'),  'internal_request') \gset
SELECT fn_apply_template(prueba.t('LEG'), 'software') \gset

INSERT INTO platform.role_assignment(member_id, role_id, scope_type, scope_id)
SELECT prueba.m(a.who), r.id, a.scope_type, prueba.t(a.team)
FROM (VALUES ('admin', 'org_admin',    'tenant',      NULL),
             ('lia',   'team_lead',    'issues.team', 'SOP'),
             ('lia',   'team_member',  'issues.team', 'LEG'),
             ('max',   'team_member',  'issues.team', 'SOP'),
             ('noe',   'team_member',  'issues.team', 'SOP'),
             ('eva',   'team_lead',    'issues.team', 'RH'),
             ('ian',   'team_member',  'issues.team', 'RH'),
             ('ian',   'team_member',  'issues.team', 'SOP'),
             ('pia',   'team_lead',    'issues.team', 'LEG'),
             ('gus',   'guest',        'issues.team', 'SOP'),
             ('bot',   'issues_agent', 'issues.team', 'SOP')) a(who, role, scope_type, team)
JOIN platform.role r ON r.code = a.role;
