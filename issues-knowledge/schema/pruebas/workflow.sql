-- Reglas del motor: transiciones válidas e inválidas, permisos y relación, resolución obligatoria,
-- reviewer distinto del assignee, conflicto de versión, idempotencia, reapertura, sistema, agentes,
-- versiones de workflow, mover de equipo y releases.
SET search_path = issues, public;
\set ON_ERROR_STOP on
\set QUIET on
\pset footer off

CREATE FUNCTION pg_temp.falla(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'MAL: no falló';
EXCEPTION WHEN others THEN RETURN split_part(SQLERRM, ':', 1);
END $$;

SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Migrar el job de cierre', prueba.m('max'),
       '{"acceptance_criteria":"El job corre en el nuevo scheduler"}') AS w1 \gset
SELECT set_config('test.w1', :'w1', false) \gset

\echo '== 1. Solo transiciones declaradas, solo por comando, solo con permiso'
SELECT 'Triage → En progreso (sin atajos)' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s)', :'w1', 'start', prueba.m('lia'), prueba.v(:'w1'))) AS resultado
UNION ALL
SELECT 'UPDATE directo del estado',
       pg_temp.falla(format('UPDATE issues.issue SET status_category = %L WHERE id = %L', 'unstarted', :'w1'))
UNION ALL
SELECT 'Max acepta sin issues.issue.triage',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'accept', prueba.m('max'),
                            prueba.v(:'w1'), '{"priority":"P2"}'))
UNION ALL
SELECT 'Versión vieja (otra persona editó antes)',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'accept', prueba.m('lia'),
                            prueba.v(:'w1') - 1, '{"priority":"P2"}'));

\echo '== 2. Lo que la interfaz ofrece sale del backend: acciones disponibles por persona'
SELECT 'lia' AS quien, string_agg(command, ', ' ORDER BY command) AS acciones FROM fn_available_transitions(:'w1', prueba.m('lia'))
UNION ALL
SELECT 'max', coalesce(string_agg(command, ', ' ORDER BY command), '(ninguna)') FROM fn_available_transitions(:'w1', prueba.m('max'));

\echo '== 3. Un comando repetido con el mismo request_id se aplica una sola vez'
SELECT fn_transition(:'w1', 'accept', prueba.m('lia'), prueba.v(:'w1'), 'aaaaaaaa-0000-0000-0000-000000000001', '{"priority":"P2"}') AS primera,
       fn_transition(:'w1', 'accept', prueba.m('lia'), 1, 'aaaaaaaa-0000-0000-0000-000000000001', '{"priority":"P2"}') AS reintento;
SELECT count(*) AS eventos_aceptado FROM platform.outbox WHERE aggregate_id = :'w1' AND event_type = 'issues.IssueAceptado';

\echo '== 4. Revisión: reviewer obligatorio, distinto del assignee, persona y con permiso'
SELECT fn_transition(:'w1', 'start', prueba.m('max'), prueba.v(:'w1')) \gset
SELECT 'sin reviewer' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'submit_review', prueba.m('max'),
                            prueba.v(:'w1'), '{"evidence":"PR #20"}')) AS resultado
UNION ALL
SELECT 'el assignee como reviewer',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'submit_review', prueba.m('max'),
                            prueba.v(:'w1'), jsonb_build_object('evidence', 'PR #20', 'reviewer', prueba.m('max'))))
UNION ALL
SELECT 'un agente como reviewer',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'submit_review', prueba.m('max'),
                            prueba.v(:'w1'), jsonb_build_object('evidence', 'PR #20', 'reviewer', prueba.m('bot'))))
UNION ALL
SELECT 'reviewer de otro equipo',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'submit_review', prueba.m('max'),
                            prueba.v(:'w1'), jsonb_build_object('evidence', 'PR #20', 'reviewer', prueba.m('eva'))))
UNION ALL
SELECT 'sin evidencia',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'submit_review', prueba.m('max'),
                            prueba.v(:'w1'), jsonb_build_object('reviewer', prueba.m('noe'))));
SELECT fn_transition(:'w1', 'submit_review', prueba.m('max'), prueba.v(:'w1'), NULL,
       jsonb_build_object('evidence', 'PR #20', 'reviewer', prueba.m('noe'))) \gset
SELECT 'Lia (líder, no es la reviewer) aprueba' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'approve_review', prueba.m('lia'),
                            prueba.v(:'w1'), '{"resolution":"completed"}')) AS resultado
UNION ALL
SELECT 'Noe rechaza sin motivo',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s)', :'w1', 'reject_review', prueba.m('noe'), prueba.v(:'w1')));
SELECT fn_transition(:'w1', 'reject_review', prueba.m('noe'), prueba.v(:'w1'), NULL, '{"reason":"Falta el reintento ante error"}') \gset
SELECT status, review_rejections AS rechazos FROM v_issue v JOIN issue i USING (id) WHERE id = :'w1';

\echo '== 5. Resolución: obligatoria al terminar, de la clase correcta; el éxito solo por revisión'
SELECT fn_create_issue(prueba.t('SOP'), 'bug', 'Botón duplicado en cierre', prueba.m('max')) AS w2 \gset
SELECT fn_create_issue(prueba.t('SOP'), 'bug', 'Botón repetido al cerrar', prueba.m('noe')) AS w3 \gset
SELECT 'rechazar sin resolución' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s)', :'w3', 'reject', prueba.m('lia'), prueba.v(:'w3'))) AS resultado
UNION ALL
SELECT 'cancelar como «completado»',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w3', 'cancel', prueba.m('lia'),
                            prueba.v(:'w3'), '{"reason":"x","resolution":"completed"}'))
UNION ALL
SELECT 'duplicado sin el original',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w3', 'reject', prueba.m('lia'),
                            prueba.v(:'w3'), '{"resolution":"duplicate"}'));
SELECT fn_transition(:'w3', 'reject', prueba.m('lia'), prueba.v(:'w3'), NULL,
       jsonb_build_object('resolution', 'duplicate', 'duplicate_of', :'w2')) \gset
SELECT v.status, v.resolution AS resolucion, r.type AS relacion, fn_issue_key(r.target_id) = fn_issue_key(:'w2') AS apunta_al_original
FROM v_issue v JOIN issue_relation r ON r.source_id = v.id WHERE v.id = :'w3';

\echo '== 6. Cerrado no se edita; acepta comentarios; se reabre con justificación y conserva el inicio'
SELECT fn_transition(:'w1', 'submit_review', prueba.m('max'), prueba.v(:'w1'), NULL, '{"evidence":"PR #21"}') \gset
SELECT fn_transition(:'w1', 'approve_review', prueba.m('noe'), prueba.v(:'w1'), NULL, '{"resolution":"completed"}') \gset
SELECT started_at AS inicio FROM issue WHERE id = :'w1' \gset
SELECT 'editar el título de un issue cerrado' AS caso,
       pg_temp.falla(format('UPDATE issues.issue SET title = %L WHERE id = %L', 'Otro', :'w1')) AS resultado
UNION ALL
SELECT 'reabrir sin justificación',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s)', :'w1', 'reopen', prueba.m('max'), prueba.v(:'w1')))
UNION ALL
SELECT 'Noe reabre lo que no reportó',
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'w1', 'reopen', prueba.m('noe'),
                            prueba.v(:'w1'), '{"reason":"x"}'));
SELECT comment_id IS NOT NULL AS comento FROM fn_comment(:'w1', prueba.m('noe'), 'Quedó en producción el lunes');
SELECT fn_transition(:'w1', 'reopen', prueba.m('max'), prueba.v(:'w1'), NULL, '{"reason":"Falla con el horario de verano"}') \gset
SELECT v.status, v.resolution IS NULL AS sin_resolucion, i.resolved_at IS NULL AS sin_fecha_resolucion,
       i.started_at = :'inicio' AS conserva_inicio, i.reopen_count AS reaperturas
FROM v_issue v JOIN issue i USING (id) WHERE id = :'w1';

\echo '== 7. Padre e hijos: un solo nivel; el padre no se resuelve con hijos abiertos'
SELECT fn_create_issue(prueba.t('SOP'), 'feature', 'Cierre contable automático', prueba.m('lia'),
       '{"acceptance_criteria":"Cierra sin intervención","priority":"P2"}') AS p1 \gset
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Paso 1 del cierre', prueba.m('lia'),
       jsonb_build_object('parent_id', :'p1')) AS h1 \gset
SELECT 'nieto' AS caso,
       pg_temp.falla(format('SELECT issues.fn_create_issue(%L, %L, %L, %L, %L)', prueba.t('SOP'), 'task', 'Subpaso',
                            prueba.m('lia'), jsonb_build_object('parent_id', :'h1'))) AS resultado;
SELECT fn_transition(:'p1', 'accept', prueba.m('lia'), prueba.v(:'p1')) \gset
SELECT fn_transition(:'p1', 'start', prueba.m('max'), prueba.v(:'p1')) \gset
SELECT fn_transition(:'p1', 'submit_review', prueba.m('max'), prueba.v(:'p1'), NULL,
       jsonb_build_object('evidence', 'PR #30', 'reviewer', prueba.m('lia'))) \gset
SELECT 'aprobar el padre con un hijo abierto' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s, NULL, %L)', :'p1', 'approve_review', prueba.m('lia'),
                            prueba.v(:'p1'), '{"resolution":"completed"}')) AS resultado;

\echo '== 8. El sistema ejecuta comandos con las mismas reglas: cierra por falta de respuesta, no acepta'
SELECT fn_create_issue(prueba.t('SOP'), 'bug', 'Error raro sin pasos', prueba.m('gus')) AS w4 \gset
SELECT 'el sistema intenta aceptar' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, NULL, %s, NULL, %L)', :'w4', 'accept',
                            prueba.v(:'w4'), '{"priority":"P3"}')) AS resultado;
SELECT fn_transition(:'w4', 'request_info', prueba.m('lia'), prueba.v(:'w4'), NULL, '{"comment":"¿Qué pasos sigues?"}') \gset
SELECT fn_transition(:'w4', 'close_no_response', NULL, prueba.v(:'w4')) \gset
SELECT v.status, v.resolution AS resolucion, a.actor_type AS actor
FROM v_issue v JOIN issue_activity a ON a.issue_id = v.id AND a.kind = 'transition'
WHERE v.id = :'w4' ORDER BY a.occurred_at DESC LIMIT 1;

\echo '== 9. Un agente trabaja un issue con su propia identidad; una persona lo revisa'
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Actualizar dependencias', prueba.m('lia'),
       '{"acceptance_criteria":"Pruebas en verde","priority":"P3"}') AS w5 \gset
SELECT fn_transition(:'w5', 'accept', prueba.m('lia'), prueba.v(:'w5')) \gset
SELECT fn_assign(:'w5', prueba.m('bot'), prueba.m('lia'), prueba.v(:'w5')) \gset
SELECT fn_transition(:'w5', 'start', prueba.m('bot'), prueba.v(:'w5')) \gset
SELECT fn_transition(:'w5', 'submit_review', prueba.m('bot'), prueba.v(:'w5'), NULL,
       jsonb_build_object('evidence', 'PR #41', 'reviewer', prueba.m('lia'))) \gset
SELECT fn_transition(:'w5', 'approve_review', prueba.m('lia'), prueba.v(:'w5'), NULL, '{"resolution":"completed"}') \gset
SELECT new_value #>> '{}' AS a_estado, actor_type AS actor FROM issue_activity
WHERE issue_id = :'w5' AND kind = 'transition' ORDER BY occurred_at, id;

\echo '== 10. Un workflow publicado no se edita; una versión inválida no se publica'
SELECT 'renombrar un estado publicado' AS caso,
       pg_temp.falla(format('UPDATE issues.status SET name = %L WHERE id = %L', 'Hecho!', (SELECT status_id FROM issues.issue WHERE id = :'w5'))) AS resultado;
INSERT INTO workflow_version(workflow_id, version) SELECT id, 99 FROM workflow WHERE team_id = prueba.t('SOP') RETURNING id AS wv \gset
INSERT INTO status(workflow_version_id, code, name, category, is_initial) VALUES
  (:'wv', 'new', 'Nuevo', 'backlog', true), (:'wv', 'done', 'Hecho', 'completed', false);
INSERT INTO transition(workflow_version_id, code, command, from_status_id, to_status_id, event)
SELECT :'wv', 'X1', 'finish', (SELECT id FROM status WHERE workflow_version_id = :'wv' AND code = 'new'),
       (SELECT id FROM status WHERE workflow_version_id = :'wv' AND code = 'done'), 'IssueResuelto';
SELECT 'publicar sin estado cancelado' AS caso, pg_temp.falla(format('SELECT issues.fn_publish_workflow_version(%L)', :'wv')) AS resultado;

\echo '== 11. Mover de equipo: toma el workflow del destino, mapea por categoría y la clave vieja redirige'
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'Revisar cláusula de datos', prueba.m('lia'), '{"priority":"P2"}') AS w6 \gset
SELECT fn_transition(:'w6', 'accept', prueba.m('lia'), prueba.v(:'w6')) \gset
SELECT fn_issue_key(:'w6') AS clave_vieja \gset
SELECT 'Lia mueve a RRHH (no reporta allí)' AS caso,
       pg_temp.falla(format('SELECT issues.fn_move_to_team(%L, %L, %L, %s)', :'w6', prueba.t('RH'), prueba.m('lia'), prueba.v(:'w6'))) AS resultado
UNION ALL
SELECT 'el admin mueve a RRHH (no usa el tipo tarea)',
       pg_temp.falla(format('SELECT issues.fn_move_to_team(%L, %L, %L, %s)', :'w6', prueba.t('RH'), prueba.m('admin'), prueba.v(:'w6')))
UNION ALL
SELECT 'el admin mueve a LEG (equipo privado)',
       pg_temp.falla(format('SELECT issues.fn_move_to_team(%L, %L, %L, %s)', :'w6', prueba.t('LEG'), prueba.m('admin'), prueba.v(:'w6')));
SELECT fn_move_to_team(:'w6', prueba.t('LEG'), prueba.m('lia'), prueba.v(:'w6')) AS clave_nueva;
SELECT v.status, fn_find_by_key(:'clave_vieja') = v.id AS clave_vieja_redirige FROM v_issue v WHERE v.id = :'w6';

\echo '== 12. Releases (extensión): solo issues terminados; libera quien tiene permiso; lo liberado no cambia'
INSERT INTO issues_releases.product(code, name) VALUES ('ERP', 'ERP') RETURNING id AS prod \gset
INSERT INTO issues_releases.release(product_id, version, status) VALUES (:'prod', '2.4.0', 'staging') RETURNING id AS rel \gset
INSERT INTO issues_releases.release_issue(release_id, issue_id) VALUES (:'rel', :'w5');
SELECT 'agregar un issue no terminado' AS caso,
       pg_temp.falla(format('INSERT INTO issues_releases.release_issue(release_id, issue_id) VALUES (%L, %L)', :'rel', :'w1')) AS resultado;
SELECT set_config('app.member_id', prueba.m('max')::text, false) \gset
SELECT 'Max aprueba el release' AS caso,
       pg_temp.falla(format('UPDATE issues_releases.release SET status = %L WHERE id = %L', 'approved', :'rel')) AS resultado;
SELECT set_config('app.member_id', prueba.m('admin')::text, false) \gset
UPDATE issues_releases.release SET status = 'approved' WHERE id = :'rel';
UPDATE issues_releases.release SET status = 'production', deployed_at = now() WHERE id = :'rel';
SELECT 'sacar un issue de un release en producción' AS caso,
       pg_temp.falla(format('DELETE FROM issues_releases.release_issue WHERE release_id = %L', :'rel')) AS resultado;
SELECT version, status, approved_by = prueba.m('admin') AS aprobo_admin FROM issues_releases.release WHERE id = :'rel';
