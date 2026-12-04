-- The defense does not stand in for the clock (2026-12-04).
--
-- The single pass (20261204100000) asks each worker, after it runs, when it
-- next needs to look, and writes that moment in the list of wakeups unless an
-- earlier wakeup of the worker is already there. «Already there» counted the
-- wakeups of the five-minute defense too. At 11:03 the defense wrote its seven
-- wakeups while the pass of that minute was running the workshop notices; the
-- pass saw one of them and did not write the clock's (11:03:25). The pass of
-- 11:04 was then called by the defense alone, found the notice due, sent it,
-- and recorded the call as `unannounced`: «work that was due and nobody had
-- announced». The clock had announced it. Nothing was late: the message left
-- in the same minute it would have. But `unannounced` is what says whether a
-- signal is missing, and a defense that takes the place of the mechanism
-- makes that record lie every time the two coincide.
--
-- Now a wakeup of the defense never makes the clock's unnecessary. When they
-- coincide the next call carries both, and it is recorded as what it is.
--
-- The row of 2026-12-04 11:04 (workshop_notices, sources {heartbeat}) stays as
-- it was written: it is this case, not a missing signal.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.run_due_work_v1()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_due record;
  v_now timestamptz;
  v_before timestamptz;
  v_after timestamptz;
  v_known boolean;
  v_ran boolean;
  v_outcome jsonb;
  v_error text;
  v_unannounced boolean;
  v_count integer := 0;
begin
  -- The only statement of a minute with nothing due. plpgsql plans a
  -- statement the first time it runs, so the rest costs nothing then.
  if not exists (
    select 1 from public.work_wakeups wakeup where wakeup.due_at <= clock_timestamp()
  ) then
    return 0;
  end if;

  for v_due in
    with taken as (
      delete from public.work_wakeups wakeup
       where wakeup.due_at <= clock_timestamp()
      returning wakeup.worker, wakeup.source
    )
    select taken.worker,
           array_agg(distinct taken.source order by taken.source) as sources
      from taken
     group by taken.worker
     -- The two that act as a person set the claims of the session: last, so
     -- no other worker runs with what they leave.
     order by (taken.worker in ('supplier_orders', 'workshop_notices')), taken.worker
  loop
    v_now := clock_timestamp();
    v_before := null;
    v_after := null;
    v_known := true;
    v_ran := false;
    v_outcome := null;
    v_error := null;

    begin
      v_before := public.work_next_due_internal(v_due.worker, v_now);
    exception when others then
      v_known := false;
      v_error := 'next_due: ' || sqlerrm;
    end;

    if v_known and v_due.sources = array['rearm'] and (v_before is null or v_before > v_now) then
      -- Only its own clock asked for this call, and what it was waiting for
      -- finished meanwhile.
      null;
    else
      -- A worker that fails does not hold the others: its work is undone,
      -- the error is kept and it is called again next minute.
      begin
        v_outcome := public.work_run_internal(v_due.worker);
        v_ran := true;
        v_count := v_count + 1;
      exception when others then
        v_error := concat_ws(' | ', v_error, 'run: ' || sqlerrm);
      end;
    end if;

    begin
      v_after := public.work_next_due_internal(v_due.worker, clock_timestamp());
    exception when others then
      v_error := concat_ws(' | ', v_error, 'next_due: ' || sqlerrm);
    end;
    if v_error is not null then
      -- It cannot be told when: every minute, as before this migration.
      v_after := clock_timestamp();
    end if;

    if v_after is not null then
      -- An earlier wakeup of a write or of the clock makes this one
      -- unnecessary. One of the defense does not: it would be the only thing
      -- that calls the worker at that time, and the call would be recorded
      -- as work nobody had announced.
      insert into public.work_wakeups (worker, due_at, source)
      select v_due.worker, greatest(v_after, clock_timestamp()), 'rearm'
       where not exists (
         select 1
           from public.work_wakeups wakeup
          where wakeup.worker = v_due.worker
            and wakeup.source <> 'heartbeat'
            and wakeup.due_at <= greatest(v_after, clock_timestamp())
       );
    end if;

    -- What is kept of the call. Keeping it never stops the pass.
    begin
      -- The defense found something: by the clock of the worker, or because
      -- the pass says it did work.
      v_unannounced := v_due.sources = array['heartbeat']
        and (
          (v_known and v_before is not null and v_before <= v_now)
          or exists (
            select 1
              from jsonb_each(coalesce(v_outcome, '{}'::jsonb)) as part(key, value)
             where part.key not in ('request_id', 'waiting')
               and case
                     when jsonb_typeof(part.value) = 'number' then (part.value #>> '{}')::numeric > 0
                     else false
                   end
          )
        );

      if v_error is not null or v_unannounced or (v_ran and v_due.sources <> array['heartbeat']) then
        insert into public.work_runs (worker, sources, outcome, error, next_due_at, unannounced)
        values (v_due.worker, v_due.sources, v_outcome, left(v_error, 2000), v_after, v_unannounced);
      end if;
    exception when others then
      null;
    end;
  end loop;

  return v_count;
end;
$$;

revoke all on function public.run_due_work_v1() from public, anon, authenticated, service_role;

comment on column public.work_runs.unannounced is
  'The five-minute defense found work that was due and no write or clock had '
  'announced: a signal is missing in the migration of the wakeups. Since '
  '20261204120000 a wakeup of the defense never replaces the clock''s, so a '
  'call that carries only the defense had no other announcement.';

commit;
