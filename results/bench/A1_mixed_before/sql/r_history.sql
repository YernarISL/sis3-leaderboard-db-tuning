-- GET /players/{id}/matches  (last 20)
\set pid random(1, 1000000)
SELECT match_id, score_delta, is_win, finished_at
FROM before.match_results WHERE player_id = :pid
ORDER BY finished_at DESC LIMIT 20;
