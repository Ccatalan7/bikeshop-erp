-- Is it the server or the road to it? The same half hour, by where the
-- requests entered the network.
--
-- «The app is slow» has two causes that look the same on the screen. When the
-- server is slow every entry point is slow at once. When a route is bad only
-- its own entry point is: on 2026-12-28 half of what entered through Seattle
-- (SEA, the owner's computer) took 2.9 s and one in a hundred 29 s, with a few
-- 525s, while the shop in Chile (SCL) and the functions beside the database
-- (GRU) stayed at 150 ms and 24 ms. Nothing in the ERP could fix that.
--
--   just db-logs --since 6h --file scripts/db/log_queries/api_latency_by_hour.sql
--
-- `lentas` counts the ones over five seconds, `caidas` the 5xx answers.

SELECT toStartOfInterval(timestamp, INTERVAL 30 MINUTE) AS desde,
       toString(log_attributes['request.cf.colo']) AS entrada,
       count() AS pedidos,
       round(quantile(0.5)(toInt32OrZero(toString(log_attributes['response.origin_time'])))) AS mediana_ms,
       round(quantile(0.9)(toInt32OrZero(toString(log_attributes['response.origin_time'])))) AS p90_ms,
       round(quantile(0.99)(toInt32OrZero(toString(log_attributes['response.origin_time'])))) AS p99_ms,
       countIf(toInt32OrZero(toString(log_attributes['response.origin_time'])) > 5000) AS lentas,
       countIf(toInt32OrZero(toString(log_attributes['response.status_code'])) >= 500) AS caidas
  FROM logs
 WHERE source = 'edge_logs'
   AND toString(log_attributes['request.path']) LIKE '/rest/v1/%'
 GROUP BY desde, entrada
HAVING pedidos >= 20
 ORDER BY entrada, desde
 LIMIT 200
