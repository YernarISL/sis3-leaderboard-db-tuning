-- GET /leaderboards/5/top?limit=100
SELECT p.username, p.region, e.score, e.wins, e.losses
FROM before.leaderboard_entries e JOIN before.players p ON p.id = e.player_id
WHERE e.leaderboard_id = 5
ORDER BY e.score DESC, e.player_id DESC LIMIT 100;
