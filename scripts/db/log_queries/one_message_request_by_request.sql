-- Every request of the ERP in a window, in order and by device: what one
-- message, one save or one tap makes each screen ask for.
--
-- On 2026-12-31 a teammate's message cost 17 requests in the app that wrote
-- it (12 to send it, 5 when the other one read it), 18 in the one that had
-- the chat open and 13 in an iPhone; and the open chat came whole each time,
-- 457 kB in the longest one. A window of a minute around the message shows it:
--
--   just db-logs --from 2026-12-31T20:13:20Z --to 2026-12-31T20:14:30Z \
--     --file scripts/db/log_queries/one_message_request_by_request.sql
--
-- Times are when each request arrives, in the shop's zone. It shows paths and
-- sizes, never what was written.

SELECT formatDateTime(toTimeZone(timestamp, 'America/Santiago'), '%H:%i:%S.%f') AS a_las,
       multiIf(
         toString(log_attributes['request.headers.user_agent']) LIKE '%iPhone%', 'iphone',
         toString(log_attributes['request.headers.x_client_info']) LIKE '%ndroid%', 'android',
         toString(log_attributes['request.headers.x_client_info']) LIKE '%macOS%', 'mac',
         toString(log_attributes['request.headers.x_client_info']) LIKE '%indows%', 'windows',
         toString(log_attributes['request.headers.x_client_info']) LIKE '%edge-runtime%'
           OR toString(log_attributes['request.headers.x_client_info']) LIKE '%deno%', 'funcion',
         'otro') AS aparato,
       toString(log_attributes['request.cf.colo']) AS entra_por,
       toString(log_attributes['request.method']) AS metodo,
       replaceRegexpOne(toString(log_attributes['request.path']), '^/rest/v1/', '') AS pedido,
       toString(log_attributes['response.status_code']) AS respuesta,
       toInt32OrZero(toString(log_attributes['response.origin_time'])) AS ms,
       toInt32OrZero(toString(log_attributes['response.headers.content_length'])) AS bytes
  FROM logs
 WHERE source = 'edge_logs'
   AND toString(log_attributes['request.path']) NOT LIKE '/auth/%'
 ORDER BY timestamp
 LIMIT 1000
