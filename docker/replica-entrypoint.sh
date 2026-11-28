#!/bin/bash
# First start: copy the primary with pg_basebackup (-R writes standby.signal and primary_conninfo).
set -e
if [ ! -s "$PGDATA/PG_VERSION" ]; then
  until pg_isready -h primary -p 5432 -U postgres; do sleep 1; done
  pg_basebackup -h primary -p 5432 -U replicator -D "$PGDATA" -R -X stream -C -S replica1
  chmod 700 "$PGDATA"
fi
exec postgres -c config_file=/etc/postgresql/postgresql.conf -c hba_file=$PGDATA/pg_hba.conf
