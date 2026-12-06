-- 20261206093000: what a job leaves on its bikes' record (their history and
-- the state of each system, shown in the bike's sheet) is written by the
-- server in one transaction (R-02 in docs/development/AGENT_ROOT_FIX_PLAN.md).
--
-- Until this, BikeshopService.syncBikeMemoryFromJob wrote it from the app,
-- one request after another: it deleted what the job had left before and
-- wrote it again, row by row, swallowing the errors of the delete. Measured
-- 2026-12-06 with the shop's Saturday saves: on a job with a diagnosed bike
-- that was about 51 of the 92 requests of the save, and a connection cut in
-- the middle left the bike's record half written until the next save.
--
-- The app still decides what the job says (the diagnosis sheet and notes
-- become observations and the job's own state updates; each line of a
-- finished job, the part and side it touched, with its titles) and sends it
-- as one plan. This function does everything that depends on the rest of the
-- bike, in one transaction:
--   1. the installed facts of a finished job, when asked
--      (sync_job_installed_bike_facts_v1), inside a savepoint: a failure there
--      is reported back and the record is still written, as before;
--   2. deletes what this job derived before, and gives a part back its
--      «installed» status when this job had replaced it and nothing else is
--      installed in that place;
--   3. writes the observations and the job's own state updates, bike by bike
--      and in the plan's order;
--   4. for each line of a finished job and each part it touched: one
--      intervention (a second line on the same part updates it), the part
--      installed (superseding the one that was there), and the system ok;
--   5. recomputes the state of every system whose rows step 2 removed, from
--      the bike's newest observation with a status or its newest
--      intervention, whichever is later; with neither, the state goes.
--
-- Each row written gets its own created_at, one microsecond after the one
-- before: step 5 breaks ties by created_at, as the app's row-by-row writes
-- did. The function runs as the caller (security invoker): it does in one
-- transaction what the app could already do row by row under RLS, and every
-- statement is also scoped to the job's tenant.
--
-- Recovery: drop function public.apply_job_bike_memory_v1(uuid, jsonb,
-- boolean); the app version before the one that calls it keeps writing row
-- by row. Locks: none beyond the rows it writes.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.apply_job_bike_memory_v1(
  p_job_id uuid,
  p_plan jsonb,
  p_apply_installed_facts boolean default false
)
returns jsonb
language plpgsql
security invoker
set search_path = pg_catalog, public, pg_temp
as $apply$
declare
  c_observation_sources constant text[] := array['job_diagnosis_sync'];
  c_item_sources constant text[] := array['job_item_sync', 'job_general_item_sync'];
  c_state_sources constant text[] := array[
    'diagnosis_sheet', 'job_diagnosis_sync', 'job_item_sync', 'job_general_item_sync'
  ];
  c_locations constant text[] := array['none', 'front', 'rear', 'left', 'right', 'center'];
  v_tenant uuid;
  v_job_number text;
  v_installed jsonb;
  v_installed_error text;
  v_stamp timestamptz := clock_timestamp();
  v_performed_at timestamptz;
  v_targets text[] := array[]::text[];
  v_key text;
  v_previous uuid[] := array[]::uuid[];
  v_deleted uuid[] := array[]::uuid[];
  v_row record;
  v_bike jsonb;
  v_entry jsonb;
  v_item jsonb;
  v_target jsonb;
  v_bike_id uuid;
  v_job_bike_id uuid;
  v_system text;
  v_slot text;
  v_location text;
  v_title text;
  v_existing uuid;
  v_current record;
  v_from uuid;
  v_to uuid;
  v_observation record;
  v_intervention record;
  v_status text;
  v_has_observation boolean;
  v_has_intervention boolean;
  v_observations integer := 0;
  v_interventions integer := 0;
  v_lifecycles integer := 0;
begin
  select j.tenant_id, j.job_number
    into v_tenant, v_job_number
    from public.mechanic_jobs j
   where j.id = p_job_id
     and j.deleted_at is null
     and j.tenant_id = public.user_tenant_id();
  if v_tenant is null then
    raise exception 'apply_job_bike_memory_v1: job % is not a job of this shop', p_job_id
      using errcode = 'P0002';
  end if;

  if jsonb_typeof(coalesce(p_plan -> 'bikes', '[]'::jsonb)) <> 'array' then
    raise exception 'apply_job_bike_memory_v1: the plan has no list of bikes'
      using errcode = '22023';
  end if;
  v_performed_at := nullif(p_plan ->> 'performed_at', '')::timestamptz;

  -- 1. Installed facts, in their own savepoint.
  if p_apply_installed_facts then
    begin
      v_installed := public.sync_job_installed_bike_facts_v1(p_job_id);
    exception when others then
      v_installed_error := sqlerrm;
    end;
  end if;

  -- 2. What this job derived before goes. Each system it touched is
  --    recomputed at the end.
  for v_row in
    delete from public.bike_observations o
     where o.tenant_id = v_tenant
       and o.job_id = p_job_id
       and o.source = any (c_observation_sources)
    returning o.bike_id, o.system_key, o.location_key
  loop
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  for v_row in
    delete from public.bike_system_states s
     where s.tenant_id = v_tenant
       and s.job_id = p_job_id
       and s.payload ->> 'source' = any (c_state_sources)
    returning s.bike_id, s.system_key, s.location_key
  loop
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  for v_row in
    delete from public.bike_interventions i
     where i.tenant_id = v_tenant
       and i.job_id = p_job_id
       and i.source = any (c_item_sources)
    returning i.bike_id, i.system_key, i.location_key, i.from_lifecycle_id, i.to_lifecycle_id
  loop
    if v_row.from_lifecycle_id is not null and not v_row.from_lifecycle_id = any (v_previous) then
      v_previous := v_previous || v_row.from_lifecycle_id;
    end if;
    if v_row.to_lifecycle_id is not null and not v_row.to_lifecycle_id = any (v_deleted) then
      v_deleted := v_deleted || v_row.to_lifecycle_id;
    end if;
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  for v_row in
    select l.id, l.bike_id, l.system_key, l.location_key
      from public.bike_component_lifecycles l
     where l.tenant_id = v_tenant
       and l.job_id = p_job_id
       and l.source = any (c_item_sources)
  loop
    if not v_row.id = any (v_deleted) then v_deleted := v_deleted || v_row.id; end if;
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  delete from public.bike_component_lifecycles l
   where l.tenant_id = v_tenant
     and l.id = any (v_deleted);

  -- A part this job had replaced is installed again when nothing else is
  -- installed in its place.
  for v_row in
    select l.id, l.bike_id, l.component_slot_key, l.location_key
      from public.bike_component_lifecycles l
     where l.tenant_id = v_tenant
       and l.id = any (v_previous)
       and not l.id = any (v_deleted)
     order by l.installed_at desc, l.created_at desc
  loop
    continue when v_row.bike_id is null or coalesce(v_row.component_slot_key, '') = '';
    if not exists (
      select 1
        from public.bike_component_lifecycles other
       where other.tenant_id = v_tenant
         and other.bike_id = v_row.bike_id
         and other.component_slot_key = v_row.component_slot_key
         and other.location_key = coalesce(v_row.location_key, 'none')
         and other.status = 'installed'
         and other.id <> v_row.id
    ) then
      update public.bike_component_lifecycles
         set status = 'installed', removed_at = null, removal_reason = null
       where id = v_row.id
         and tenant_id = v_tenant;
    end if;
  end loop;

  -- 3 and 4, bike by bike in the plan's order.
  for v_bike in select value from jsonb_array_elements(coalesce(p_plan -> 'bikes', '[]'::jsonb))
  loop
    v_job_bike_id := nullif(v_bike ->> 'job_bike_id', '')::uuid;
    v_bike_id := null;
    select jb.bike_id
      into v_bike_id
      from public.mechanic_job_bikes jb
     where jb.id = v_job_bike_id
       and jb.job_id = p_job_id
       and jb.tenant_id = v_tenant;
    if v_bike_id is null or v_bike_id is distinct from nullif(v_bike ->> 'bike_id', '')::uuid then
      raise exception 'apply_job_bike_memory_v1: bike % of the plan is not in job %',
        v_bike ->> 'job_bike_id', p_job_id
        using errcode = '22023';
    end if;

    for v_entry in select value from jsonb_array_elements(coalesce(v_bike -> 'observations', '[]'::jsonb))
    loop
      if not coalesce(v_entry ->> 'source', '') = any (c_observation_sources) then
        raise exception 'apply_job_bike_memory_v1: an observation from «%» is not derived from the job',
          v_entry ->> 'source'
          using errcode = '22023';
      end if;
      v_stamp := v_stamp + interval '1 microsecond';
      insert into public.bike_observations (
        tenant_id, bike_id, job_id, job_bike_id, mechanic_job_item_id, lifecycle_id,
        product_id, service_product_id, system_key, component_slot_key, location_key,
        observation_kind, observation_key, title, summary, status_value, value_numeric,
        value_text, unit, severity, observed_at, source, source_field, payload,
        created_by, created_at, updated_at
      ) values (
        v_tenant, v_bike_id, p_job_id, v_job_bike_id,
        nullif(v_entry ->> 'mechanic_job_item_id', '')::uuid,
        nullif(v_entry ->> 'lifecycle_id', '')::uuid,
        nullif(v_entry ->> 'product_id', '')::uuid,
        nullif(v_entry ->> 'service_product_id', '')::uuid,
        v_entry ->> 'system_key',
        v_entry ->> 'component_slot_key',
        coalesce(v_entry ->> 'location_key', 'none'),
        v_entry ->> 'observation_kind',
        v_entry ->> 'observation_key',
        v_entry ->> 'title',
        v_entry ->> 'summary',
        v_entry ->> 'status_value',
        (v_entry ->> 'value_numeric')::numeric,
        v_entry ->> 'value_text',
        v_entry ->> 'unit',
        v_entry ->> 'severity',
        (v_entry ->> 'observed_at')::timestamptz,
        v_entry ->> 'source',
        v_entry ->> 'source_field',
        coalesce(v_entry -> 'payload', '{}'::jsonb),
        auth.uid(), v_stamp, v_stamp
      );
      v_observations := v_observations + 1;
    end loop;

    for v_entry in select value from jsonb_array_elements(coalesce(v_bike -> 'states', '[]'::jsonb))
    loop
      if not coalesce(v_entry -> 'payload' ->> 'source', '') = any (c_state_sources) then
        raise exception 'apply_job_bike_memory_v1: a state from «%» is not derived from the job',
          v_entry -> 'payload' ->> 'source'
          using errcode = '22023';
      end if;
      insert into public.bike_system_states as s (
        tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
        overall_status, status_note, last_reviewed_at, payload, created_by
      ) values (
        v_tenant, v_bike_id, p_job_id, v_job_bike_id,
        v_entry ->> 'system_key',
        coalesce(v_entry ->> 'location_key', 'none'),
        v_entry ->> 'overall_status',
        v_entry ->> 'status_note',
        (v_entry ->> 'last_reviewed_at')::timestamptz,
        coalesce(v_entry -> 'payload', '{}'::jsonb),
        auth.uid()
      )
      on conflict (tenant_id, bike_id, system_key, location_key) do update
        set job_id = excluded.job_id,
            job_bike_id = excluded.job_bike_id,
            overall_status = excluded.overall_status,
            status_note = excluded.status_note,
            last_reviewed_at = excluded.last_reviewed_at,
            payload = excluded.payload;
    end loop;

    for v_item in select value from jsonb_array_elements(coalesce(v_bike -> 'items', '[]'::jsonb))
    loop
      if v_performed_at is null then
        raise exception 'apply_job_bike_memory_v1: a finished line needs performed_at'
          using errcode = '22023';
      end if;
      for v_target in select value from jsonb_array_elements(coalesce(v_item -> 'targets', '[]'::jsonb))
      loop
        v_system := v_target ->> 'system_key';
        v_slot := nullif(v_target ->> 'component_slot_key', '');
        v_location := coalesce(v_target ->> 'location_key', 'none');
        v_title := v_target ->> 'title';

        v_existing := null;
        select i.id
          into v_existing
          from public.bike_interventions i
         where i.tenant_id = v_tenant
           and i.job_id = p_job_id
           and i.bike_id = v_bike_id
           and i.system_key = v_system
           and i.location_key = v_location
           and i.source = 'job_item_sync'
           and case when v_slot is not null
                    then i.component_slot_key = v_slot
                    else i.title = v_title end
         order by i.created_at
         limit 1;

        v_from := null;
        v_to := null;
        if coalesce((v_target ->> 'creates_lifecycle')::boolean, false) and v_slot is not null then
          select l.id, l.job_id, l.product_id, l.service_product_id, l.component_label
            into v_current
            from public.bike_component_lifecycles l
           where l.tenant_id = v_tenant
             and l.bike_id = v_bike_id
             and l.component_slot_key = v_slot
             and l.location_key = v_location
             and l.status = 'installed'
           limit 1;
          if found then
            v_from := v_current.id;
          end if;
          if v_from is not null
             and v_current.job_id = p_job_id
             and v_current.product_id is not distinct from nullif(v_item ->> 'product_id', '')::uuid
             and v_current.service_product_id is not distinct from nullif(v_item ->> 'service_product_id', '')::uuid
             and v_current.component_label is not distinct from (v_item ->> 'product_name') then
            v_to := v_current.id;
          else
            if v_from is not null then
              update public.bike_component_lifecycles
                 set status = 'superseded', removed_at = v_performed_at, removal_reason = 'replaced'
               where id = v_from
                 and tenant_id = v_tenant;
            end if;
            v_stamp := v_stamp + interval '1 microsecond';
            insert into public.bike_component_lifecycles (
              tenant_id, bike_id, job_id, job_bike_id, mechanic_job_item_id, product_id,
              service_product_id, system_key, component_slot_key, location_key,
              component_label, status, installed_at, source, notes, payload,
              created_by, created_at, updated_at
            ) values (
              v_tenant, v_bike_id, p_job_id, v_job_bike_id,
              nullif(v_item ->> 'id', '')::uuid,
              nullif(v_item ->> 'product_id', '')::uuid,
              nullif(v_item ->> 'service_product_id', '')::uuid,
              v_system, v_slot, v_location,
              v_item ->> 'product_name', 'installed', v_performed_at, 'job_item_sync',
              v_item ->> 'notes',
              coalesce(v_item -> 'lifecycle_payload', '{}'::jsonb),
              auth.uid(), v_stamp, v_stamp
            )
            returning id into v_to;
            v_lifecycles := v_lifecycles + 1;
          end if;
        end if;

        if v_existing is null then
          v_stamp := v_stamp + interval '1 microsecond';
          insert into public.bike_interventions (
            tenant_id, bike_id, job_id, job_bike_id, mechanic_job_item_id, product_id,
            service_product_id, from_lifecycle_id, to_lifecycle_id, system_key,
            component_slot_key, location_key, intervention_type, title, summary,
            performed_at, source, payload, created_by, created_at, updated_at
          ) values (
            v_tenant, v_bike_id, p_job_id, v_job_bike_id,
            nullif(v_item ->> 'id', '')::uuid,
            nullif(v_item ->> 'product_id', '')::uuid,
            nullif(v_item ->> 'service_product_id', '')::uuid,
            v_from, v_to, v_system, v_slot, v_location,
            v_target ->> 'intervention_type', v_title,
            v_item ->> 'summary', v_performed_at, 'job_item_sync',
            coalesce(v_item -> 'payload', '{}'::jsonb),
            auth.uid(), v_stamp, v_stamp
          );
          v_interventions := v_interventions + 1;
        else
          update public.bike_interventions
             set mechanic_job_item_id = nullif(v_item ->> 'id', '')::uuid,
                 product_id = nullif(v_item ->> 'product_id', '')::uuid,
                 service_product_id = nullif(v_item ->> 'service_product_id', '')::uuid,
                 from_lifecycle_id = v_from,
                 to_lifecycle_id = v_to,
                 summary = v_item ->> 'summary',
                 performed_at = v_performed_at,
                 payload = coalesce(v_item -> 'payload', '{}'::jsonb)
           where id = v_existing
             and tenant_id = v_tenant;
        end if;

        insert into public.bike_system_states as s (
          tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
          overall_status, status_note, last_reviewed_at, payload, created_by
        ) values (
          v_tenant, v_bike_id, p_job_id, v_job_bike_id, v_system, v_location,
          'ok', v_target ->> 'state_note', v_performed_at,
          jsonb_build_object('source', 'job_item_sync', 'job_number', v_job_number),
          auth.uid()
        )
        on conflict (tenant_id, bike_id, system_key, location_key) do update
          set job_id = excluded.job_id,
              job_bike_id = excluded.job_bike_id,
              overall_status = excluded.overall_status,
              status_note = excluded.status_note,
              last_reviewed_at = excluded.last_reviewed_at,
              payload = excluded.payload;
      end loop;
    end loop;
  end loop;

  -- 5. Every system step 2 emptied gets its state from what the bike has now.
  foreach v_key in array v_targets
  loop
    v_bike_id := split_part(v_key, '|', 1)::uuid;
    v_system := split_part(v_key, '|', 2);
    v_location := split_part(v_key, '|', 3);

    v_has_observation := false;
    v_status := null;
    for v_observation in
      select o.job_id, o.job_bike_id, o.status_value, o.severity, o.observation_kind,
             o.observation_key, o.summary, o.title, o.observed_at, o.source, o.payload
        from public.bike_observations o
       where o.tenant_id = v_tenant
         and o.bike_id = v_bike_id
         and o.system_key = v_system
         and o.location_key = v_location
       order by o.observed_at desc, o.created_at desc
       limit 12
    loop
      v_status := case
        when btrim(coalesce(v_observation.status_value, '')) in ('ok', 'attention', 'critical', 'unknown')
          then btrim(v_observation.status_value)
        when v_observation.severity = 'critical' then 'critical'
        when v_observation.severity = 'warning' then 'attention'
        when v_observation.severity = 'info' then 'ok'
        when v_observation.observation_kind = 'confirmation' then 'ok'
      end;
      if v_status is not null then
        v_has_observation := true;
        exit;
      end if;
    end loop;

    select i.job_id, i.job_bike_id, i.summary, i.title, i.performed_at, i.source,
           i.payload, i.intervention_type
      into v_intervention
      from public.bike_interventions i
     where i.tenant_id = v_tenant
       and i.bike_id = v_bike_id
       and i.system_key = v_system
       and i.location_key = v_location
     order by i.performed_at desc, i.created_at desc
     limit 1;
    v_has_intervention := found;

    if v_has_observation and v_has_intervention then
      v_has_observation := v_observation.observed_at is not null
        and (v_intervention.performed_at is null
             or v_observation.observed_at > v_intervention.performed_at);
      v_has_intervention := not v_has_observation;
    end if;

    if v_has_observation then
      insert into public.bike_system_states as s (
        tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
        overall_status, status_note, last_reviewed_at, payload, created_by
      ) values (
        v_tenant, v_bike_id, v_observation.job_id, v_observation.job_bike_id,
        v_system, v_location, v_status,
        (select case when char_length(note) <= 180 then note else left(note, 177) || '...' end
           from (select btrim(coalesce(nullif(btrim(v_observation.summary), ''), v_observation.title, '')) as note) n),
        v_observation.observed_at,
        jsonb_build_object(
          'source', v_observation.source,
          'job_number', v_observation.payload -> 'job_number',
          'derived_from', 'observation',
          'observation_key', v_observation.observation_key
        ),
        auth.uid()
      )
      on conflict (tenant_id, bike_id, system_key, location_key) do update
        set job_id = excluded.job_id,
            job_bike_id = excluded.job_bike_id,
            overall_status = excluded.overall_status,
            status_note = excluded.status_note,
            last_reviewed_at = excluded.last_reviewed_at,
            payload = excluded.payload;
    elsif v_has_intervention then
      insert into public.bike_system_states as s (
        tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
        overall_status, status_note, last_reviewed_at, payload, created_by
      ) values (
        v_tenant, v_bike_id, v_intervention.job_id, v_intervention.job_bike_id,
        v_system, v_location, 'ok',
        (select case when char_length(note) <= 180 then note else left(note, 177) || '...' end
           from (select btrim(coalesce(nullif(btrim(v_intervention.summary), ''), v_intervention.title, '')) as note) n),
        v_intervention.performed_at,
        jsonb_build_object(
          'source', v_intervention.source,
          'job_number', v_intervention.payload -> 'job_number',
          'derived_from', 'intervention',
          'intervention_type', v_intervention.intervention_type
        ),
        auth.uid()
      )
      on conflict (tenant_id, bike_id, system_key, location_key) do update
        set job_id = excluded.job_id,
            job_bike_id = excluded.job_bike_id,
            overall_status = excluded.overall_status,
            status_note = excluded.status_note,
            last_reviewed_at = excluded.last_reviewed_at,
            payload = excluded.payload;
    else
      delete from public.bike_system_states s
       where s.tenant_id = v_tenant
         and s.bike_id = v_bike_id
         and s.system_key = v_system
         and s.location_key = v_location;
    end if;
  end loop;

  return jsonb_build_object(
    'installed', v_installed,
    'installed_error', v_installed_error,
    'observations', v_observations,
    'interventions', v_interventions,
    'lifecycles', v_lifecycles,
    'refreshed', coalesce(array_length(v_targets, 1), 0)
  );
end;
$apply$;

revoke all on function public.apply_job_bike_memory_v1(uuid, jsonb, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.apply_job_bike_memory_v1(uuid, jsonb, boolean) to authenticated;

comment on function public.apply_job_bike_memory_v1(uuid, jsonb, boolean) is
  'Writes what a job leaves on its bikes'' record (observations, interventions, '
  'installed parts, system states) in one transaction, from the plan the app '
  'computes. R-02 in docs/development/AGENT_ROOT_FIX_PLAN.md.';

commit;
