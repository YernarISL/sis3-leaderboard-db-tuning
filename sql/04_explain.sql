-- EXPLAIN (ANALYZE, BUFFERS) for every query.
-- psql -v sch=before -f sql/04_explain.sql
-- psql -v sch=after  -f sql/04_explain.sql
-- Each query runs twice before EXPLAIN, so the cache is warm.
\set lb 5
\set pid 123456
SET search_path = :sch;
\pset pager off

\echo '################ Q1. Top-100 of a leaderboard'
\set q 'SELECT p.username, p.region, e.score, e.wins, e.losses FROM leaderboard_entries e JOIN players p ON p.id = e.player_id WHERE e.leaderboard_id = :lb ORDER BY e.score DESC, e.player_id DESC LIMIT 100'
:q \g /dev/null
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q1b. Deep page with OFFSET 100000'
\set q 'SELECT e.player_id, e.score FROM leaderboard_entries e WHERE e.leaderboard_id = :lb ORDER BY e.score DESC, e.player_id DESC LIMIT 100 OFFSET 100000'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q1c. Same page with KEYSET (seek) pagination'
-- the client remembers (score, player_id) of the last row of the previous page
SELECT score AS ks, player_id AS kp FROM leaderboard_entries
 WHERE leaderboard_id = :lb ORDER BY score DESC, player_id DESC OFFSET 99999 LIMIT 1 \gset
\set q 'SELECT e.player_id, e.score FROM leaderboard_entries e WHERE e.leaderboard_id = :lb AND (e.score, e.player_id) < (:ks, :kp) ORDER BY e.score DESC, e.player_id DESC LIMIT 100'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q2. One player: score and stats (primary key lookup)'
\set q 'SELECT p.username, p.region, e.score, e.wins, e.losses, e.best_score FROM leaderboard_entries e JOIN players p ON p.id = e.player_id WHERE e.leaderboard_id = :lb AND e.player_id = :pid'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q3. Rank of one player = 1 + number of players above him'
\set q 'SELECT 1 + count(*) AS rank FROM leaderboard_entries e WHERE e.leaderboard_id = :lb AND (e.score, e.player_id) > ((SELECT score FROM leaderboard_entries WHERE leaderboard_id = :lb AND player_id = :pid), :pid)'
:q;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q4a. Neighbours, naive form: my score comes from a JOINed subquery'
\set q 'SELECT e.player_id, e.score FROM leaderboard_entries e, (SELECT score FROM leaderboard_entries WHERE leaderboard_id = :lb AND player_id = :pid) me WHERE e.leaderboard_id = :lb AND (e.score, e.player_id) > (me.score, :pid) ORDER BY e.score, e.player_id LIMIT 5'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q4. Neighbours: 5 above + 5 below (my score = scalar subquery -> InitPlan parameter)'
\set q '(SELECT e.player_id, e.score FROM leaderboard_entries e WHERE e.leaderboard_id = :lb AND (e.score, e.player_id) > ((SELECT score FROM leaderboard_entries WHERE leaderboard_id = :lb AND player_id = :pid), :pid) ORDER BY e.score, e.player_id LIMIT 5) UNION ALL (SELECT e.player_id, e.score FROM leaderboard_entries e WHERE e.leaderboard_id = :lb AND (e.score, e.player_id) < ((SELECT score FROM leaderboard_entries WHERE leaderboard_id = :lb AND player_id = :pid), :pid) ORDER BY e.score DESC, e.player_id DESC LIMIT 5)'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q5. Match history of a player, newest 20 (no time filter)'
\set q 'SELECT match_id, score_delta, is_win, finished_at FROM match_results WHERE player_id = :pid ORDER BY finished_at DESC LIMIT 20'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q5b. Match history, last 30 days only (partition pruning)'
\set q 'SELECT match_id, score_delta, is_win, finished_at FROM match_results WHERE player_id = :pid AND finished_at >= timestamptz ''2026-10-29'' ORDER BY finished_at DESC LIMIT 20'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q6. Daily stats for the whole leaderboard in one month (analytics)'
\set q 'SELECT date_trunc(''day'', finished_at) d, count(*), avg(duration_ms)::int FROM match_results WHERE finished_at >= ''2026-11-01'' AND finished_at < ''2026-11-08'' GROUP BY 1 ORDER BY 1'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;

\echo '################ Q7. End of season: top-1000 with rank() for rewards'
\set q 'SELECT player_id, score, rank() OVER (ORDER BY score DESC, player_id DESC) FROM leaderboard_entries WHERE leaderboard_id = :lb ORDER BY score DESC, player_id DESC LIMIT 1000'
:q \g /dev/null
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) :q;
