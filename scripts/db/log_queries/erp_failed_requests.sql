-- What the ERP app asked for and the database refused (4xx/5xx), by route.
--
-- Read it after a publication, from the moment the new web ERP went live:
--
--   just db-logs --since 5h --file scripts/db/log_queries/erp_failed_requests.sql
--
-- On 2026-12-10, five hours after the 1.0.94 (web ERP, store, Mac and
-- Android), there was no row: 4,086 requests answered 200, 11 opened a
-- socket (101) and 5 created a row (201). A row here names the route and the
-- code to open first; `timestamp` and the device's own requests say the rest.

SELECT toString(log_attributes['response.status_code']) AS codigo,
       toString(log_attributes['request.method']) AS metodo,
       replaceRegexpOne(toString(log_attributes['request.path']), '^/rest/v1/', '') AS pedido,
       countIf(toString(log_attributes['request.cf.colo']) = 'SCL') AS del_taller,
       countIf(toString(log_attributes['request.cf.colo']) != 'SCL') AS de_otra_entrada,
       count() AS veces,
       max(timestamp) AS ultima
  FROM logs
 WHERE source = 'edge_logs'
   AND toString(log_attributes['request.headers.x_client_info']) LIKE 'supabase-flutter%'
   AND toInt32OrZero(toString(log_attributes['response.status_code'])) >= 400
 GROUP BY codigo, metodo, pedido
 ORDER BY veces DESC
 LIMIT 25
