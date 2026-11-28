-- GET /leaderboards/5/{user_id}  (score + stats)
\set pid random(1, 1000000)
SELECT p.username, p.region, e.score, e.wins, e.losses, e.best_score
FROM after.leaderboard_entries e JOIN after.players p ON p.id = e.player_id
WHERE e.leaderboard_id = 5 AND e.player_id = :pid;
