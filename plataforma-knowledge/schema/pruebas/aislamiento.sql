-- Enrutamiento en la BD maestra: quién entra a qué tenant y qué módulos tiene contratados.
SET search_path = master, public;
\set ON_ERROR_STOP on
\set QUIET on
\pset footer off

INSERT INTO identity(id, email, display_name, idp_issuer, idp_subject) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'ana@ejemplo.com',  'Ana',  'https://idp.ejemplo.com', 'sub-ana'),
  ('a0000000-0000-0000-0000-000000000002', 'luis@ejemplo.com', 'Luis', 'https://idp.ejemplo.com', 'sub-luis');
INSERT INTO tenant(id, slug, name, status, db_locator, region) VALUES
  ('a0000000-0000-0000-0000-0000000000a1', 'alfa', 'Alfa SAC', 'active',    'pg-01/tenant_alfa', 'sa-east-1'),
  ('a0000000-0000-0000-0000-0000000000b1', 'beta', 'Beta SAC', 'active',    'pg-01/tenant_beta', 'sa-east-1'),
  ('a0000000-0000-0000-0000-0000000000c1', 'gama', 'Gama SAC', 'suspended', 'pg-02/tenant_gama', 'us-east-1');
INSERT INTO tenant_access(identity_id, tenant_id) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000a1'),
  ('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000b1'),
  ('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000c1'),
  ('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-0000000000a1');
INSERT INTO tenant_entitlement(tenant_id, module, valid_from, valid_to) VALUES
  ('a0000000-0000-0000-0000-0000000000a1', 'issues', '2026-01-01', NULL),
  ('a0000000-0000-0000-0000-0000000000a1', 'rrhh',   '2026-01-01', '2026-07-01');

\echo '== 1. Ana entra a dos tenants activos; el suspendido no aparece. Luis solo a Alfa'
SELECT i.display_name AS identidad, t.slug AS tenant
FROM identity i CROSS JOIN LATERAL fn_login_tenants(i.id) t ORDER BY 1, 2;

\echo '== 2. Resolver la BD: con acceso devuelve el localizador; sin acceso, revocado o suspendido, no'
SELECT fn_resolve_tenant('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-0000000000a1') AS luis_en_alfa;
DO $$ BEGIN
  PERFORM master.fn_resolve_tenant('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-0000000000b1');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
DO $$ BEGIN
  PERFORM master.fn_resolve_tenant('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000c1');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
UPDATE tenant_access SET revoked_at = now()
WHERE identity_id = 'a0000000-0000-0000-0000-000000000001' AND tenant_id = 'a0000000-0000-0000-0000-0000000000b1';
DO $$ BEGIN
  PERFORM master.fn_resolve_tenant('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000b1');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
UPDATE identity SET disabled_at = now() WHERE id = 'a0000000-0000-0000-0000-000000000002';
DO $$ BEGIN
  PERFORM master.fn_resolve_tenant('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-0000000000a1');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;

\echo '== 3. Módulos contratados: issues vigente; rrhh venció el 2026-07-01; logística nunca'
SELECT m AS modulo,
       fn_has_module('a0000000-0000-0000-0000-0000000000a1', m, '2026-03-01') AS en_marzo,
       fn_has_module('a0000000-0000-0000-0000-0000000000a1', m, '2026-09-01') AS en_setiembre
FROM unnest(ARRAY['issues', 'rrhh', 'logistica']) m;

\echo '== 4. En la BD del tenant, un permiso de un módulo no contratado no se concede aunque el rol lo tenga'
SET search_path = platform, public;
INSERT INTO permission(code, module, description) VALUES ('rrhh.payroll.approve', 'rrhh', 'Aprobar planilla');
INSERT INTO member(id, identity_id, type, display_name)
VALUES ('a0000000-0000-0000-0000-0000000000f1', 'a0000000-0000-0000-0000-000000000001', 'internal', 'Ana');
INSERT INTO role(id, code, name) VALUES ('a0000000-0000-0000-0000-0000000000e1', 'payroll_lead', 'Jefe de planilla');
INSERT INTO role_permission(role_id, permission_code) VALUES ('a0000000-0000-0000-0000-0000000000e1', 'rrhh.payroll.approve');
INSERT INTO role_assignment(member_id, role_id, scope_type)
VALUES ('a0000000-0000-0000-0000-0000000000f1', 'a0000000-0000-0000-0000-0000000000e1', 'tenant');
SELECT fn_has_permission('a0000000-0000-0000-0000-0000000000f1', 'rrhh.payroll.approve') AS sin_modulo;
INSERT INTO tenant_module(module) VALUES ('rrhh');
SELECT fn_has_permission('a0000000-0000-0000-0000-0000000000f1', 'rrhh.payroll.approve') AS con_modulo;
