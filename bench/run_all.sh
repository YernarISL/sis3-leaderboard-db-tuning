#!/usr/bin/env bash
# pgbench benchmarks; per-transaction logs -> p50/p95/p99 (analyze.py)
#   A  mixed API workload, before vs after
#   B  direct vs PgBouncer
#   C  reads on primary vs replica
#   D  write path, before vs after
# Env: PRIMARY_HOST/PORT, REPLICA_HOST/PORT, BOUNCER_HOST/PORT, SCALE (duration multiplier)
set -uo pipefail
cd "$(dirname "$0")"
PH=${PRIMARY_HOST:-127.0.0.1}; PP=${PRIMARY_PORT:-5432}
RH=${REPLICA_HOST:-127.0.0.1}; RP=${REPLICA_PORT:-5433}
BH=${BOUNCER_HOST:-127.0.0.1}; BP=${BOUNCER_PORT:-6432}
OUT=${OUT:-../results/bench}; SCALE=${SCALE:-1}
export PGUSER=${PGUSER:-postgres}
mkdir -p "$OUT"
NOPAR="-c max_parallel_workers_per_gather=0"

dur() { python3 -c "print(max(5,int($1*$SCALE)))"; }

hostport() { case $1 in primary) echo "$PH $PP";; replica) echo "$RH $RP";; bouncer) echo "$BH $BP";; esac; }

# run_case NAME "description" TARGET DB SCHEMA CLIENTS SECONDS "PGOPTIONS" "extra pgbench flags" script[@weight]...
run_case() {
  local name=$1 desc=$2 target=$3 db=$4 sch=$5 clients=$6 secs=$(dur $7) opts=$8 extra=$9; shift 9
  local hp=($(hostport $target)); local host=${hp[0]} port=${hp[1]}
  local d="$OUT/$name"; rm -rf "$d"; mkdir -p "$d/sql"
  local args=() names=()
  for s in "$@"; do
    local f=${s%@*} w=""; [[ $s == *@* ]] && w="@${s#*@}"
    sed "s/SCH\./$sch./g" scripts/$f.sql > "$d/sql/$f.sql"
    args+=(-f "$d/sql/$f.sql$w"); names+=("$f")
  done
  psql -h $PH -p $PP -d lb -qc "CHECKPOINT" >/dev/null
  printf 'desc=%s\ntarget=%s:%s\ndb=%s\nschema=%s\nclients=%s\nduration=%s\npgoptions=%s\nextra=%s\nscripts=%s\n' \
    "$desc" "$host" "$port" "$db" "$sch" "$clients" "$secs" "$opts" "$extra" "$(IFS=,; echo "${names[*]}")" > "$d/meta.txt"
  echo ">>> $name: $desc ($clients clients, ${secs}s)"
  PGOPTIONS="$opts" pgbench -h $host -p $port -n -M prepared -c $clients -j 2 -T $secs \
     --log --log-prefix="$d/log" $extra "${args[@]}" "$db" > "$d/pgbench.out" 2>&1
  grep -E "tps|failed|number of transactions actually|FATAL|error" "$d/pgbench.out" | head -5
}

sample_lag() {   # replay lag on the primary every 0.5 s
  echo "ts,replay_lag_ms,lag_bytes" > "$1"
  while true; do
    psql -h $PH -p $PP -d lb -Atc "SELECT extract(epoch from now()), coalesce(extract(epoch from replay_lag)*1000,0), pg_wal_lsn_diff(sent_lsn, replay_lsn) FROM pg_stat_replication" \
      | tr '|' ',' >> "$1"; sleep 0.5
  done
}

R_MIX="r_top100@15 r_player@35 r_rank@10 r_neighbors@10 r_history@20 w_match@10"

# A: mixed workload
run_case A1_mixed_before "BEFORE: only PKs, 1 big table"           primary lb before 8 90 ""      "" $R_MIX
run_case A2_mixed_after  "AFTER: indexes, keyset, partitions, no parallel for OLTP" primary lb after 8 60 "$NOPAR" "" $R_MIX

run_case A3_mixed_after_no_rank "AFTER, rank served by Redis (no COUNT rank query in Postgres)" primary lb after 8 60 "$NOPAR" "" \
         r_top100@15 r_player@35 r_neighbors@10 r_history@20 w_match@10

# B: connection pooling (PK lookup)
run_case B1_direct_newconn    "direct, NEW connection per request (-C)"   primary lb after 32 30 "$NOPAR" "-C" r_player
run_case B2_direct_persistent "direct, persistent connections"            primary lb after 32 30 "$NOPAR" ""   r_player
run_case B3_bouncer_newconn   "PgBouncer, new client conn per request"    bouncer lb after 32 30 ""      "-C" r_player
run_case B4_bouncer_persistent "PgBouncer, persistent client conns"       bouncer lb after 32 30 ""      ""   r_player
run_case B5_direct_300        "direct, 300 clients (max_connections=100)" primary lb after 300 20 "$NOPAR" "" r_player
run_case B6_bouncer_300       "PgBouncer, 300 clients -> 8 server conns"  bouncer lb after 300 20 ""      ""  r_player

# C: read replica (writers and readers at the same time)
R_READ="r_top100@20 r_player@40 r_neighbors@20 r_history@20"
for mode in primary replica; do
  sample_lag "$OUT/C_lag_$mode.csv" & LAGPID=$!
  run_case C_${mode}_writer "writers on primary (reads on $mode)" primary lb after 8 60 "$NOPAR" "" w_match &
  W=$!
  run_case C_${mode}_reader "readers on $mode (writers on primary)" $mode lb after 8 60 "$NOPAR" "" $R_READ
  wait $W; kill $LAGPID 2>/dev/null; wait $LAGPID 2>/dev/null
done

# D: write path (3 alternating runs)
for i in 1 2 3; do
  run_case D${i}_write_before "write path, BEFORE schema, run $i" primary lb before 8 30 ""      "" w_match
  run_case D${i}_write_after  "write path, AFTER schema, run $i"  primary lb after  8 30 "$NOPAR" "" w_match
done
psql -h $PH -p $PP -d lb -c "SELECT schemaname, n_tup_upd, n_tup_hot_upd,
  round(100.0*n_tup_hot_upd/nullif(n_tup_upd,0),1) AS hot_pct
  FROM pg_stat_user_tables WHERE relname='leaderboard_entries'" | tee "$OUT/hot_updates.txt"

python3 analyze.py "$OUT"
