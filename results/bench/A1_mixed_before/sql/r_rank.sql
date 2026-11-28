-- rank of a player = 1 + players above him (fallback when Redis is cold)
\set pid random(1, 1000000)
SELECT 1 + count(*) FROM before.leaderboard_entries e
WHERE e.leaderboard_id = 5
  AND (e.score, e.player_id) > ((SELECT score FROM before.leaderboard_entries
                                 WHERE leaderboard_id = 5 AND player_id = :pid), :pid);
