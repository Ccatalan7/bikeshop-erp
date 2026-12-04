-- How many times each row was announced on the Broadcast topics in the last
-- six hours, by table: the measure of a row written (and said) several times
-- for one change. Counts only; no ids and no content leave the database.
--
-- On 2026-12-04, before 20261204130000: mechanic_jobs 99 notices for 9 rows
-- (11 each), sales_invoices 43 for 5. One save of a job sent ten notices in
-- 213 ms.
--
-- Two traps of this table, each of which gave a wrong answer once:
--   * `xmin` is not the transaction: realtime.send inserts inside its own
--     exception block, so every message carries a different subtransaction
--     id. Counting distinct xmin says «one notice per transaction» always.
--   * `inserted_at` is clock_timestamp(), not the start of the transaction:
--     messages of one transaction differ by milliseconds.
-- What does tell one transaction's notices apart is the gap: they are
-- milliseconds from each other, and two requests are tens of them apart.

with sent as (
  select split_part(m.topic, ':', 1) as tema,
         coalesce(m.payload ->> 'table', m.payload ->> 'kind', m.event) as tabla,
         coalesce(r ->> 'id', m.payload ->> 'message_id', m.payload ->> 'conversation_id',
                  m.payload ->> 'entity_id') as fila
    from realtime.messages m
    left join lateral jsonb_array_elements(
           case when jsonb_typeof(m.payload -> 'rows') = 'array' then m.payload -> 'rows' end) r on true
   where m.inserted_at >= (now() at time zone 'utc') - interval '6 hours'
     and m.extension = 'broadcast'
)
select tema,
       tabla,
       count(*) as avisos,
       count(distinct fila) as filas_distintas,
       round(count(*)::numeric / nullif(count(distinct fila), 0), 1) as avisos_por_fila
  from sent
 group by tema, tabla
 order by avisos desc
 limit 40;
