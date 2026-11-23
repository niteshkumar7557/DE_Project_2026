-- Run after 01_schema.sql in a scratch database. The benchmark table is
-- separate so the Phase 5 workload still uses the Phase 4 schema and indexes.
BEGIN;

CREATE TABLE spotify.streams_partitioned (
  LIKE spotify.streams INCLUDING DEFAULTS INCLUDING CONSTRAINTS,
  PRIMARY KEY (stream_id, started_at),
  FOREIGN KEY (user_id) REFERENCES spotify.users(user_id) ON DELETE RESTRICT,
  FOREIGN KEY (track_id) REFERENCES spotify.tracks(track_id) ON DELETE RESTRICT,
  FOREIGN KEY (playlist_id) REFERENCES spotify.playlists(playlist_id) ON DELETE SET NULL
) PARTITION BY RANGE (started_at);

-- Match the workload's Asia/Kolkata reporting months. Explicit offsets make
-- partition bounds independent of the session time zone.
DO $$
DECLARE
  month_start date := DATE '2025-01-01';
  next_month date;
BEGIN
  WHILE month_start < DATE '2026-08-01' LOOP
    next_month := (month_start + INTERVAL '1 month')::date;
    EXECUTE format(
      'CREATE TABLE spotify.%I PARTITION OF spotify.streams_partitioned
       FOR VALUES FROM (%L) TO (%L)',
      'streams_' || to_char(month_start, 'YYYY_MM'),
      to_char(month_start, 'YYYY-MM-DD') || ' 00:00:00+05:30',
      to_char(next_month, 'YYYY-MM-DD') || ' 00:00:00+05:30'
    );
    month_start := next_month;
  END LOOP;
END
$$;

-- Catch late or future arrivals outside the managed months. Monitor this
-- table and move overlapping rows before attaching a new month.
CREATE TABLE spotify.streams_default PARTITION OF spotify.streams_partitioned DEFAULT;

-- Keep the Phase 4 access paths local to each partition.
CREATE INDEX ON spotify.streams_partitioned (user_id, started_at DESC)
  INCLUDE (track_id, ms_played, platform);
CREATE INDEX ON spotify.streams_partitioned (track_id, started_at);
CREATE INDEX ON spotify.streams_partitioned (started_at, track_id, user_id, ms_played)
  INCLUDE (stream_id, platform);
CREATE INDEX ON spotify.streams_partitioned (playlist_id) WHERE playlist_id IS NOT NULL;
CREATE INDEX ON spotify.streams_partitioned (platform, offline);

COMMIT;
