-- rank = 1 + number of players above (used when Redis is cold)
\set pid random(1, 1000000)
SELECT 1 + count(*) FROM SCH.leaderboard_entries e
WHERE e.leaderboard_id = 5
  AND (e.score, e.player_id) > ((SELECT score FROM SCH.leaderboard_entries
                                 WHERE leaderboard_id = 5 AND player_id = :pid), :pid);
