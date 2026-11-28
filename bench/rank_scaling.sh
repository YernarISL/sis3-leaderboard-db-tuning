#!/usr/bin/env bash
# Rank query time for players at different ranks (median of 5 runs, parallel on and off).
set -euo pipefail
cd "$(dirname "$0")/.."
OUTF=results/rank_scaling.csv
echo "rank,player_id,ms_parallel_default,ms_parallel_off,buffers" > $OUTF
for r in 100 1000 10000 100000 300000 600000 900000; do
  pid=$(psql -Atc "SELECT player_id FROM (SELECT player_id, row_number() OVER (ORDER BY score DESC, player_id DESC) r
                   FROM after.leaderboard_entries WHERE leaderboard_id=5) t WHERE r=$r")
  q="EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT 1 + count(*) FROM after.leaderboard_entries e
     WHERE e.leaderboard_id = 5 AND (e.score, e.player_id) >
       ((SELECT score FROM after.leaderboard_entries WHERE leaderboard_id=5 AND player_id=$pid), $pid)"
  med() { for i in 1 2 3 4 5; do PGOPTIONS="$1" psql -Atc "$q" | python3 -c "import json,sys; j=json.load(sys.stdin)[0]; p=j['Plan']; print(j['Execution Time'], p['Shared Hit Blocks']+p['Shared Read Blocks'])"; done | sort -n | sed -n 3p; }
  a=$(med ""); b=$(med "-c max_parallel_workers_per_gather=0")
  echo "$r,$pid,${a% *},${b% *},${b#* }" >> $OUTF
done
cat $OUTF
