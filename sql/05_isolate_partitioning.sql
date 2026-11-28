-- Partitioning vs a single table with the same index.
-- Adds temporary indexes to before.match_results and drops them at the end.
\pset pager off
\set pid 123456
SET maintenance_work_mem = '512MB';
\timing on
\echo '--- build the same index on the unpartitioned 20M-row table'
CREATE INDEX IF NOT EXISTS tmp_mr_player_time ON before.match_results (player_id, finished_at DESC);
\echo '--- and a BRIN index on finished_at (tiny index for time-correlated data)'
CREATE INDEX IF NOT EXISTS tmp_mr_brin ON before.match_results USING brin (finished_at);
\timing off
VACUUM ANALYZE before.match_results;

\echo '--- index sizes: one big index vs 8 small ones'
SELECT 'before (1 table)' AS variant, pg_size_pretty(pg_relation_size('before.tmp_mr_player_time')) AS player_time_idx
UNION ALL
SELECT 'after (sum of partitions)', pg_size_pretty(sum(pg_relation_size(i.indexrelid)))
FROM pg_inherits h JOIN pg_index i ON i.indrelid = h.inhrelid
JOIN pg_class c ON c.oid = i.indexrelid
WHERE h.inhparent = 'after.match_results'::regclass AND c.relname LIKE '%player_id_finished_at%';

\echo '################ Q5 unpartitioned + index'
SELECT match_id, score_delta, is_win, finished_at FROM before.match_results WHERE player_id = :pid ORDER BY finished_at DESC LIMIT 20 \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) SELECT match_id, score_delta, is_win, finished_at FROM before.match_results WHERE player_id = :pid ORDER BY finished_at DESC LIMIT 20;
\echo '################ Q5 partitioned + index'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) SELECT match_id, score_delta, is_win, finished_at FROM after.match_results WHERE player_id = :pid ORDER BY finished_at DESC LIMIT 20;

\echo '################ Q6 unpartitioned + BRIN'
SELECT 1 FROM before.match_results WHERE finished_at >= '2026-11-01' AND finished_at < '2026-11-08' LIMIT 1 \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) SELECT date_trunc('day', finished_at) d, count(*), avg(duration_ms)::int FROM before.match_results WHERE finished_at >= '2026-11-01' AND finished_at < '2026-11-08' GROUP BY 1 ORDER BY 1;
\echo '################ Q6 partitioned (pruning)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) SELECT date_trunc('day', finished_at) d, count(*), avg(duration_ms)::int FROM after.match_results WHERE finished_at >= '2026-11-01' AND finished_at < '2026-11-08' GROUP BY 1 ORDER BY 1;

\echo '################ Retention: remove June 2026 (3.3M rows). Run in a transaction and ROLLBACK.'
SELECT pg_current_wal_lsn() AS l0 \gset
\timing on
BEGIN;
DELETE FROM before.match_results WHERE finished_at < '2026-07-01';
ROLLBACK;
\timing off
SELECT pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), :'l0')) AS wal_written_by_delete;
SELECT pg_current_wal_lsn() AS l0 \gset
\timing on
BEGIN;
ALTER TABLE after.match_results DETACH PARTITION after.match_results_2026_06;
DROP TABLE after.match_results_2026_06;
ROLLBACK;
\timing off
SELECT pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), :'l0')) AS wal_written_by_drop_partition;

\echo '--- cleanup: "before" must stay untuned for the benchmarks'
DROP INDEX before.tmp_mr_player_time;
DROP INDEX before.tmp_mr_brin;
