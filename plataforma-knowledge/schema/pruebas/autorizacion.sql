-- Autorización en la BD del tenant: roles con alcance, externos y agentes, invitaciones,
-- acceso excepcional y audit log.
SET search_path = platform, public;
\set ON_ERROR_STOP on
\set QUIET on
\pset footer off

INSERT INTO tenant_module(module) VALUES ('issues') ON CONFLICT DO NOTHING;
INSERT INTO scope_type(code, module, name) VALUES ('issues.team', 'issues', 'Equipo') ON CONFLICT DO NOTHING;
INSERT INTO permission(code, module, description, allowed_for_external, allowed_for_agent) VALUES
  ('issues.issue.read',    'issues', 'Ver issues',         false, true),
  ('issues.issue.read_own','issues', 'Ver lo propio',      true,  false),
  ('issues.issue.comment', 'issues', 'Comentar',           true,  true),
  ('issues.issue.triage',  'issues', 'Hacer triage',       false, false),
  ('issues.team.manage',   'issues', 'Administrar equipo', false, false)
ON CONFLICT DO NOTHING;
INSERT INTO role(id, code, name, allowed_for_external, allowed_for_agent) VALUES
  ('b0000000-0000-0000-0000-0000000000e1', 'team_lead', 'Líder de equipo', false, false),
  ('b0000000-0000-0000-0000-0000000000e2', 'guest',     'Invitado',        true,  false),
  ('b0000000-0000-0000-0000-0000000000e3', 'agent',     'Agente',          false, true);
INSERT INTO role_permission(role_id, permission_code) VALUES
  ('b0000000-0000-0000-0000-0000000000e1', 'issues.issue.read'),
  ('b0000000-0000-0000-0000-0000000000e1', 'issues.issue.triage'),
  ('b0000000-0000-0000-0000-0000000000e1', 'issues.team.manage'),
  ('b0000000-0000-0000-0000-0000000000e2', 'issues.issue.read_own'),
  ('b0000000-0000-0000-0000-0000000000e2', 'issues.issue.comment'),
  ('b0000000-0000-0000-0000-0000000000e3', 'issues.issue.read');
INSERT INTO member(id, identity_id, type, display_name) VALUES
  ('b0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000a1', 'internal', 'Admin'),
  ('b0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-0000000000a2', 'internal', 'Rosa'),
  ('b0000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-0000000000a3', 'external', 'Cliente');
INSERT INTO member(id, identity_id, type, display_name, owner_id) VALUES
  ('b0000000-0000-0000-0000-000000000004', 'b0000000-0000-0000-0000-0000000000a4', 'agent', 'Agente de código',
   'b0000000-0000-0000-0000-000000000002');
INSERT INTO role_assignment(member_id, role_id, scope_type)
SELECT 'b0000000-0000-0000-0000-000000000001', id, 'tenant' FROM role WHERE code = 'org_admin';
\set equipo_a '''b0000000-0000-0000-0000-0000000000d1'''
\set equipo_b '''b0000000-0000-0000-0000-0000000000d2'''
INSERT INTO role_assignment(member_id, role_id, scope_type, scope_id)
VALUES ('b0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-0000000000e1', 'issues.team', :equipo_a);

\echo '== 1. Alcance: Rosa es líder del equipo A; tiene triage en A y no en B (deny by default)'
SELECT fn_has_permission('b0000000-0000-0000-0000-000000000002', 'issues.issue.triage', 'issues.team', :equipo_a) AS triage_en_a,
       fn_has_permission('b0000000-0000-0000-0000-000000000002', 'issues.issue.triage', 'issues.team', :equipo_b) AS triage_en_b,
       fn_has_permission('b0000000-0000-0000-0000-000000000002', 'issues.issue.triage') AS triage_en_tenant;

\echo '== 2. Un externo no recibe roles de administración; un rol de externos no admite permisos de admin'
DO $$ BEGIN
  INSERT INTO platform.role_assignment(member_id, role_id, scope_type, scope_id)
  VALUES ('b0000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-0000000000e1', 'issues.team', 'b0000000-0000-0000-0000-0000000000d1');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
DO $$ BEGIN
  INSERT INTO platform.role_assignment(member_id, role_id, scope_type)
  SELECT 'b0000000-0000-0000-0000-000000000003', id, 'tenant' FROM platform.role WHERE code = 'org_admin';
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
DO $$ BEGIN
  INSERT INTO platform.role_permission(role_id, permission_code) VALUES ('b0000000-0000-0000-0000-0000000000e2', 'issues.issue.triage');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
INSERT INTO role_assignment(member_id, role_id, scope_type, scope_id)
VALUES ('b0000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-0000000000e2', 'issues.team', :equipo_a);
SELECT fn_has_permission('b0000000-0000-0000-0000-000000000003', 'issues.issue.comment', 'issues.team', :equipo_a) AS externo_comenta_en_a;

\echo '== 3. Un agente solo recibe roles para agentes'
DO $$ BEGIN
  INSERT INTO platform.role_assignment(member_id, role_id, scope_type, scope_id)
  VALUES ('b0000000-0000-0000-0000-000000000004', 'b0000000-0000-0000-0000-0000000000e1', 'issues.team', 'b0000000-0000-0000-0000-0000000000d1');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
INSERT INTO role_assignment(member_id, role_id, scope_type, scope_id)
VALUES ('b0000000-0000-0000-0000-000000000004', 'b0000000-0000-0000-0000-0000000000e3', 'issues.team', :equipo_a);
SELECT fn_has_permission('b0000000-0000-0000-0000-000000000004', 'issues.issue.read', 'issues.team', :equipo_a) AS agente_lee_a;

\echo '== 4. Invitación: crea el miembro con su rol en un solo equipo; se usa una sola vez'
SET app.member_id = 'b0000000-0000-0000-0000-000000000001';
SELECT fn_invite('proveedor@otra.com', 'external',
                 '[{"role":"guest","scope_type":"issues.team","scope_id":"b0000000-0000-0000-0000-0000000000d2"}]',
                 'b0000000-0000-0000-0000-000000000001') AS token \gset
DO $$ BEGIN
  PERFORM platform.fn_invite('x@otra.com', 'external', '[{"role":"team_lead","scope_type":"tenant"}]',
                             'b0000000-0000-0000-0000-000000000001');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
SELECT fn_accept_invitation(:'token', 'b0000000-0000-0000-0000-0000000000a5', 'Proveedor') AS nuevo \gset
SELECT m.type AS tipo, r.code AS rol, ra.scope_id = :equipo_b AS solo_equipo_b
FROM member m JOIN role_assignment ra ON ra.member_id = m.id JOIN role r ON r.id = ra.role_id WHERE m.id = :'nuevo';
SELECT set_config('test.token', :'token', false) \gset
DO $$ BEGIN
  PERFORM platform.fn_accept_invitation(current_setting('test.token'), 'b0000000-0000-0000-0000-0000000000a6', 'Otro');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
SELECT set_config('test.token', fn_invite('tarde@otra.com', 'internal', '[]', 'b0000000-0000-0000-0000-000000000001'), false) \gset
UPDATE invitation SET expires_at = now() - interval '1 day' WHERE email = 'tarde@otra.com';
DO $$ BEGIN
  PERFORM platform.fn_accept_invitation(current_setting('test.token'), 'b0000000-0000-0000-0000-0000000000a7', 'Tarde');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;

\echo '== 5. Acceso excepcional: motivo y vencimiento obligatorios; vence solo'
DO $$ BEGIN
  INSERT INTO platform.role_assignment(member_id, role_id, scope_type, scope_id, is_exceptional)
  VALUES ('b0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000e1', 'issues.team', 'b0000000-0000-0000-0000-0000000000d2', true);
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
DO $$ BEGIN
  INSERT INTO platform.role_assignment(member_id, role_id, scope_type, scope_id, is_exceptional, reason, expires_at)
  VALUES ('b0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000e1', 'issues.team', 'b0000000-0000-0000-0000-0000000000d2',
          true, 'Revisar incidente reportado por el líder', now() + interval '72 hours');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
INSERT INTO role_assignment(member_id, role_id, scope_type, scope_id, is_exceptional, reason, expires_at)
VALUES ('b0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000e1', 'issues.team', :equipo_b,
        true, 'Revisar incidente reportado por el líder', now() + interval '4 hours');
SELECT fn_in_scope('b0000000-0000-0000-0000-000000000001', 'issues.team', :equipo_b) AS dentro_ahora,
       fn_in_scope('b0000000-0000-0000-0000-000000000001', 'issues.team', :equipo_b, now() + interval '5 hours') AS dentro_en_5_horas,
       fn_in_scope('b0000000-0000-0000-0000-000000000001', 'issues.team', :equipo_b, now(), false) AS sin_contar_excepcional;

\echo '== 6. Desactivar un miembro revoca sus roles; el audit log registra todo y no se edita'
SELECT fn_disable_member('b0000000-0000-0000-0000-000000000002') \gset
SELECT fn_has_permission('b0000000-0000-0000-0000-000000000002', 'issues.issue.triage', 'issues.team', :equipo_a) AS rosa_triage;
SELECT action AS accion, count(*) AS veces FROM audit_log GROUP BY action ORDER BY action;
DO $$ BEGIN
  UPDATE platform.audit_log SET reason = 'x';
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
