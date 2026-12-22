-- Motor de vistas: catálogo de campos de un módulo, vistas guardadas, permisos de publicación,
-- seguridad por columna y vistas que quedan con campos retirados. Usa un módulo ficticio de RRHH.
SET search_path = platform, public;
\set ON_ERROR_STOP on
\set QUIET on
\pset footer off

CREATE FUNCTION pg_temp.falla(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE c text;
BEGIN
  EXECUTE p_sql;
  RETURN 'MAL: no falló';
EXCEPTION
  WHEN unique_violation THEN GET STACKED DIAGNOSTICS c = CONSTRAINT_NAME; RETURN 'único: ' || c;
  WHEN others THEN RETURN split_part(SQLERRM, ':', 1);
END $$;

-- El módulo se registra: alcance, permisos, roles, entidad y catálogo de campos
INSERT INTO tenant_module(module) VALUES ('rrhh');
INSERT INTO scope_type(code, module, name) VALUES ('rrhh.legal_entity', 'rrhh', 'Empresa');
INSERT INTO permission(code, module, description) VALUES
  ('rrhh.employee.read', 'rrhh', 'Ver la ficha de empleados'),
  ('rrhh.salary.read',   'rrhh', 'Ver remuneraciones');
INSERT INTO role(id, code, name) VALUES
  ('d0000000-0000-0000-0000-0000000000e1', 'hr_analyst', 'Analista de RRHH'),
  ('d0000000-0000-0000-0000-0000000000e2', 'hr_payroll', 'Nómina');
INSERT INTO role_permission(role_id, permission_code) VALUES
  ('d0000000-0000-0000-0000-0000000000e1', 'rrhh.employee.read'),
  ('d0000000-0000-0000-0000-0000000000e2', 'rrhh.employee.read'),
  ('d0000000-0000-0000-0000-0000000000e2', 'rrhh.salary.read'),
  ('d0000000-0000-0000-0000-0000000000e2', 'platform.view.publish');
INSERT INTO view_entity(code, module, name, read_permission, scope_type, layouts) VALUES
  ('rrhh.employee', 'rrhh', 'Empleados', 'rrhh.employee.read', 'rrhh.legal_entity', ARRAY['list', 'table', 'calendar']);
INSERT INTO view_field(entity_code, code, name, data_type, sortable, groupable, aggregable, read_permission) VALUES
  ('rrhh.employee', 'full_name', 'Nombre',            'text',          true,  false, false, NULL),
  ('rrhh.employee', 'area',      'Área',              'single_select', true,  true,  false, NULL),
  ('rrhh.employee', 'hired_on',  'Fecha de ingreso',  'date',          true,  true,  false, NULL),
  ('rrhh.employee', 'salary',    'Remuneración',      'number',        true,  false, true,  'rrhh.salary.read');

\set empresa '''d0000000-0000-0000-0000-0000000000c1'''
INSERT INTO member(id, identity_id, type, display_name) VALUES
  ('d0000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-0000000000a1', 'internal', 'Admin'),
  ('d0000000-0000-0000-0000-000000000002', 'd0000000-0000-0000-0000-0000000000a2', 'internal', 'Rosa'),
  ('d0000000-0000-0000-0000-000000000003', 'd0000000-0000-0000-0000-0000000000a3', 'internal', 'Paco');
INSERT INTO role_assignment(member_id, role_id, scope_type)
SELECT 'd0000000-0000-0000-0000-000000000001', id, 'tenant' FROM role WHERE code = 'org_admin';
INSERT INTO role_assignment(member_id, role_id, scope_type, scope_id) VALUES
  ('d0000000-0000-0000-0000-000000000002', 'd0000000-0000-0000-0000-0000000000e1', 'rrhh.legal_entity', :empresa),
  ('d0000000-0000-0000-0000-000000000003', 'd0000000-0000-0000-0000-0000000000e2', 'rrhh.legal_entity', :empresa);
\set rosa '''d0000000-0000-0000-0000-000000000002'''
\set paco '''d0000000-0000-0000-0000-000000000003'''

\echo '== 1. Cada modo exige su campo; el filtro se valida por tipo; un campo desconocido no pasa'
SELECT caso, coalesce(split_part(fn_view_definition_error('rrhh.employee', layout, def::jsonb), ':', 1), 'válida') AS resultado
FROM (VALUES
  ('Tabla por área, filtrada por ingreso reciente', 'table',
   '{"filter":{"and":[{"field":"area","op":"in","value":["ventas"]},{"field":"hired_on","op":"within_last","value":"90d"}]},"sort":[{"field":"full_name","dir":"asc"}],"columns":["full_name","area"]}'),
  ('Tablero de empleados (el módulo no lo ofrece)', 'board', '{"group_by":"area"}'),
  ('Calendario sin campo fecha',                    'calendar', '{}'),
  ('Calendario por fecha de ingreso',               'calendar', '{"date_field":"hired_on"}'),
  ('«contiene» sobre un campo de selección',        'list', '{"filter":{"field":"area","op":"contains","value":"ven"}}'),
  ('Filtro por un campo que no existe',             'list', '{"filter":{"or":[{"field":"dni","op":"eq","value":"1"}]}}'),
  ('Agrupar por remuneración',                      'list', '{"group_by":"salary"}')
) t(caso, layout, def);

\echo '== 2. Publicar: la personal es de su dueño; compartir en un alcance exige platform.view.publish'
SELECT set_config('app.member_id', :rosa, false) \gset
INSERT INTO saved_view(id, entity_code, name, layout, definition, owner_id)
VALUES ('d0000000-0000-0000-0000-0000000000f1', 'rrhh.employee', 'Mis ingresos del trimestre', 'table',
        '{"filter":{"field":"hired_on","op":"within_last","value":"90d"},"columns":["full_name","area","salary"]}', :rosa);
SELECT 'Rosa comparte una vista con la empresa' AS caso,
       pg_temp.falla(format('INSERT INTO platform.saved_view(entity_code, name, layout, owner_id, visibility, scope_type, scope_id)
                             VALUES (%L, %L, %L, %L, %L, %L, %L)', 'rrhh.employee', 'Plantilla', 'table', :rosa,
                            'scope', 'rrhh.legal_entity', :empresa)) AS resultado
UNION ALL
SELECT 'Rosa guarda una vista personal a nombre de Paco',
       pg_temp.falla(format('INSERT INTO platform.saved_view(entity_code, name, layout, owner_id) VALUES (%L, %L, %L, %L)',
                            'rrhh.employee', 'Ajena', 'list', :paco));
SELECT set_config('app.member_id', :paco, false) \gset
INSERT INTO saved_view(id, entity_code, name, layout, definition, owner_id, visibility, scope_type, scope_id, is_default)
VALUES ('d0000000-0000-0000-0000-0000000000f2', 'rrhh.employee', 'Planilla por área', 'table',
        '{"sort":[{"field":"salary","dir":"desc"}],"group_by":"area","columns":["full_name","area","salary"]}',
        :paco, 'scope', 'rrhh.legal_entity', :empresa, true),
       ('d0000000-0000-0000-0000-0000000000f3', 'rrhh.employee', 'Plantilla', 'table',
        '{"columns":["full_name","area","salary"]}', :paco, 'scope', 'rrhh.legal_entity', :empresa, false);
SELECT 'Paco publica en todo el tenant (solo tiene permiso en su empresa)' AS caso,
       pg_temp.falla(format('INSERT INTO platform.saved_view(entity_code, name, layout, owner_id, visibility)
                             VALUES (%L, %L, %L, %L, %L)', 'rrhh.employee', 'Global', 'list', :paco, 'tenant')) AS resultado
UNION ALL
SELECT 'Segunda vista por defecto en la misma empresa',
       pg_temp.falla(format('UPDATE platform.saved_view SET is_default = true WHERE id = %L', 'd0000000-0000-0000-0000-0000000000f3'));
UPDATE saved_view SET name = 'Plantilla completa' WHERE id = 'd0000000-0000-0000-0000-0000000000f3';
SELECT name AS vista, version FROM saved_view WHERE id = 'd0000000-0000-0000-0000-0000000000f3';
SELECT set_config('app.member_id', '', false) \gset

\echo '== 3. Quién abre qué: la personal solo su dueño (404 para el resto); la compartida, quien lee la empresa'
SELECT v.name AS vista, fn_can_read_view(:rosa, v.id) AS rosa, fn_can_read_view(:paco, v.id) AS paco
FROM saved_view v ORDER BY v.name;
SELECT 'Paco abre la vista personal de Rosa' AS caso,
       pg_temp.falla(format('SELECT platform.fn_view_for(%L, %L)', :paco, 'd0000000-0000-0000-0000-0000000000f1')) AS resultado;

\echo '== 4. Seguridad por columna: sin rrhh.salary.read la columna se omite; filtrar u ordenar por ella no se ejecuta'
SELECT 'Rosa' AS quien, fn_view_for(:rosa, 'd0000000-0000-0000-0000-0000000000f3')->'definition'->'columns' AS columnas
UNION ALL
SELECT 'Paco', fn_view_for(:paco, 'd0000000-0000-0000-0000-0000000000f3')->'definition'->'columns';
SELECT 'Rosa abre la vista ordenada por remuneración' AS caso,
       pg_temp.falla(format('SELECT platform.fn_view_for(%L, %L)', :rosa, 'd0000000-0000-0000-0000-0000000000f2')) AS resultado;

\echo '== 5. Un campo no se borra ni cambia de tipo; al retirarlo, las vistas que lo usan quedan marcadas'
SELECT 'Borrar el campo área' AS caso,
       pg_temp.falla('DELETE FROM platform.view_field WHERE entity_code = ''rrhh.employee'' AND code = ''area''') AS resultado
UNION ALL
SELECT 'Cambiar área a texto',
       pg_temp.falla('UPDATE platform.view_field SET data_type = ''text'' WHERE entity_code = ''rrhh.employee'' AND code = ''area''');
UPDATE view_field SET retired_at = now() WHERE entity_code = 'rrhh.employee' AND code = 'area';
SELECT name AS vista, missing_fields AS campos_retirados FROM v_saved_view_stale ORDER BY name;
