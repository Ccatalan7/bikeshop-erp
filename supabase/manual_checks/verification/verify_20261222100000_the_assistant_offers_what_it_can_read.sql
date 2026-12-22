-- Relectura de 20261222100000: lo que se le ofrece al asistente no lee fuera de `public`.
select 1 / (case when not exists (
  select 1
    from pg_class c
    cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
    join pg_rewrite r on r.ev_class = c.oid
    join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = r.oid and d.refclassid = 'pg_class'::regclass
    join pg_class source on source.oid = d.refobjid
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'
     and source.relnamespace <> 'public'::regnamespace) then 1 else 0 end) as nothing_offered_reads_outside_public;

select 1 / (case when (
  select count(*)
    from pg_class c cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v')) > 200
  then 1 else 0 end) as almost_everything_is_still_offered;

select 1 / (case when (select count(*) from assistant_runtime.data_table_internal_v1('bike_model_reference_images')) = 0
  then 1 else 0 end) as the_model_images_view_is_not_offered;

select 1 / (case when (select count(*) from assistant_runtime.data_table_internal_v1('purchase_invoice_lines')) = 1
  then 1 else 0 end) as the_purchase_lines_are_still_offered;
