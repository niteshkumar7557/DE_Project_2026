# Phase 5 scalability report

Team T0048 · 23 November 2026 · PostgreSQL 18.6 (Postgres.app) · MacBook Pro M4, 16 GiB RAM · Asia/Kolkata

## Dataset and method

The faculty release contains 5,000,000 streams spanning January 2025 through June 2026. The archive's SHA-256 matched the release digest, `04159f37b0276fdf5d63c2781f90f8d339be1ad0f1ad6bbafb9c0caa11b02dbd`. [Official Phase 5 dataset](https://github.com/edusatyaki/DBMS-Spotify-Music-Streaming/releases/tag/large-data)

All ten CSVs loaded with the Phase 2 constraints enabled. PostgreSQL reported 60,000 artists, 240,000 albums, 1,360,381 tracks, 1,554,720 track–artist links, 600,000 users, 200,000 playlists, 2,400,008 playlist tracks, 5,000,000 streams, 1,171,457 likes, and 1,399,801 follows.

Run from the repository root with PostgreSQL running and `large_data.zip` in the current directory. Use a fresh database for each complete benchmark so it starts with the same data and index state.

```sh
unzip -q large_data.zip
load_sql=$(mktemp)
sed 's|seed_data/|large_data/|g' sql/02_load_data.sql > "$load_sql"
export PGOPTIONS='-c timezone=Asia/Kolkata'
createdb spotify_phase5_large
psql -X -v ON_ERROR_STOP=1 -d spotify_phase5_large \
  -f sql/01_schema.sql -f "$load_sql" -f sql/05_indexes.sql
./benchmarks/run_benchmark.sh spotify_phase5_large large 3 sql/06_optimized_queries.sql
```

The final run used the full optimized workload after the R22 rewrite and followed the initial run on the same loaded database. The benchmark records the mean of three `EXPLAIN (ANALYZE, BUFFERS)` execution times. Each W01–W05 execution rolls back. The seed values come from the [Phase 4 summary](../benchmarks/results/optimized/summary.csv) and the large values come from the [Phase 5 summary and raw plans](../benchmarks/results/large/). PostgreSQL execution time excludes client round trips and SQL planning time. R23 retains `OFFSET 200000 LIMIT 25` because the workload requests a specific page number. For a future next-page API, use a deterministic `(started_at, stream_id)` cursor from the last displayed row. Jumping directly to page 8,001 would still require finding the cursor row at offset 199,999 or maintaining page anchors.

## Results and growth

| Query | Optimized on seed (ms) | Optimized on large (ms) | Growth | Target (ms) | Result |
|---|---:|---:|---:|---:|---|
| R01 | 0.807 | 1.228 | 1.52× | <250 | Met |
| R02 | 0.193 | 0.102 | 0.53× | <5 | Met |
| R03 | 5.826 | 34.271 | 5.88× | <250 | Met |
| R04 | 0.087 | 0.162 | 1.86× | <5 | Met |
| R05 | 0.150 | 0.671 | 4.47× | <5 | Met |
| R06 | 0.043 | 0.059 | 1.37× | <5 | Met |
| R07 | 8.775 | 95.708 | 10.91× | <5,000 | Met |
| R08 | 0.821 | 2.663 | 3.24× | <250 | Met |
| R09 | 0.091 | 0.411 | 4.52× | <250 | Met |
| R10 | 3.235 | 81.316 | 25.14× | <5,000 | Met |
| R11 | 0.084 | 0.482 | 5.74× | <5 | Met |
| R12 | 6.595 | 24.803 | 3.76× | <5,000 | Met |
| R13 | 3.273 | 46.909 | 14.33× | <250 | Met |
| R14 | 7.845 | 91.435 | 11.66× | <5,000 | Met |
| R15 | 0.654 | 16.673 | 25.49× | <250 | Met |
| R16 | 9.827 | 120.592 | 12.27× | <5,000 | Met |
| R17 | 3.083 | 81.469 | 26.43× | <5,000 | Met |
| R18 | 14.670 | 137.569 | 9.38× | <5,000 | Met |
| R19 | 31.772 | 995.238 | 31.32× | <5,000 | Met |
| R20 | 61.249 | 1782.170 | 29.10× | <5,000 | Met |
| R21 | 0.036 | 0.037 | 1.03× | <5 | Met |
| R22 | 23.381 | 141.357 | 6.05× | <250 | Met after parallel rewrite |
| R23 | 19.668 | 12.611 | 0.64× | <5,000 | Met |
| R24 | 11.511 | 103.067 | 8.95× | <5,000 | Met |
| R25 | 1.968 | 27.662 | 14.06× | <250 | Met |
| W01 | 0.775 | 0.936 | 1.21× | <5 | Met |
| W02 | 0.642 | 0.857 | 1.33× | <5 | Met |
| W03 | 1.269 | 0.840 | 0.66× | <5 | Met |
| W04 | 31.416 | 977.088 | 31.10× | <3,000 | Met |
| W05 | 0.160 | 0.174 | 1.09× | <250 | Met |
| **Sum** | **249.906** | **4778.560** | **19.12×** | | |

The seed total is the sum of the 30 verified averages in the Phase 4 CSV. The Phase 4 report headline gives a different total.

### Growth by query shape

- **Roughly stable elapsed time.** R01, R02, R04–R06, R08, R09, R11, R12, R21, R23, W01–W03 and W05 stayed under 28 ms. Ratios for sub-millisecond lookups are sensitive to first-run I/O. The main access paths are targeted index probes, a fixed LIMIT, or a small write. R23 scanned 200,025 ordered index entries in both datasets because its page number is fixed.
- **Increased with rows processed.** R03, R07, R13, R14, R16, R18, R22, R24 and R25 grew 5.88×–14.33×. They process larger sets of title matches, date-window rows, dimension rows or index entries. Growth below 20× reflects differences in plan shape, parallel execution, caching and selectivity. R22's ratio includes the Phase 5 fix.
- **Grew more than 20×.** R10's sort of 274,725 June rows spilled about 5.4 MiB to disk. R17's free-user hash needed two batches. R19 performed 132,871 stream-index probes in each run to cover verified artists' tracks. R20 joined all 5 million streams to 600,000 users, and the user hash ran in four batches with temporary I/O. W04 sorted about 1.59 million joined rows with a 23,064 KiB disk spill in run 1 and updated all 60,000 artists. R15 averaged 16.673 ms, with a 44.453 ms first run followed by two runs below 3 ms. Its first run included 606 per-follower index probes. These six queries met their targets.

### Target miss and fix

The initial R22 average was **250.162 ms** against a strict target below 250 ms. A serial `GroupAggregate` processed 2,400,008 entries from an index-only scan and discarded 2,328,008 singleton groups. The index scan recorded zero heap fetches. [Initial R22 plans](../benchmarks/results/large/before/R22.txt)

Four disjoint playlist ID ranges let PostgreSQL run separate `GroupAggregate` index scans under `Parallel Append`. Each range contains about 600,000 entries in the faculty data. `Gather Merge` combines the results in the original sort order with two workers plus the leader. The three-run mean fell to **141.357 ms**, a **43.49%** reduction. The ranges cover the full integer domain and every duplicate group belongs to exactly one range. Recheck range balance and available workers as data and concurrent load grow. [Final R22 plans](../benchmarks/results/large/R22.txt)

Both forms returned 36,000 duplicate groups on large and 1,800 on seed. Bidirectional `EXCEPT ALL` returned zero differences on each dataset. The original workload and historical Phase 4 results are retained for comparison. [R22 result comparison](../benchmarks/results/large/R22_equivalence.txt)

## Storage

| Dataset | Total database (MiB) | Spotify tables (MiB) | Spotify indexes (MiB) |
|---|---:|---:|---:|
| Seed | 126.04 | 45.05 | 72.82 |
| Large | 2,334.28 | 894.34 | 1,431.76 |

On the large dataset, `streams` used 399.26 MiB for table storage and 825.21 MiB for indexes. At 100× seed volume (25 million streams and 5× the large dataset), a linear projection puts the whole database at **11.40 GiB** before replica copies, WAL, backups, temporary work and free-space headroom. This projection assumes similar row sizes, index density and growth across the tables. [Raw storage measurements](../benchmarks/results/large/storage.txt)

The table column uses `pg_table_size` for the ten Spotify tables, including TOAST and visibility/free-space maps. The index column uses `pg_indexes_size`. Database size from `pg_database_size` also covers system catalogs and other database files. Storage was measured after load and index creation with a separate seed database for comparison. Both measurements use the same PostgreSQL instance.

## Design for 100× seed volume

### Monthly partitions for streams

[Partitioning SQL](../sql/08_partitioning.sql) creates a separate prototype partitioned by monthly ranges on `started_at`. Reporting months start at midnight in Asia/Kolkata. R07 and R10 have a one-month filter. R01, R16, R17 and W04 have a lower time bound. R09 also restricts the time range. Those predicates let PostgreSQL prune partitions entirely outside the range. Reports such as R18 and R20 use all history and still need every month. R04 benefits from keeping the local user/time index, and can still touch multiple partitions because it has no time predicate. [PostgreSQL 18 partitioning and pruning](https://www.postgresql.org/docs/18/ddl-partitioning.html)

A primary key on a PostgreSQL partitioned table must include the partition key, so the prototype uses `PRIMARY KEY (stream_id, started_at)`. The existing schema makes `stream_id` unique across the entire table. Before replacing it in production, preserve that guarantee using an unpartitioned ID registry with `PRIMARY KEY (stream_id)` and write the registry row and stream in the same transaction. Retain registry IDs after archiving so a replay cannot reuse an archived ID. The registry adds a write and consumes storage, so benchmark it under concurrent ingestion before migration. [PostgreSQL 18 partitioned table constraints](https://www.postgresql.org/docs/18/ddl-partitioning.html#DDL-PARTITIONING-DECLARATIVE-LIMITATIONS)

After running `sql/08_partitioning.sql` in the loaded large database, run the pruning check in the Asia/Kolkata session:

```sql
INSERT INTO spotify.streams_partitioned SELECT * FROM spotify.streams;
ANALYZE spotify.streams_partitioned;

EXPLAIN (ANALYZE, BUFFERS)
SELECT started_at::date AS day, platform, count(*) AS streams
FROM spotify.streams_partitioned
WHERE started_at >= TIMESTAMPTZ '2026-06-01 00:00:00+05:30'
  AND started_at < TIMESTAMPTZ '2026-07-01 00:00:00+05:30'
GROUP BY 1, 2
ORDER BY 1, 2;
```

The prototype accepted all 5,000,000 streams, with zero rows in the default partition. The R10 plan scanned only `streams_2026_06`, containing 274,725 rows (5.49% of streams), and pruned the other 19 partitions. Both versions returned 180 day/platform groups and `EXCEPT ALL` found no differences in either direction. The prototype run took 84.111 ms and still spilled the sort to disk. Pruning supports monthly isolation and retention. The indexed Phase 5 R10 averaged 81.316 ms, so this experiment provides no evidence that partitioning makes the current query faster. [Partition load, result check, and EXPLAIN](../benchmarks/results/large/partition_pruning.txt)

### Sharding and aggregation

Keep a single primary until concurrency and write-volume tests establish a need to shard. If ingestion and user history outgrow it, hash streams by `user_id` across four initial shards and keep monthly partitions within each shard. With an even distribution, 25 million streams would average 6.25 million per shard. Measure skew in per-user traffic before choosing the number of shards. W01 and R04 route to one shard, as does R09 for a single user. Track or artist sharding would fan out R04 and R09, and time sharding would concentrate new writes on the current shard.

R01, R07, R08, R10, R16, R18–R20 and R25 need data from all user shards. Replicate versioned artist and track dimensions to each shard. Sum counts or milliseconds and merge maxima, then compute final percentages and top-N rankings centrally. For exact distinct listener counts in R16 and W04, deduplicate `(artist_id, user_id)` within each shard for the full window. Each user belongs to one shard, so those per-artist counts can be summed. R17 can filter and count each user on its own shard, then merge the sorted results. R13 needs global existence across shards, so publish an indexed set of playlist IDs ever played. R12 and R23 need a global chronological merge with `(started_at, stream_id)` as a deterministic sort key. R23's deep offset makes that merge expensive, so use keyset pagination for sequential page navigation.

### Read routing and cache

| Route | Workload and freshness |
|---|---|
| Primary | W01–W05. Route R04 and R06 to the primary following a user's stream or like until the replica has replayed that commit. Apply the same rule to R05 after playlist edits and takedowns. Use the primary or a confirmed up-to-date replica for exact compliance and current rights data in R12 and R21. |
| Read replica with lag monitoring | R01–R11 and R13–R25 can use replicas when their freshness requirements permit. For R04–R06 and R21 apply the primary exceptions above. Use a reporting replica for broad scans such as R18–R20 so they compete less with listener traffic. |
| Cache with version or invalidation | Cache R02 album pages and R03 search briefly, with catalog-change invalidation. Cache public R05 responses only where access checks and edit/takedown invalidation are enforced. Cache R07, R10, R18, R20 and R24 by reporting window and data version. Publish the freshness timestamp with cached analytics, and recompute windows affected by late-arriving streams. |

A hot standby is read-only and can lag the primary. Use the observed replay position to enforce read-after-write behavior. [PostgreSQL 18 hot standby and replay lag](https://www.postgresql.org/docs/18/hot-standby.html)

### Maintenance and retention

Create upcoming partitions before each month begins and investigate any rows in the default partition. For active stream partitions, start with `autovacuum_vacuum_scale_factor = 0.02`, `autovacuum_vacuum_insert_scale_factor = 0.02`, and `autovacuum_analyze_scale_factor = 0.01` as per-partition settings. Review thresholds after measuring insert rate, dead tuples, visibility-map coverage, I/O and vacuum frequency. Run `VACUUM (ANALYZE)` after a bulk load and refresh the partitioned parent's statistics with `ANALYZE` when distributions shift. [PostgreSQL 18 routine vacuuming](https://www.postgresql.org/docs/18/routine-vacuuming.html)

After the late-arrival window closes and retention rules permit, detach old monthly partitions, record row counts and checksums, and verify that archived data can be restored. Preserve history access for compliance and royalty audits and keep lifetime reports consistent with archived data. Refresh daily platform and country/hour aggregates from completed partitions and reprocess dates touched by late events. For rolling active listeners, rebuild the distinct pairs for the window or maintain exact membership with expiry. Adding daily distinct counts would double-count users active on multiple days.

## Conclusion

The optimized workload met **all 30 targets** on the official 20× dataset, including R22 after the rewrite. Its 30-query execution-time sum was **4778.560 ms**, compared with **249.906 ms** on the optimized seed workload. This supports next year's projected row volume for the measured workload. Concurrent writes, replica lag, R22 worker availability, and the memory and I/O demand of R19, R20 and W04 remain the main items to test before a production rollout.
