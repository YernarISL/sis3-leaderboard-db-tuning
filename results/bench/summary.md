
### A1_mixed_before  —  BEFORE: only PKs, 1 big table

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_top100 | 37 | 0.4 | 4065 | 8293 | 12364 | 12364 |
| r_player | 86 | 1.0 | 11.96 | 41.22 | 56.16 | 56.16 |
| r_rank | 20 | 0.2 | 1872 | 6740 | 11105 | 11105 |
| r_neighbors | 22 | 0.2 | 4682 | 5450 | 5740 | 5740 |
| r_history | 52 | 0.6 | 5551 | 15407 | 15724 | 15724 |
| w_match | 25 | 0.3 | 39.99 | 72.54 | 97.19 | 97.19 |

### A2_mixed_after  —  AFTER: indexes, keyset, partitions, no parallel for OLTP

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_top100 | 1587 | 26.4 | 0.35 | 12.71 | 25.14 | 36.44 |
| r_player | 3949 | 65.8 | 0.31 | 16.28 | 25.95 | 60.00 |
| r_rank | 1159 | 19.3 | 325 | 726 | 817 | 856 |
| r_neighbors | 1155 | 19.2 | 0.33 | 15.96 | 28.15 | 48.20 |
| r_history | 2181 | 36.4 | 17.46 | 63.82 | 93.25 | 150 |
| w_match | 1086 | 18.1 | 12.43 | 45.22 | 61.96 | 91.85 |

### A3_mixed_after_no_rank  —  AFTER, rank served by Redis (no COUNT rank query in Postgres)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_top100 | 44571 | 742.9 | 0.68 | 1.79 | 2.52 | 26.03 |
| r_player | 103852 | 1730.9 | 0.53 | 1.65 | 2.30 | 28.46 |
| r_neighbors | 29736 | 495.6 | 0.85 | 2.37 | 3.31 | 132 |
| r_history | 59420 | 990.3 | 2.71 | 7.62 | 10.76 | 134 |
| w_match | 29853 | 497.6 | 4.75 | 7.60 | 10.77 | 140 |

### B1_direct_newconn  —  direct, NEW connection per request (-C)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_player | 7231 | 241.0 | 54.93 | 123 | 136 | 310 |

### B2_direct_persistent  —  direct, persistent connections

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_player | 516992 | 17233.1 | 1.74 | 3.07 | 4.69 | 81.33 |

### B3_bouncer_newconn  —  PgBouncer, new client conn per request

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_player | 186146 | 6204.9 | 2.59 | 5.08 | 6.82 | 20.73 |

### B4_bouncer_persistent  —  PgBouncer, persistent client conns

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_player | 706219 | 23540.6 | 1.34 | 1.79 | 2.47 | 13.00 |

### B5_direct_300  —  direct, 300 clients (max_connections=100)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_player | 0 | 0.0 | - | - | - | - |

### B6_bouncer_300  —  PgBouncer, 300 clients -> 8 server conns

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_player | 667756 | 33387.8 | 8.65 | 11.25 | 13.86 | 45.56 |

### C_primary_reader  —  readers on primary (writers on primary)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_top100 | 37414 | 623.6 | 1.17 | 3.46 | 5.05 | 17.99 |
| r_player | 75193 | 1253.2 | 1.04 | 3.27 | 4.67 | 280 |
| r_neighbors | 37426 | 623.8 | 1.21 | 3.88 | 5.57 | 139 |
| r_history | 37370 | 622.8 | 6.52 | 13.06 | 19.45 | 293 |

### C_primary_writer  —  writers on primary (reads on primary)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 58272 | 971.2 | 7.79 | 12.08 | 18.23 | 290 |

### C_replica_reader  —  readers on replica (writers on primary)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| r_top100 | 39100 | 651.7 | 1.00 | 3.11 | 4.90 | 28.54 |
| r_player | 78255 | 1304.2 | 0.84 | 2.92 | 5.05 | 124 |
| r_neighbors | 39205 | 653.4 | 1.06 | 3.48 | 5.80 | 302 |
| r_history | 39186 | 653.1 | 5.88 | 16.69 | 27.82 | 434 |

### C_replica_writer  —  writers on primary (reads on replica)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 148221 | 2470.3 | 2.50 | 6.95 | 12.23 | 413 |

### D0_write_after_single  —  write path, AFTER schema (first single run, discarded: see report)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 24258 | 808.6 | 3.79 | 23.91 | 191 | 539 |

### D0_write_before_single  —  write path, BEFORE schema (first single run, discarded: see report)

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 78079 | 2602.6 | 2.54 | 5.41 | 13.54 | 248 |

### D1_write_after  —  write path, AFTER schema, run 1

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 37591 | 1253.0 | 3.26 | 16.30 | 52.72 | 508 |

### D1_write_before  —  write path, BEFORE schema, run 1

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 69378 | 2312.6 | 2.37 | 4.08 | 20.24 | 405 |

### D2_write_after  —  write path, AFTER schema, run 2

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 33768 | 1125.6 | 3.22 | 22.27 | 99.13 | 253 |

### D2_write_before  —  write path, BEFORE schema, run 2

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 58683 | 1956.1 | 2.47 | 5.48 | 37.49 | 295 |

### D3_write_after  —  write path, AFTER schema, run 3

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 52265 | 1742.2 | 2.94 | 11.35 | 38.95 | 172 |

### D3_write_before  —  write path, BEFORE schema, run 3

| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |
|---|---:|---:|---:|---:|---:|---:|
| w_match | 63569 | 2119.0 | 2.47 | 4.75 | 40.46 | 251 |
