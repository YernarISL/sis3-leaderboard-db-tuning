-- GET /leaderboards/5/users/{id}/neighbors?radius=5
\set pid random(1, 1000000)
(SELECT e.player_id, e.score FROM before.leaderboard_entries e
  WHERE e.leaderboard_id = 5
    AND (e.score, e.player_id) > ((SELECT score FROM before.leaderboard_entries WHERE leaderboard_id = 5 AND player_id = :pid), :pid)
  ORDER BY e.score, e.player_id LIMIT 5)
UNION ALL
(SELECT e.player_id, e.score FROM before.leaderboard_entries e
  WHERE e.leaderboard_id = 5
    AND (e.score, e.player_id) < ((SELECT score FROM before.leaderboard_entries WHERE leaderboard_id = 5 AND player_id = :pid), :pid)
  ORDER BY e.score DESC, e.player_id DESC LIMIT 5);
