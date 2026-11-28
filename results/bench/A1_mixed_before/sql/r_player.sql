-- GET /leaderboards/5/{user_id}  (score + stats)
\set pid random(1, 1000000)
SELECT p.username, p.region, e.score, e.wins, e.losses, e.best_score
FROM before.leaderboard_entries e JOIN before.players p ON p.id = e.player_id
WHERE e.leaderboard_id = 5 AND e.player_id = :pid;
