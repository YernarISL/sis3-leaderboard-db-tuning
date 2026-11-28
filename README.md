# SIS-3: Game Leaderboard — PostgreSQL tuning

Schema and indexes for a leaderboard workload, EXPLAIN ANALYZE before/after, monthly partitioning,
a streaming read replica, PgBouncer, and pgbench benchmarks with p50/p95/p99.

Results and analysis: [REPORT.md](REPORT.md).

## Layout

```
sql/01_schema_before.sql         untuned schema: PKs only, one match table
sql/02_seed.sql                  test data: 1M players, 20M match results
sql/03_schema_after.sql          tuned schema: indexes, partitions, constraints
sql/04_explain.sql               EXPLAIN ANALYZE of every query (-v sch=before|after)
sql/05_isolate_partitioning.sql  partitioning vs the same index on one table
bench/scripts/                   pgbench scripts (API queries + worker transaction)
bench/run_all.sh                 benchmark cases: A mixed, B pooling, C replica, D writes
bench/rank_scaling.sh            rank query cost vs rank
bench/analyze.py                 pgbench logs -> p50/p95/p99
bench/charts.py                  charts (needs matplotlib)
docker/                          postgresql.conf, pgbouncer.ini, replica setup, tools image
docker-compose.yml               primary, replica, pgbouncer, bench
results/                         outputs used in the report
docs/sis1_design.png             SIS-1 design
```

## Running

Needs Docker with ~6 GB RAM and ~10 GB free disk.

```bash
docker compose pull primary replica
docker compose --profile tools build
docker compose up -d primary          # wait until "healthy" in: docker compose ps
docker compose up -d replica
docker compose up -d pgbouncer
docker compose --profile tools run --rm bench bash
```

Inside the bench container:

```bash
export PGHOST=primary PGDATABASE=lb
psql -f sql/01_schema_before.sql
psql -f sql/02_seed.sql                                              # 3-5 min
psql -v sch=before -f sql/04_explain.sql > results/explain_before.txt
psql -f sql/03_schema_after.sql                                      # 3-5 min
psql -v sch=after  -f sql/04_explain.sql > results/explain_after.txt
psql -f sql/05_isolate_partitioning.sql > results/partitioning_isolation.txt
./bench/rank_scaling.sh
OUT=$PWD/results/bench ./bench/run_all.sh                            # ~16 min
```

`SCALE=0.1 ./bench/run_all.sh` runs the benchmarks with shorter durations.

Ports on the host: primary `5432`, replica `5433`, PgBouncer `6432`. User `postgres`, no password, database `lb`.

## Useful queries

```sql
-- on the primary: replica state and lag
SELECT client_addr, state, replay_lag, pg_wal_lsn_diff(sent_lsn, replay_lsn) AS bytes_behind
FROM pg_stat_replication;

-- on the replica
SELECT pg_is_in_recovery(), now() - pg_last_xact_replay_timestamp();

-- partitions and pruning
SELECT inhrelid::regclass FROM pg_inherits WHERE inhparent = 'after.match_results'::regclass;
EXPLAIN SELECT * FROM after.match_results WHERE finished_at >= '2026-11-01';

-- PgBouncer console: psql -h 127.0.0.1 -p 6432 -U postgres pgbouncer
SHOW POOLS;
SHOW STATS;
```
