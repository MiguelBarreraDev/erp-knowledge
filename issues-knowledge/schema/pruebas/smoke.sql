-- Ciclo básico: dos plantillas sobre el mismo motor, un issue de software de punta a punta,
-- una solicitud con aprobación, orden del backlog, ciclo con arrastre y métricas.
SET search_path = issues, public;
\set ON_ERROR_STOP on
\set QUIET on
\pset footer off

\echo '== 1. Dos plantillas, mismo motor: cada equipo recibe su workflow publicado como datos'
SELECT t.key AS equipo, tp.code AS plantilla, tp.archetype AS arquetipo,
       (SELECT count(*) FROM status s WHERE s.workflow_version_id = w.active_version_id) AS estados,
       (SELECT count(*) FROM transition x WHERE x.workflow_version_id = w.active_version_id) AS transiciones,
       tp.vocabulary->>'issue' AS se_llama
FROM team t JOIN template tp ON tp.id = t.template_id JOIN workflow w ON w.team_id = t.id ORDER BY t.key;

\echo '== 2. Crear rápido: nace en Triage con clave del equipo; los campos se validan contra el tipo'
SELECT fn_create_issue(prueba.t('SOP'), 'feature', 'Exportar el reporte de cierre a CSV', prueba.m('max'),
       '{"description":"El contador necesita el reporte en CSV para su planilla"}') AS f1 \gset
SELECT key, status, status_category AS categoria, version FROM v_issue WHERE id = :'f1';
DO $$ BEGIN
  PERFORM issues.fn_create_issue(prueba.t('SOP'), 'bug', 'Falla al guardar', prueba.m('max'), '{"custom_fields":{"environment":3}}');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
DO $$ BEGIN
  PERFORM issues.fn_create_issue(prueba.t('SOP'), 'feature', 'Con severidad', prueba.m('max'), '{"severity":"S2"}');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;

\echo '== 3. Software de punta a punta: aceptar, iniciar, enviar a revisión, aprobar'
DO $$ BEGIN   -- aceptar sin prioridad
  PERFORM issues.fn_transition((SELECT id FROM issues.v_issue WHERE key = 'SOP-1'), 'accept', prueba.m('lia'), 1);
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
SELECT fn_transition(:'f1', 'accept', prueba.m('lia'), prueba.v(:'f1'), NULL, '{"priority":"P1"}') AS v \gset
SELECT fn_transition(:'f1', 'start', prueba.m('max'), prueba.v(:'f1')) AS v \gset
DO $$ BEGIN   -- enviar a revisión sin criterios de aceptación
  PERFORM issues.fn_transition((SELECT id FROM issues.v_issue WHERE key = 'SOP-1'), 'submit_review', prueba.m('max'),
          prueba.v((SELECT id FROM issues.v_issue WHERE key = 'SOP-1')), NULL, '{"evidence":"PR #12"}');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
SELECT set_config('app.member_id', prueba.m('max')::text, false) \gset
UPDATE issue SET acceptance_criteria = 'Se descarga un CSV con las mismas columnas que la pantalla' WHERE id = :'f1';
SELECT fn_transition(:'f1', 'submit_review', prueba.m('max'), prueba.v(:'f1'), NULL,
       jsonb_build_object('evidence', 'PR #12', 'reviewer', prueba.m('noe'))) AS v \gset
DO $$ BEGIN   -- «corregido» es resolución de bugs, no de features
  PERFORM issues.fn_transition((SELECT id FROM issues.v_issue WHERE key = 'SOP-1'), 'approve_review', prueba.m('noe'),
          prueba.v((SELECT id FROM issues.v_issue WHERE key = 'SOP-1')), NULL, '{"resolution":"fixed"}');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
SELECT fn_transition(:'f1', 'approve_review', prueba.m('noe'), prueba.v(:'f1'), NULL, '{"resolution":"completed"}') AS v \gset
SELECT key, status, status_category AS categoria, resolution AS resolucion,
       assignee_id = prueba.m('max') AS assignee_max, reviewer_id = prueba.m('noe') AS reviewer_noe,
       started_at IS NOT NULL AS con_inicio, resolved_at IS NOT NULL AS con_resolucion, version
FROM v_issue WHERE id = :'f1';
SELECT kind AS tipo, CASE kind WHEN 'transition' THEN (old_value #>> '{}') || ' → ' || (new_value #>> '{}')
                           WHEN 'field' THEN field ELSE '' END AS cambio, to_category AS categoria
FROM issue_activity WHERE issue_id = :'f1' ORDER BY occurred_at, id;
SELECT event_type AS evento, actor_type AS actor FROM platform.outbox
WHERE aggregate_id = :'f1' ORDER BY occurred_at, event_id;

\echo '== 4. Solicitud de RRHH: campos obligatorios del formulario, aprobación y atención'
DO $$ BEGIN
  PERFORM issues.fn_create_issue(prueba.t('RH'), 'access_request', 'Acceso al sistema contable', prueba.m('ian'), '{}');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK %', split_part(SQLERRM, ':', 1); END $$;
SELECT fn_create_issue(prueba.t('RH'), 'access_request', 'Acceso al sistema contable', prueba.m('ian'),
       '{"custom_fields":{"system":"Contabilidad"}}') AS s1 \gset
SELECT fn_transition(:'s1', 'send_to_approval', prueba.m('eva'), prueba.v(:'s1'), NULL, '{"priority":"P2"}') AS v \gset
SELECT fn_transition(:'s1', 'approve', prueba.m('eva'), prueba.v(:'s1')) AS v \gset
SELECT fn_transition(:'s1', 'fulfill', prueba.m('ian'), prueba.v(:'s1')) AS v \gset
SELECT v.key, v.status, v.resolution AS resolucion, a.decision AS aprobacion, a.approver_id = prueba.m('eva') AS aprobo_eva
FROM v_issue v JOIN approval a ON a.issue_id = v.id WHERE v.id = :'s1';

\echo '== 5. Orden del backlog: un aceptado entra al final de su grupo de prioridad'
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Tarea P3 a', prueba.m('max')) AS b1 \gset
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Tarea P3 b', prueba.m('max')) AS b2 \gset
SELECT fn_create_issue(prueba.t('SOP'), 'bug',  'Caída en producción', prueba.m('max'), '{"severity":"S1"}') AS b3 \gset
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Tarea P1', prueba.m('max')) AS b4 \gset
SELECT fn_transition(:'b1', 'accept', prueba.m('lia'), prueba.v(:'b1'), NULL, '{"priority":"P3"}') \gset
SELECT fn_transition(:'b2', 'accept', prueba.m('lia'), prueba.v(:'b2'), NULL, '{"priority":"P3"}') \gset
SELECT fn_transition(:'b3', 'accept', prueba.m('lia'), prueba.v(:'b3'), NULL, '{"priority":"P0"}') \gset
SELECT fn_transition(:'b4', 'accept', prueba.m('lia'), prueba.v(:'b4'), NULL, '{"priority":"P1"}') \gset
SELECT row_number() OVER (ORDER BY rank) AS orden, key, title AS titulo, priority AS prioridad, rank
FROM v_issue WHERE team = 'SOP' AND status_category = 'unstarted' ORDER BY rank;

\echo '== 6. Ciclo: foto del compromiso, alcance agregado, cierre con arrastre'
UPDATE team SET cycles_enabled = true, cycle_days = 14 WHERE key = 'SOP';
INSERT INTO cycle(team_id, number, starts_on, ends_on) VALUES (prueba.t('SOP'), 1, '2026-12-07', '2026-12-21');
INSERT INTO cycle_issue(cycle_id, issue_id)
SELECT c.id, x FROM cycle c, unnest(ARRAY[:'b1'::uuid, :'f1'::uuid]) x WHERE c.team_id = prueba.t('SOP') AND c.number = 1;
SELECT fn_start_cycle(id) FROM cycle WHERE team_id = prueba.t('SOP') AND number = 1 \gset
INSERT INTO cycle_issue(cycle_id, issue_id)
SELECT id, :'b2' FROM cycle WHERE team_id = prueba.t('SOP') AND number = 1;
DO $$ BEGIN
  INSERT INTO issues.cycle(team_id, number, starts_on, ends_on, status)
  VALUES (prueba.t('SOP'), 9, '2027-01-01', '2027-01-15', 'active');
  RAISE NOTICE 'MAL'; EXCEPTION WHEN others THEN RAISE NOTICE 'OK un solo ciclo activo por equipo'; END $$;
SELECT fn_close_cycle(id) AS siguiente FROM cycle WHERE team_id = prueba.t('SOP') AND number = 1 \gset
SELECT number AS ciclo, status AS estado, committed AS comprometido, added AS agregado, completed AS completado,
       carried AS arrastrado, carried_in AS recibido
FROM v_cycle_summary WHERE team_id = prueba.t('SOP') ORDER BY number;

\echo '== 7. Métricas desde el historial: intervalos por categoría y tiempos del issue terminado'
SELECT category AS categoria, left_at IS NULL AS abierto FROM v_category_interval WHERE issue_id = :'f1'
ORDER BY entered_at;
SELECT lead_time >= cycle_time AS lead_mayor_o_igual_que_cycle FROM v_issue_flow_time WHERE issue_id = :'f1';

\echo '== 8. Guardas de asignación, formulario y planificación'
CREATE FUNCTION pg_temp.falla(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'MAL: no falló';
EXCEPTION WHEN others THEN RETURN split_part(SQLERRM, ':', 1);
END $$;
SELECT fn_create_issue(prueba.t('RH'), 'certificate_request', 'Constancia para el banco', prueba.m('ian'),
       '{"custom_fields":{"purpose":"banco"}}') AS s2 \gset
UPDATE issue SET type_id = (SELECT id FROM issue_type WHERE team_id = prueba.t('RH') AND code = 'access_request'),
                 custom_fields = '{}'
WHERE id = :'s2';
INSERT INTO cycle(team_id, number, starts_on, ends_on) VALUES (prueba.t('RH'), 1, '2026-12-07', '2026-12-21');
WITH p AS (INSERT INTO project(name, owner_id)
           VALUES ('Cierre contable', prueba.m('lia')), ('Portal de pagos', prueba.m('lia')) RETURNING id)
INSERT INTO project_team(project_id, team_id) SELECT id, prueba.t('SOP') FROM p;
INSERT INTO milestone(project_id, name, target_on)
SELECT id, 'Piloto', '2027-02-01' FROM project WHERE name = 'Cierre contable';
SELECT 'Asignar a Pia, que no trabaja en SOP' AS caso,
       pg_temp.falla(format('SELECT issues.fn_assign(%L, %L, %L, %s)', :'b4', prueba.m('pia'), prueba.m('lia'), prueba.v(:'b4'))) AS resultado
UNION ALL
SELECT 'Cambiar de tipo y enviar sin el dato que exige el nuevo formulario',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'s2', 'send_to_approval',
                            prueba.m('eva'), prueba.v(:'s2'), '{"priority":"P3"}'))
UNION ALL
SELECT 'Planificar en otro ciclo un issue que ya está en el ciclo 2',
       pg_temp.falla(format('INSERT INTO issues.cycle(team_id, number, starts_on, ends_on) VALUES (%L, 3, %L, %L);
                             INSERT INTO issues.cycle_issue(cycle_id, issue_id)
                             SELECT id, %L FROM issues.cycle WHERE team_id = %L AND number = 3',
                            prueba.t('SOP'), '2027-01-04', '2027-01-18', :'b1', prueba.t('SOP')))
UNION ALL
SELECT 'Agregar un issue al ciclo cerrado',
       pg_temp.falla(format('INSERT INTO issues.cycle_issue(cycle_id, issue_id)
                             SELECT id, %L FROM issues.cycle WHERE team_id = %L AND number = 1', :'b3', prueba.t('SOP')))
UNION ALL
SELECT 'Agregar un issue de SOP al ciclo de RH',
       pg_temp.falla(format('INSERT INTO issues.cycle_issue(cycle_id, issue_id)
                             SELECT id, %L FROM issues.cycle WHERE team_id = %L', :'b3', prueba.t('RH')))
UNION ALL
SELECT 'Hito de un proyecto distinto al del issue',
       pg_temp.falla(format('UPDATE issues.issue SET project_id = (SELECT id FROM issues.project WHERE name = %L),
                                    milestone_id = (SELECT id FROM issues.milestone WHERE name = %L) WHERE id = %L',
                            'Portal de pagos', 'Piloto', :'b3'));

\echo '== 9. Proyectos: al menos un equipo; un issue de otro equipo lo suma; se ven por sus equipos'
SELECT 'Proyecto sin equipo' AS caso,
       pg_temp.falla('SET CONSTRAINTS ALL IMMEDIATE; INSERT INTO issues.project(name, owner_id) VALUES (''Huérfano'', prueba.m(''lia''))') AS resultado
UNION ALL
SELECT 'Quitar el único equipo de un proyecto',
       pg_temp.falla(format('SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM issues.project_team WHERE project_id = (SELECT id FROM issues.project WHERE name = %L)',
                            'Portal de pagos'));
UPDATE issue SET project_id = (SELECT id FROM project WHERE name = 'Cierre contable') WHERE id = :'s2';
SELECT string_agg(t.key, ', ' ORDER BY t.key) AS equipos_de_cierre_contable,
       (SELECT count(*) FROM platform.outbox WHERE event_type = 'issues.EquipoSumadoAProyecto') AS avisos
FROM project_team pt JOIN team t ON t.id = pt.team_id
WHERE pt.project_id = (SELECT id FROM project WHERE name = 'Cierre contable');
WITH p AS (INSERT INTO project(name, owner_id) VALUES ('Auditoría interna', prueba.m('pia')) RETURNING id)
INSERT INTO project_team(project_id, team_id) SELECT id, prueba.t('LEG') FROM p;
SELECT q.name AS proyecto, fn_can_read_project(prueba.m('max'), q.id) AS max_lo_ve,
       fn_can_read_project(prueba.m('pia'), q.id) AS pia_lo_ve
FROM project q WHERE q.name IN ('Cierre contable', 'Auditoría interna') ORDER BY q.name;

\echo '== 10. Vistas: el módulo declara su catálogo; el motor de plataforma valida y guarda'
SELECT code AS campo, data_type AS tipo, groupable AS agrupable, aggregable AS sumable
FROM platform.view_field WHERE entity_code = 'issues.issue' AND source = 'custom' ORDER BY code;
SELECT caso, coalesce(split_part(platform.fn_view_definition_error(ent, layout, def::jsonb), ':', 1), 'válida') AS resultado
FROM (VALUES
  ('Tablero por estado, solo mis issues',  'issues.issue', 'board',
   '{"group_by":"status","filter":{"field":"assignee","op":"in","value":["me"]},"sort":[{"field":"rank","dir":"asc"}]}'),
  ('Tablero por etiquetas (varios valores)', 'issues.issue', 'board', '{"group_by":"labels"}'),
  ('Calendario por fecha límite',          'issues.issue', 'calendar', '{"date_field":"due_date"}'),
  ('Línea de tiempo de issues',            'issues.issue', 'timeline', '{"start_field":"created_at","end_field":"due_date"}'),
  ('Línea de tiempo de proyectos',         'issues.project', 'timeline', '{"start_field":"starts_on","end_field":"target_on"}'),
  ('Gráfico: estimación por prioridad',    'issues.issue', 'chart', '{"group_by":"priority","measure":{"agg":"sum","field":"estimate"}}'),
  ('Solicitudes agrupadas por motivo',     'issues.issue', 'table', '{"group_by":"cf.purpose","columns":["key","title","cf.purpose","cf.copies"]}'),
  ('Filtrar por un orden manual',          'issues.issue', 'list', '{"filter":{"field":"rank","op":"eq","value":"a"}}')
) t(caso, ent, layout, def);
SELECT set_config('app.member_id', prueba.m('lia')::text, false) \gset
INSERT INTO platform.saved_view(entity_code, name, layout, definition, owner_id, visibility, scope_type, scope_id, is_default)
VALUES ('issues.issue', 'Tablero de SOP', 'board', '{"group_by":"status","sort":[{"field":"rank","dir":"asc"}]}',
        prueba.m('lia'), 'scope', 'issues.team', prueba.t('SOP'), true) RETURNING id AS v_sop \gset
SELECT set_config('app.member_id', prueba.m('pia')::text, false) \gset
INSERT INTO platform.saved_view(entity_code, name, layout, definition, owner_id, visibility, scope_type, scope_id)
VALUES ('issues.issue', 'Contratos por vencer', 'calendar', '{"date_field":"due_date"}',
        prueba.m('pia'), 'scope', 'issues.team', prueba.t('LEG')) RETURNING id AS v_leg \gset
SELECT set_config('app.member_id', prueba.m('max')::text, false) \gset
SELECT 'Max publica una vista para SOP (es miembro, no líder)' AS caso,
       pg_temp.falla(format('INSERT INTO platform.saved_view(entity_code, name, layout, owner_id, visibility, scope_type, scope_id)
                             VALUES (%L, %L, %L, %L, %L, %L, %L)', 'issues.issue', 'Mía para todos', 'list',
                            prueba.m('max'), 'scope', 'issues.team', prueba.t('SOP'))) AS resultado;
SELECT set_config('app.member_id', '', false) \gset
SELECT v.name AS vista, platform.fn_can_read_view(prueba.m('max'), v.id) AS max,
       platform.fn_can_read_view(prueba.m('eva'), v.id) AS eva, platform.fn_can_read_view(prueba.m('gus'), v.id) AS gus
FROM platform.saved_view v WHERE v.id IN (:'v_sop', :'v_leg') ORDER BY v.name;
