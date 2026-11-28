# PgBouncer, psql/pgbench and python3 (services "pgbouncer" and "bench")
FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      pgbouncer postgresql-16 postgresql-client-16 python3 python3-matplotlib ca-certificates \
 && rm -rf /var/lib/apt/lists/*
ENV PATH=/usr/lib/postgresql/16/bin:$PATH
