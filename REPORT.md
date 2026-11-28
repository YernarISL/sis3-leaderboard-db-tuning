# SIS-3 — Database tuning for the Game Leaderboard

Raw outputs are in [`results/`](results/), how to run everything is in [README.md](README.md).

## 0. Setup

|            |                                                                                                                       |
| ---------- | --------------------------------------------------------------------------------------------------------------------- |
| PostgreSQL | 16, primary + 1 streaming replica (hot standby)                                                                       |
| Pooler     | PgBouncer 1.22, `pool_mode = transaction`, `default_pool_size = 8`                                                    |
| Machine    | 2 vCPU, 7 GB RAM, SSD; primary on CPU 0, replica on CPU 1 (`taskset`)                                                 |
| Data       | 1M players, 6 leaderboards (3 seasons × 2 modes), 5.2M leaderboard entries, 20M match results (Jun–Nov 2026), ~4.5 GB |
| Load       | `pgbench`, custom scripts, `-M prepared`, per-transaction log → percentiles by [bench/analyze.py](bench/analyze.py)   |
| Config     | same [postgresql.conf](docker/postgresql.conf) for both variants                                                      |

BEFORE and AFTER are two schemas (`before`, `after`) in one database with the same rows; AFTER is
copied from BEFORE. Both are `VACUUM ANALYZE`d. EXPLAIN plans are taken on the 3rd run (warm cache).

Limitations: pgbench runs on the same 2 vCPU as the servers, so absolute TPS is low and some p99
values are noisy. pgbench is closed-loop (a client waits for a response before sending the next
request), so a slow server also lowers the offered load. Variants are therefore compared at the same
number of clients, with TPS reported next to latency.

## 1. Schema

### 1.1 Problems in the SIS-1 model

| SIS-1                                         | Problem                                                                                                                                          | Fix                                                                                                                             |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------- |
| `User.current_rank`, `best_rank`              | Rank is derived. One match shifts the rank of every player between the old and new position, so storing it means thousands of UPDATEs per match. | Rank is computed (Redis `ZREVRANK`, or `COUNT` over an index in Postgres). Final rank is stored once, at season end.            |
| `User.wins`, `loses`                          | Stats are per season and mode, not per user.                                                                                                     | Moved to `leaderboard_entries`.                                                                                                 |
| `Leaderboard(season, user_id, score)`         | Mixes the leaderboard and its rows; season is repeated in every row; nothing prevents two active seasons.                                        | `seasons` → `leaderboards(season_id, game_mode)` → `leaderboard_entries`. One active season enforced by a partial unique index. |
| `Game.top_player String`, `number_of_players` | A name instead of a FK, a counter that can drift. No record of who played which match.                                                           | `match_results` — append-only log, one row per player per match.                                                                |
| UUID v4 PKs everywhere                        | Random inserts into the B-tree, 16 bytes instead of 8.                                                                                           | `bigint` identity for players. `uuid` only for `match_id`, which the game server generates (idempotency key).                   |
| No PK on `LeaderboardEntry`                   | Duplicates, no point lookup.                                                                                                                     | `PRIMARY KEY (leaderboard_id, player_id)`.                                                                                      |

### 1.2 New schema — [sql/03_schema_after.sql](sql/03_schema_after.sql)

```
players (id PK, username UNIQUE, region, created_at)
seasons (id PK, starts_at, ends_at, is_active)   + UNIQUE INDEX ((true)) WHERE is_active
leaderboards (id PK, season_id FK, game_mode, UNIQUE(season_id, game_mode))
leaderboard_entries (leaderboard_id FK, player_id FK, score, wins, losses, best_score, updated_at,
                     PK(leaderboard_id, player_id))
match_results (match_id, player_id, leaderboard_id, score_delta, is_win, placement,
               duration_ms, finished_at,  PK(match_id, player_id, finished_at))
               PARTITION BY RANGE (finished_at)  -- monthly + DEFAULT
```

`match_results` is the event log (insert-only, keeps growing). `leaderboard_entries` is the current
state (one row per player per leaderboard, updated after every match) and can be rebuilt from the log.

In the overall architecture Redis serves real-time rank and top-N. Postgres is the source of truth and
serves profiles, match history, top-N when the cache is cold, rebuilding Redis, and the season-end job.
Kafka consumers write to it.

## 2. Queries and indexes

| #   | API / job                       | Query                                                                  | Index (AFTER)                                  |
| --- | ------------------------------- | ---------------------------------------------------------------------- | ---------------------------------------------- |
| Q1  | `GET /leaderboards/{id}/top`    | `WHERE leaderboard_id=? ORDER BY score DESC, player_id DESC LIMIT 100` | `(leaderboard_id, score DESC, player_id DESC)` |
| Q2  | `GET /leaderboards/{id}/{user}` | `WHERE leaderboard_id=? AND player_id=?`                               | PK                                             |
| Q3  | rank (Redis fallback)           | `1 + COUNT(*) WHERE (score, player_id) > (s, p)`                       | same, index-only                               |
| Q4  | `.../neighbors?radius=5`        | 5 above + 5 below `(s, p)`                                             | same                                           |
| Q5  | `GET /players/{id}/matches`     | `WHERE player_id=? ORDER BY finished_at DESC LIMIT 20`                 | `(player_id, finished_at DESC)` per partition  |
| Q6  | daily stats                     | `WHERE finished_at BETWEEN ...`                                        | partition pruning                              |
| Q7  | season rewards                  | top-1000 with `rank()`                                                 | `(leaderboard_id, score DESC, player_id DESC)` |
| W   | worker                          | 2 INSERTs into `match_results` + 2 UPSERTs into `leaderboard_entries`  | PKs                                            |

Why `(leaderboard_id, score DESC, player_id DESC)`:

- `leaderboard_id` is compared with `=`, so it goes first; the rows of one leaderboard are then a
  contiguous range already sorted by score, and `LIMIT 100` reads 100 entries without a Sort.
- `player_id` breaks ties. Many players share a score (~1019 is the median), and without a tie-breaker
  pagination and rank are not deterministic.
- Both columns are DESC, so "players above me" is the row comparison `(score, player_id) > (s, p)`,
  which Postgres turns into a single index range. With mixed directions it would need an `OR`.
- Q3/Q4 only need `score` and `player_id`, so they run as index-only scans (`Heap Fetches: 0` after VACUUM).

## 3. EXPLAIN ANALYZE

Full plans: [explain_before.txt](results/explain_before.txt), [explain_after.txt](results/explain_after.txt).
Player `123456` (rank 45 067 of 956 084 in leaderboard 5).

| Query                     |     BEFORE |    AFTER | Plan change                                                                                      |
| ------------------------- | ---------: | -------: | ------------------------------------------------------------------------------------------------ |
| Q1 top-100                |   630.4 ms | 0.159 ms | Bitmap scan of 956k rows + external merge sort (11 MB, `work_mem` 4 MB) → Index Scan of 100 rows |
| Q1b `OFFSET 100000`       |   600.1 ms |  16.1 ms | still reads and discards 100k index entries                                                      |
| Q1c same page, keyset     |   333.4 ms | 0.037 ms | `WHERE (score, player_id) < (last_score, last_id)` — cost does not depend on page number         |
| Q2 player stats           |   0.026 ms | 0.013 ms | PK in both                                                                                       |
| Q3 rank                   |   222.4 ms |  13.2 ms | index-only scan of 45k entries; still O(rank), see 3.2                                           |
| Q4a neighbours, join form |   270.4 ms | 263.8 ms | index not used as a range, see 3.1                                                               |
| Q4 neighbours, rewritten  |   577.1 ms | 0.047 ms | two index-only scans with `Index Cond: ROW(...) > ROW($0, ...)`                                  |
| Q5 history, last 20       |   889.6 ms | 0.081 ms | Seq Scan of 20M rows → Merge Append of per-partition index scans                                 |
| Q5b history, last 30 days |   553.1 ms | 0.045 ms | + pruning: only Oct, Nov and empty future partitions                                             |
| Q6 7 days of stats        | 1 622.8 ms | 353.0 ms | full scan → one partition (3M rows)                                                              |
| Q7 top-1000 + `rank()`    |   651.7 ms | 0.487 ms | WindowAgg over an ordered index scan, no Sort                                                    |

### 3.1 Neighbours: same index, different plan

The first version took my score from a joined subquery:
`FROM leaderboard_entries e, (SELECT score ... WHERE player_id = 123456) me WHERE (e.score, e.player_id) > (me.score, 123456)`.
The planner put `me` on the inner side of a Nested Loop, so `me.score` was unknown while scanning `e`:
the plan has `Index Cond: (leaderboard_id = 5)` plus a `Join Filter` that removes 911 018 rows.

With a scalar subquery, `(e.score, e.player_id) > ((SELECT score ...), 123456)`, the subquery becomes
an InitPlan. It runs once before the scan and its result is a parameter, so it goes into `Index Cond`.

### 3.2 Rank is O(rank) in a B-tree

B-tree pages do not store subtree counts, so counting the players above someone visits each of them
([bench/rank_scaling.sh](bench/rank_scaling.sh)):

| rank              |  100 | 1 000 | 10 000 | 100 000 | 300 000 | 600 000 | 900 000 |
| ----------------- | ---: | ----: | -----: | ------: | ------: | ------: | ------: |
| ms (parallel off) | 0.08 |  0.24 |    1.6 |    16.0 |    47.9 |    97.0 |   136.7 |
| buffers           |   25 |   326 |  3 663 |  37 437 | 112 936 | 226 079 | 340 026 |

![rank scaling](results/charts/rank_scaling.png)

A Redis sorted set is a skip list that stores the span of each link, so `ZREVRANK` is O(log N). This
is why real-time rank stays in Redis.

### 3.3 Parallel query and short queries

With default settings the rank of a top-100 player took 7.4 ms for 25 buffer reads. The InitPlan value
is unknown at planning time, the planner estimates that a third of the rows match and starts 2 parallel
workers; starting them costs ~7 ms. With `max_parallel_workers_per_gather = 0` it takes 0.083 ms.
For the application role: `ALTER ROLE app SET max_parallel_workers_per_gather = 0;`

## 4. Partitioning `match_results`

[sql/05_isolate_partitioning.sql](sql/05_isolate_partitioning.sql) adds the same index to the
unpartitioned table to separate the effect of partitioning from the effect of the index
([output](results/partitioning_isolation.txt)).

| Test                                  |                               1 table + same index |                     8 monthly partitions |
| ------------------------------------- | -------------------------------------------------: | ---------------------------------------: |
| Q5 history, no time filter            |                      **0.022 ms** (planning 0.034) |                0.088 ms (planning 0.575) |
| Q6 one week of stats                  | 1 609 ms (BRIN does not help: correlation −0.0002) |                               **426 ms** |
| `(player_id, finished_at)` index size |                                             602 MB |                             602 MB total |
| Remove June (3.3M rows)               |                  `DELETE`: 10 164 ms, 1 637 MB WAL | `DETACH` + `DROP`: **≈21 ms, 96 kB WAL** |

- Retention is the main gain. `DELETE` marks every row dead, writes WAL for each (which also goes to
  the replica) and leaves work for VACUUM on the table and its indexes. Dropping a partition is a
  catalog change and a file unlink.
- Pruning helps only queries that filter on `finished_at` (Q5b, Q6). In real data rows arrive in time
  order, so a BRIN index on a single table would also work for Q6; in the generated data the order is
  random.
- Queries without the partition key get slower (Q5: 0.022 → 0.088 ms): every partition's index is probed.
- Inserts only touch the current month's partition, so only its indexes (~100 MB) need to stay in cache.
- A PK on a partitioned table must include the partition key, hence `(match_id, player_id, finished_at)`.
  `finished_at` is set once by the game server, so a retried event still has the same key.

## 5. Mixed workload

8 clients: top100 15%, player 35%, rank 10%, neighbours 10%, history 20%, write 10%.
[summary.md](results/bench/summary.md)

| Query      | BEFORE p50 / p95 / p99, ms | AFTER              | AFTER, rank from Redis |
| ---------- | -------------------------- | ------------------ | ---------------------- |
| top100     | 4 065 / 8 293 / 12 364     | 0.35 / 12.7 / 25.1 | 0.68 / 1.79 / 2.52     |
| player     | 12.0 / 41.2 / 56.2         | 0.31 / 16.3 / 26.0 | 0.53 / 1.65 / 2.30     |
| rank       | 1 872 / 6 740 / 11 105     | 325 / 726 / 817    | —                      |
| neighbours | 4 682 / 5 450 / 5 740      | 0.33 / 16.0 / 28.2 | 0.85 / 2.37 / 3.31     |
| history    | 5 551 / 15 407 / 15 724    | 17.5 / 63.8 / 93.3 | 2.71 / 7.62 / 10.8     |
| write      | 40.0 / 72.5 / 97.2         | 12.4 / 45.2 / 62.0 | 4.75 / 7.60 / 10.8     |
| **TPS**    | **2.6**                    | **184**            | **4 456**              |

![p95 before/after](results/charts/p95_before_after.png)

- BEFORE: every read is a full scan and sort of ~1M rows, and 8 clients queue behind each other.
- AFTER: p50 is 0.3 ms, but p95 is 12–16 ms. The rank query averages ~70 ms (random players, O(rank)),
  and cheap queries wait behind it for the CPU. Without the rank query (third column) p95 of cheap
  queries drops to ~1.7 ms and TPS grows 24×.
- Writes are faster in the mix only because they wait less behind reads; alone they are slower (section 8).

## 6. Connection pooling

`r_player` (PK lookup), AFTER schema, 30 s per case.

| Case                                             |                                      TPS |      p50 |      p95 |  p99, ms |
| ------------------------------------------------ | ---------------------------------------: | -------: | -------: | -------: |
| B1 direct, new connection per request (`-C`)     |                                      241 |     54.9 |      123 |      136 |
| B3 PgBouncer, new client connection per request  |                                    6 205 |     2.59 |     5.08 |     6.82 |
| B2 direct, 32 persistent connections             |                                   17 233 |     1.74 |     3.07 |     4.69 |
| B4 PgBouncer, 32 clients → 8 server connections  |                               **23 541** | **1.34** | **1.79** | **2.47** |
| B5 direct, 300 clients                           | `FATAL: sorry, too many clients already` |          |          |          |
| B6 PgBouncer, 300 clients → 8 server connections |                                   33 388 |     8.65 |     11.3 |     13.9 |

![pooling](results/charts/pooling.png)

- B1 → B3: every Postgres connection is a forked process with authentication, cache warm-up and
  re-preparing statements. A PgBouncer client connection is cheap, and the server connections already exist.
- B2 → B4: 32 active backends on one core means context switches and lock contention. With 8 server
  connections the rest of the clients wait inside PgBouncer, and throughput goes up by 37%.
- B5/B6: `max_connections = 100` is a hard limit. Through PgBouncer 300 clients work; p99 grows because
  they queue for 8 connections.
- Transaction mode does not keep session state between transactions: `SET` (use `SET LOCAL`), session
  advisory locks, `LISTEN`, temp tables. Prepared statements work since PgBouncer 1.21
  (`max_prepared_statements = 200`).

## 7. Read replica

Writers (8 clients) always on the primary; readers (8 clients: top100, player, neighbours, history)
on the primary or on the replica, at the same time, 60 s.

| Readers on | Writer TPS | Writer p50 / p95 / p99 | Reader TPS | Reader p95 / p99 (top100 · player · neighbours · history) |
| ---------- | ---------: | ---------------------- | ---------: | --------------------------------------------------------- |
| primary    |        971 | 7.79 / 12.1 / 18.2     |      3 124 | 3.46/5.05 · 3.27/4.67 · 3.88/5.57 · 13.1/19.5             |
| replica    |  **2 470** | **2.50 / 6.95 / 12.2** |      3 262 | 3.11/4.90 · 2.92/5.05 · 3.48/5.80 · 16.7/27.8             |

Replication lag (`pg_stat_replication.replay_lag`, sampled every 0.5 s during the replica run):
p50 5.7 ms, p95 82 ms, max 219 ms (up to 4.9 MB of WAL not replayed).

- Moving reads away frees the primary's CPU for writes: write TPS ×2.5. A replica replays every write,
  so it adds read capacity only.
- Reads did not get faster, and history got slower: on the replica they share CPU 1 with WAL replay,
  which now applies 2.5× more writes.
- Reads from the replica can be stale by up to 219 ms. That is fine for leaderboard views, but a player
  must see their own score right after a match: read their own profile from the primary for a few
  seconds after a write, or compare `pg_last_wal_replay_lsn()` with the LSN of the write.
  PgBouncer routes `lb` to the primary and `lb_ro` to the replica.
- `hot_standby_feedback = on` keeps VACUUM on the primary from cancelling long queries on the replica.

## 8. Cost of the indexes on writes

Worker transaction only, 8 clients, 30 s, 3 alternating runs (an earlier single run was an outlier,
kept in `results/bench/D0_*`).

| Run        | BEFORE TPS | BEFORE p50/p95/p99 |        AFTER TPS | AFTER p50/p95/p99  |
| ---------- | ---------: | ------------------ | ---------------: | ------------------ |
| 1          |      2 313 | 2.37 / 4.08 / 20.2 |            1 253 | 3.26 / 16.3 / 52.7 |
| 2          |      1 956 | 2.47 / 5.48 / 37.5 |            1 126 | 3.22 / 22.3 / 99.1 |
| 3          |      2 119 | 2.47 / 4.75 / 40.5 |            1 742 | 2.94 / 11.4 / 39.0 |
| **median** |  **2 119** | 2.47 / 4.75 / 37.5 | **1 253** (−41%) | 3.22 / 16.3 / 52.7 |

WAL per transaction: 11.3 kB → 16.9 kB. HOT updates on `leaderboard_entries`
([hot_updates.txt](results/bench/hot_updates.txt)): 72.4% → 0%.

An UPDATE in Postgres writes a new row version. If no indexed column changed and the page has room,
it is a HOT update and the indexes are not touched. In BEFORE only the PK is indexed, so most updates
are HOT. In AFTER `score` is part of an index and every match changes it, so each update inserts into
both indexes; `match_results` also has two indexes per partition instead of one. More pages are
touched, which means more full-page images in WAL and slower commits.

The write path absorbs this: Kafka buffers events, workers can aggregate a batch into one UPDATE per
player, and the live score is in Redis. `fillfactor` would not help, because the indexed column itself changes.

## 9. Summary

| Change                                         | Gain                                                                                   | Cost                                                             |
| ---------------------------------------------- | -------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| Normalized schema, no stored rank              | no rank UPDATEs per match                                                              | joins (by PK)                                                    |
| `(leaderboard_id, score DESC, player_id DESC)` | top-100 630 → 0.16 ms, top-1000 652 → 0.49 ms                                          | −41% write TPS (no HOT)                                          |
| Keyset pagination                              | deep page 600 → 0.037 ms                                                               | no "jump to page N"                                              |
| Neighbours via scalar subquery                 | 264 → 0.047 ms, same index                                                             | —                                                                |
| No parallel query for the app role             | rank of a top player 7.4 → 0.08 ms                                                     | —                                                                |
| `(player_id, finished_at DESC)`                | history 890 → 0.08 ms                                                                  | extra index per insert                                           |
| Monthly partitions                             | dropping a month 10.2 s → 21 ms, 1.6 GB → 96 kB WAL; week stats 1.6 → 0.35 s           | lookup without time filter 0.022 → 0.088 ms; `finished_at` in PK |
| PgBouncer                                      | ×26 TPS vs connection per request; +37% TPS vs 32 direct connections; 300 clients work | no session state                                                 |
| Read replica                                   | write TPS ×2.5 on the primary                                                          | up to 219 ms lag                                                 |
| Rank in Redis                                  | mixed TPS 184 → 4 456                                                                  | second system to run                                             |
