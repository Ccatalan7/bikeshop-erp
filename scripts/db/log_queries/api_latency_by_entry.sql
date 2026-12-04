-- The same request, by where it entered the network.
--
-- `response.origin_time` runs from the Cloudflare entry point the request
-- came in through (`request.cf.colo`) until the origin answers, so it
-- includes the trip from that entry point to the database's region. Two
-- routes cannot be compared without knowing who asks from where: on
-- 2026-12-04 a read of `messages` took 19 ms entering next to the database
-- (GRU: functions and the store's server), 84 ms from the shop in Chile (SCL)
-- and 211 ms from a computer far from the region. The first reading of those
-- numbers, all mixed, was «the API is slow»; it was distance.
--
--   just db-logs --since 3h --file scripts/db/log_queries/api_latency_by_entry.sql
--
-- `equipos` counts distinct addresses without printing them.

SELECT replaceRegexpOne(toString(log_attributes['request.path']), '^/rest/v1/', '') AS pedido,
       toString(log_attributes['request.cf.colo']) AS entrada,
       uniqExact(toString(log_attributes['request.headers.cf_connecting_ip'])) AS equipos,
       count() AS veces,
       round(quantile(0.5)(toInt32OrZero(toString(log_attributes['response.origin_time'])))) AS mediana_ms,
       round(quantile(0.9)(toInt32OrZero(toString(log_attributes['response.origin_time'])))) AS p90_ms
  FROM logs
 WHERE source = 'edge_logs'
   AND toString(log_attributes['request.path']) LIKE '/rest/v1/%'
 GROUP BY pedido, entrada
HAVING veces >= 20
 ORDER BY pedido, entrada
 LIMIT 200
