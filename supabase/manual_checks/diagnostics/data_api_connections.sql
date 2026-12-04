-- The sessions the Data API (PostgREST) holds on the database: how many, how
-- old, and whether any of them is ever used a second time.
--
-- Run read-only through the guarded wrapper, several times a few seconds
-- apart (one reading is a photo; the answer is in how the list changes):
--   bash scripts/db/query.sh production --file supabase/manual_checks/diagnostics/data_api_connections.sql
--
-- Why this exists (2026-12-04): a read that takes 0.1 ms inside the database
-- took 374 ms at the API gateway, and no query plan showed why. The pool of
-- the Data API was 20 connections with 30 seconds of idle life, and the
-- traffic (0.6 requests a second) did not reach each one in time: in 75
-- seconds there were 42 different sessions, 33 of them used only when they
-- were opened. A session that is new reads the catalog again for whatever it
-- runs. The settings and how to change them: scripts/db/data_api_pool.sh.
--
-- How to read it:
--   §1  `abiertas` stays at the size of the pool while `mas_vieja_s` never
--       passes a minute or two and `usadas_una_vez` is nearly all of them:
--       the pool is being rebuilt all the time. A healthy pool shows sessions
--       of many minutes whose `ociosa_s` keeps going back to zero.
--   §2  Who else holds sessions. Each one has its own catalog cache.

-- §1 The sessions of the Data API (the one that listens for reloads is the
--    oldest and is always idle: it is left out).
select to_char(now() at time zone 'America/Santiago', 'HH24:MI:SS') as hora,
       count(*) as abiertas,
       count(*) filter (where a.state = 'active') as activas,
       min(round(extract(epoch from (now() - a.backend_start)))) as mas_nueva_s,
       max(round(extract(epoch from (now() - a.backend_start)))) as mas_vieja_s,
       count(*) filter (where a.state_change - a.backend_start < interval '3 seconds') as usadas_una_vez,
       max(round(extract(epoch from (now() - a.state_change)))) as max_ociosa_s
  from pg_stat_activity a
 where a.usename = 'authenticator'
   and a.backend_start > (select min(b.backend_start) from pg_stat_activity b where b.usename = 'authenticator');

-- §2 Every session by who holds it.
select coalesce(a.usename::text, a.backend_type) as quien,
       left(coalesce(nullif(a.application_name, ''), '-'), 30) as programa,
       count(*) as sesiones,
       count(*) filter (where a.state = 'active') as activas,
       round(min(extract(epoch from (now() - a.backend_start)) / 60)) as min_mas_nueva,
       round(max(extract(epoch from (now() - a.backend_start)) / 60)) as min_mas_vieja
  from pg_stat_activity a
 group by 1, 2
 order by sesiones desc, 1;
