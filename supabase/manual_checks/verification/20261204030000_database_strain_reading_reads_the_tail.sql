-- Read-back of 20261204030000. Fails before the migration and passes after:
-- * the two ways of reading are chosen before the read, not inside one
--   condition the table's key cannot serve;
-- * the live pass really reads little: it reaches the run history by its key
--   and walks none of it (it walked all 94,000 rows on 2026-12-04);
-- * a past hour still answers from the history;
-- * it is still nobody's to call from outside.

select 1 / (case when
  position('d.runid > v_from' in pg_get_functiondef(
    'public.database_strain_reading_internal(timestamptz)'::regprocedure)) > 0
  and position('or d.runid' in pg_get_functiondef(
    'public.database_strain_reading_internal(timestamptz)'::regprocedure)) = 0
  and not has_function_privilege('anon', 'public.database_strain_reading_internal(timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.database_strain_reading_internal(timestamptz)', 'EXECUTE')
then 1 else 0 end) as dos_caminos_elegidos_antes_de_leer;

-- One statement on purpose: the transaction's own scan counters are read
-- right after the pass, so the check cannot pass on an empty counter. The
-- live pass reaches the run history through its key (the newest 2,000 runs)
-- and never walks the table.
select 1 / (case when r.runs >= 0 and s.walked < 5000 and s.by_key between 1 and 5000 then 1 else 0 end)
  as la_pasada_en_vivo_no_recorre_el_historial
  from (select (public.database_strain_reading_internal()->>'runs')::integer as runs offset 0) r
 cross join lateral (
   select coalesce(t.seq_tup_read, 0) as walked, coalesce(t.idx_tup_fetch, 0) as by_key
     from pg_stat_xact_all_tables t
    where t.schemaname = 'cron' and t.relname = 'job_run_details' and r.runs is not null
 ) s;

select 1 / (case when
  (public.database_strain_reading_internal()->>'runs')::integer > 0
  and (public.database_strain_reading_internal(clock_timestamp() - interval '1 hour')->>'runs')::integer > 0
then 1 else 0 end) as ahora_y_una_hora_atras_tienen_corridas;
