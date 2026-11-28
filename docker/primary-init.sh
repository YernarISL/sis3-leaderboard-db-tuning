#!/bin/bash
# Runs once on first start of the primary
set -e
psql -v ON_ERROR_STOP=1 -U postgres -c "CREATE ROLE replicator WITH REPLICATION LOGIN"
psql -v ON_ERROR_STOP=1 -U postgres -c "CREATE DATABASE lb"
echo "host replication replicator all trust" >> "$PGDATA/pg_hba.conf"
