-- Background worker: apply one finished 1v1 match (event from Kafka)
-- rows are always locked in the same order (smaller player_id first) -> no deadlocks
\set a random(1, 1000000)
\set b random(1, 1000000)
\set lo least(:a, :b)
\set hi greatest(:a, :b) + (case when :a = :b then 1 else 0 end)
BEGIN;
INSERT INTO before.match_results
SELECT m.id, v.pid, 5, v.delta, v.win, v.place, 600000, now()
FROM (SELECT gen_random_uuid() AS id) m,
     (VALUES (:lo::bigint, 25, true, 1::smallint), (:hi::bigint, -15, false, 2::smallint)) v(pid, delta, win, place);
INSERT INTO before.leaderboard_entries AS e (leaderboard_id, player_id, score, wins, best_score)
VALUES (5, :lo, 1025, 1, 1025)
ON CONFLICT (leaderboard_id, player_id) DO UPDATE
  SET score = e.score + 25, wins = e.wins + 1,
      best_score = greatest(e.best_score, e.score + 25), updated_at = now();
INSERT INTO before.leaderboard_entries AS e (leaderboard_id, player_id, score, losses)
VALUES (5, :hi, 985, 1)
ON CONFLICT (leaderboard_id, player_id) DO UPDATE
  SET score = greatest(0, e.score - 15), losses = e.losses + 1, updated_at = now();
END;
