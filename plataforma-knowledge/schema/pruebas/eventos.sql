-- Outbox e inbox: el evento se guarda con el cambio y cada consumidor lo procesa una sola vez.
SET search_path = platform, public;
\set ON_ERROR_STOP on
\set QUIET on
\pset footer off

\echo '== 1. El cambio y su evento van en la misma transacción: si se revierte, no queda evento'
BEGIN;
SELECT fn_emit('issues.IssueReportado', 'issue', 'c0000000-0000-0000-0000-000000000001', '{"title":"A"}') \gset
ROLLBACK;
BEGIN;
SELECT fn_emit('issues.IssueReportado', 'issue', 'c0000000-0000-0000-0000-000000000002', '{"title":"B"}', 'system') AS ev \gset
COMMIT;
SELECT event_type AS evento, aggregate_id = 'c0000000-0000-0000-0000-000000000002' AS es_b, actor_type AS actor,
       published_at IS NULL AS pendiente
FROM outbox WHERE event_type = 'issues.IssueReportado';

\echo '== 2. Entrega al menos una vez: el mismo evento llega dos veces y el consumidor lo aplica una'
SELECT fn_begin_processing('notificaciones', :'ev') AS primera_vez,
       fn_begin_processing('notificaciones', :'ev') AS reintento,
       fn_begin_processing('metricas', :'ev')       AS otro_consumidor;

\echo '== 3. El identificador es UUID v7: ordenable por tiempo'
SELECT fn_emit('issues.IssueAsignado', 'issue', 'c0000000-0000-0000-0000-000000000002', '{}', 'system') > :'ev' AS posterior_mayor,
       substr(:'ev'::text, 15, 1) AS version;
