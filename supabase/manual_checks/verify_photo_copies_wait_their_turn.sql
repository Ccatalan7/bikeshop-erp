-- Read-back for 20261214234000_photo_copies_wait_their_turn.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.

-- The pass of each minute knows the worker, has its branch and asks its clock.
select 1 / (count(*) = 1)::integer as the_pass_picks_up_what_was_cut
from pg_proc run, pg_proc clock
where run.oid = 'public.work_run_internal(text)'::regprocedure
  and run.prosrc like '%when ''product_photos'' then%private.dispatch_product_photo_copies_v1()%'
  and clock.oid = 'public.work_next_due_internal(text,timestamptz)'::regprocedure
  and clock.prosrc like '%when ''product_photos'' then%public.product_photos_next_due_internal(p_now)%'
  and 'product_photos' = any (public.work_workers_internal());

-- With nothing in line the clock waits for nothing.
select 1 / (case when (public.product_photos_next_due_internal(clock_timestamp()) is null)
                      = (count(*) = 0)
             then 1 else 0 end) as the_clock_knows_the_line
from private.product_photo_copies
where status in ('pending', 'copying');

select 1 / (count(*) = 1)::integer as the_line_wakes_the_pass
from pg_trigger t
where t.tgrelid = 'private.product_photo_copies'::regclass
  and t.tgname = 'work_wake_photo_copies'
  and t.tgfoid = 'public.work_wake_from_row()'::regprocedure
  and t.tgtype & 1 = 1
  and t.tgtype & 2 = 0;

-- Still one job a minute.
select 1 / (case when count(*) = 1 then 1 else 0 end) as one_job_a_minute
from cron.job
where schedule = '* * * * *' and active;

-- Nobody moves the line by hand; the function still redeems and finishes.
select 1 / (case when not has_function_privilege('authenticated', 'private.dispatch_product_photo_copies_v1()', 'execute')
                  and not has_function_privilege('service_role', 'public.product_photos_next_due_internal(timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.redeem_product_photo_copy_v1(uuid,text)', 'execute')
                  and has_function_privilege('service_role', 'public.redeem_product_photo_copy_v1(uuid,text)', 'execute')
                  and has_function_privilege('service_role', 'public.finish_product_photo_copy_v1(uuid,text,text,text,text)', 'execute')
             then 1 else 0 end) as who_can_do_what;

-- Every copied main photo has its light version written down.
select 1 / (case when count(*) = 0 then 1 else 0 end) as the_light_photo_is_written
from public.products product
join private.product_photo_copies job
  on job.product_id = product.id
 and job.tenant_id = product.tenant_id
where job.status = 'done'
  and job.copied_url = product.image_url
  and job.copied_optimized_url is not null
  and nullif(btrim(product.image_url_optimized), '') is null;

-- Nothing is left half way: what is on its way has time, what waits has a turn.
select 1 / (case when count(*) = 0 then 1 else 0 end) as nothing_is_left_half_way
from private.product_photo_copies job
where job.status in ('pending', 'copying')
  and job.lease_until <= clock_timestamp() - interval '2 minutes';
