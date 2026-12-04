-- What the ERP app asks the database for, most frequent first, split by
-- where the request entered (SCL is the shop; another entry point is a
-- device away from it).
--
-- A burst is easier to see than an average: on 2026-12-04 one save of a
-- workshop job was 163 requests in ten seconds from the computer that saved
-- it, and the screens that were only watching read the same job 42 times.
-- Read the top rows as «what repeats», then look at one device's seconds
-- with `timestamp`, `request.method` and `request.path`.
--
--   just db-logs --since 6h --file scripts/db/log_queries/erp_requests_ranked.sql

SELECT toString(log_attributes['request.method']) AS metodo,
       replaceRegexpOne(toString(log_attributes['request.path']), '^/rest/v1/', '') AS pedido,
       countIf(toString(log_attributes['request.cf.colo']) = 'SCL') AS del_taller,
       countIf(toString(log_attributes['request.cf.colo']) != 'SCL') AS de_otra_entrada,
       count() AS total,
       round(100 * count() / sum(count()) OVER (), 1) AS pct
  FROM logs
 WHERE source = 'edge_logs'
   AND toString(log_attributes['request.path']) LIKE '/rest/v1/%'
   AND toString(log_attributes['request.headers.x_client_info']) LIKE 'supabase-flutter%'
 GROUP BY metodo, pedido
 ORDER BY total DESC
 LIMIT 40
