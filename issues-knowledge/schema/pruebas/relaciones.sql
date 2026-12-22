-- Relaciones y acceso indirecto: sin autorreferencia, sin duplicados, sin ciclos; el bloqueo avisa
-- pero no impide; búsqueda, relaciones y menciones respetan la visibilidad del issue.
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
CREATE FUNCTION pg_temp.rel(a uuid, b uuid, t text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.falla(format('SELECT issues.fn_relate(%L, %L, %L, %L)', a, b, t, prueba.m('lia')))
$$;

SELECT fn_create_issue(prueba.t('SOP'), 'task', 'A: nueva API de tipo de cambio', prueba.m('lia'), '{"priority":"P2"}') AS a \gset
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'B: pantalla de tipo de cambio',  prueba.m('lia'), '{"priority":"P2"}') AS b \gset
SELECT fn_create_issue(prueba.t('SOP'), 'task', 'C: caché de tipo de cambio',     prueba.m('lia'), '{"priority":"P2"}') AS c \gset

\echo '== 1. Bloqueos: A bloquea a B; B queda bloqueado con motivo y fecha; no es un estado'
SELECT fn_relate(:'a', :'b', 'blocks', prueba.m('lia'), 'La pantalla consume la API') \gset
SELECT fn_issue_key(issue_id) AS bloqueado, fn_issue_key(blocker_id) AS por, reason AS motivo,
       blocked_since IS NOT NULL AS desde
FROM v_blocked_issue WHERE issue_id = :'b';

\echo '== 2. Sin autorreferencia, sin duplicados, sin ciclos'
SELECT 'A bloquea a A' AS caso, pg_temp.rel(:'a', :'a', 'blocks') AS resultado
UNION ALL SELECT 'A bloquea a B otra vez',           pg_temp.rel(:'a', :'b', 'blocks')
UNION ALL SELECT 'B bloquea a A (ciclo directo)',    pg_temp.rel(:'b', :'a', 'blocks');
SELECT fn_relate(:'b', :'c', 'blocks', prueba.m('lia')) \gset
SELECT fn_relate(:'a', :'c', 'relates', prueba.m('lia')) \gset
SELECT 'C bloquea a A (ciclo A→B→C→A)' AS caso, pg_temp.rel(:'c', :'a', 'blocks') AS resultado
UNION ALL SELECT 'C relacionado con A (ya existe A–C)', pg_temp.rel(:'c', :'a', 'relates')
UNION ALL SELECT 'C causa A (no es ciclo de bloqueo)',  coalesce(nullif(pg_temp.rel(:'c', :'a', 'causes'), 'MAL: no falló'), 'permitido');

\echo '== 3. El bloqueo avisa, no impide: B se acepta e inicia bloqueado'
SELECT fn_transition(:'b', 'accept', prueba.m('lia'), prueba.v(:'b')) \gset
SELECT fn_transition(:'b', 'start', prueba.m('max'), prueba.v(:'b')) \gset
SELECT v.status, EXISTS (SELECT 1 FROM v_blocked_issue WHERE issue_id = :'b') AS sigue_bloqueado
FROM v_issue v WHERE v.id = :'b';

\echo '== 4. Al cancelar el bloqueante, el bloqueo desaparece (se deriva, no se edita)'
SELECT fn_transition(:'a', 'cancel', prueba.m('lia'), prueba.v(:'a'), NULL, '{"reason":"Se usará un proveedor externo","resolution":"wont_do"}') \gset
SELECT EXISTS (SELECT 1 FROM v_blocked_issue WHERE issue_id = :'b') AS b_bloqueado,
       EXISTS (SELECT 1 FROM v_blocked_issue WHERE issue_id = :'c') AS c_bloqueado;
SELECT count(*) AS eventos_relacion FROM platform.outbox WHERE event_type = 'issues.RelacionCreada';

\echo '== 5. Acceso indirecto: un issue de un equipo privado no se filtra por relaciones, búsqueda ni menciones'
SELECT fn_create_issue(prueba.t('LEG'), 'task', 'Contrato con el proveedor de tipo de cambio', prueba.m('pia')) AS l1 \gset
SELECT fn_relate(:'c', :'l1', 'relates', prueba.m('lia')) \gset
SELECT 'max' AS quien, relation AS relacion, coalesce(other_key, '—') AS clave, other_title AS titulo
FROM fn_issue_relations(:'c', prueba.m('max'))
UNION ALL
SELECT 'lia', relation, coalesce(other_key, '—'), other_title FROM fn_issue_relations(:'c', prueba.m('lia'))
ORDER BY 1, 2, 3;
SELECT 'max' AS quien, count(*) AS resultados FROM fn_search(prueba.m('max'), 'tipo de cambio')
UNION ALL SELECT 'pia', count(*) FROM fn_search(prueba.m('pia'), 'tipo de cambio')
UNION ALL SELECT 'admin', count(*) FROM fn_search(prueba.m('admin'), 'tipo de cambio');
SELECT 'max abre el issue privado' AS caso,
       pg_temp.falla(format('SELECT issues.fn_transition(%L, %L, %L, %s)', :'l1', 'cancel', prueba.m('max'), prueba.v(:'l1'))) AS resultado
UNION ALL
SELECT 'el admin, sin acceso excepcional',
       pg_temp.falla(format('SELECT issues.fn_comment(%L, %L, %L)', :'l1', prueba.m('admin'), 'Revisión'));
SELECT array_length(mentioned_without_access, 1) AS mencionados_sin_acceso,
       mentioned_without_access[1] = prueba.m('max') AS es_max
FROM fn_comment(:'l1', prueba.m('pia'), '@Max @Lia revisen la cláusula 4', ARRAY[prueba.m('max'), prueba.m('lia')]);

\echo '== 6. Acceso excepcional del admin: con motivo y vencimiento, queda en el audit log'
SELECT set_config('app.member_id', prueba.m('admin')::text, false) \gset
INSERT INTO platform.role_assignment(member_id, role_id, scope_type, scope_id, is_exceptional, reason, expires_at)
SELECT prueba.m('admin'), id, 'issues.team', prueba.t('LEG'), true, 'Auditoría del contrato a pedido de gerencia',
       now() + interval '2 hours'
FROM platform.role WHERE code = 'team_lead';
SELECT fn_can_read(prueba.m('admin'), :'l1') AS admin_lee_ahora,
       (SELECT count(*) FROM platform.audit_log WHERE action = 'access.exceptional_granted') AS registros_en_audit;

\echo '== 7. Un invitado (externo) solo ve lo que reportó o sigue'
SELECT fn_create_issue(prueba.t('SOP'), 'bug', 'No puedo descargar mi factura', prueba.m('gus')) AS g1 \gset
SELECT fn_can_read(prueba.m('gus'), :'g1') AS ve_lo_suyo, fn_can_read(prueba.m('gus'), :'b') AS ve_otro,
       (SELECT count(*) FROM fn_search(prueba.m('gus'), 'tipo de cambio')) AS busca_tipo_de_cambio;
