-- Deshace 20261218185000_each_pending_knows_what_moves_it.sql: la revisión de lo
-- pendiente vuelve a dispararse por cliente con todo lo de ese cliente, y se borran las
-- piezas nuevas y la tabla de lo que viajó en cada revisión.
--
-- Correr con:
--   VINABIKE_DB_WRITE_CONFIRM=production bash scripts/db/query.sh production --write \
--     --file supabase/manual_checks/recovery/rollback_20261218185000_each_pending_knows_what_moves_it.sql

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.agent_open_due_internal(p_tenant_id uuid, p_subjects text[], p_force boolean)
 RETURNS TABLE(tenant_id uuid, subject text, moved_at timestamp with time zone, mode text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with tenants as (
    select distinct setting.tenant_id, public.agent_open_checks_mode_internal(setting.tenant_id) as mode
      from public.company_settings setting
     where setting.key = 'chat_review_mode' and (p_tenant_id is null or setting.tenant_id = p_tenant_id)
  ), subjects as (
    select tenants.tenant_id, tenants.mode, item.subject, min(item.left_at) as first_left_at,
           -- Lo último que se dejó y todavía nadie volvió a mirar.
           max(item.left_at) filter (where not exists (
             select 1 from public.agent_open_verdicts seen
              where seen.tenant_id = tenants.tenant_id and seen.item_kind = item.item_kind and seen.item_id = item.item_id)) as fresh_left_at
      from tenants
      cross join lateral public.agent_open_items_internal(tenants.tenant_id) item
     where p_subjects is null or item.subject = any (p_subjects)
     group by 1, 2, 3
  ), moved as (
    select subjects.*, public.agent_open_moved_internal(subjects.tenant_id, subjects.subject) as moved_at,
           (select max(done.moved_at) from public.agent_open_checks done
             where done.tenant_id = subjects.tenant_id and done.subject = subjects.subject and done.state = 'done' and done.case_id is null) as seen_to
      from subjects
  )
  select moved.tenant_id, moved.subject, coalesce(moved.moved_at, moved.first_left_at), moved.mode
    from moved
   where (p_force
          or (moved.mode <> 'off'
              -- Algo pasó después de dejarlo, y después de la última vez.
              and moved.moved_at > moved.first_left_at
              and (moved.seen_to is null or moved.moved_at > moved.seen_to or moved.moved_at > moved.fresh_left_at)
              -- Con calma: nadie está escribiendo ni guardando en este momento.
              and moved.moved_at < clock_timestamp() - interval '4 minutes'))
     and not exists (
       select 1 from public.agent_open_checks busy
        where busy.tenant_id = moved.tenant_id and busy.subject = moved.subject
          and (busy.state in ('dispatched', 'running')
               or (not p_force and busy.state = 'failed' and busy.finished_at > clock_timestamp() - interval '30 minutes')))
   order by moved.moved_at desc nulls last
$function$;

CREATE OR REPLACE FUNCTION public.dispatch_agent_open_checks(p_tenant_id uuid DEFAULT NULL::uuid, p_subjects text[] DEFAULT NULL::text[], p_force boolean DEFAULT false, p_model text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_row record;
  v_token text;
  v_check uuid;
  v_count integer := 0;
begin
  select * into v_runtime from public.chat_review_runtime runtime where runtime.singleton;
  if not found then
    return 0;
  end if;
  if not p_force and (not v_runtime.enabled
       or extract(hour from clock_timestamp() at time zone 'America/Santiago') not between 9 and 20) then
    return 0;
  end if;

  update public.agent_open_checks stuck
     set state = 'failed', error_code = coalesce(stuck.error_code, 'timeout'), token_hash = null, lease_until = null,
         finished_at = clock_timestamp()
   where stuck.state in ('dispatched', 'running') and stuck.lease_until < clock_timestamp();

  for v_row in
    select * from public.agent_open_due_internal(p_tenant_id, p_subjects, p_force) limit case when p_force then 40 else 6 end
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.agent_open_checks (tenant_id, subject, mode, token_hash, lease_until, moved_at, asked_model)
    values (v_row.tenant_id, v_row.subject, case when v_row.mode = 'on' then 'on' else 'shadow' end,
            encode(extensions.digest(v_token, 'sha256'), 'hex'), clock_timestamp() + interval '2 minutes', v_row.moved_at, p_model)
    returning id into v_check;
    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('check_id', v_check, 'token', v_token),
      timeout_milliseconds := 10000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.redeem_agent_open_check(p_check_id uuid, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_check public.agent_open_checks%rowtype;
  v_facts jsonb;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'agent-open-check requiere service role' using errcode = '42501';
  end if;
  update public.agent_open_checks ticket
     set state = 'running', token_hash = null, started_at = clock_timestamp(), lease_until = clock_timestamp() + interval '3 minutes'
   where ticket.id = p_check_id and ticket.state = 'dispatched' and ticket.lease_until > clock_timestamp()
     and ticket.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning ticket.* into v_check;
  if not found then
    return null;
  end if;
  if v_check.case_id is not null then
    select exam.facts into v_facts from public.agent_open_cases exam
     where exam.id = v_check.case_id and exam.tenant_id = v_check.tenant_id;
  else
    v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);
  end if;
  if v_facts is null then
    -- Se resolvió entre que se pidió y se miró.
    update public.agent_open_checks ticket
       set state = 'done', finished_at = clock_timestamp(), lease_until = null where ticket.id = v_check.id;
    return null;
  end if;
  return jsonb_build_object('hechos', v_facts, 'modelo', v_check.asked_model);
end;
$function$;

CREATE OR REPLACE FUNCTION public.finish_agent_open_check(p_check_id uuid, p_result jsonb, p_usage jsonb, p_model text, p_cost_usd numeric, p_error_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_check public.agent_open_checks%rowtype;
  v_item record;
  v_verdict uuid;
  v_seen integer := 0;
  v_closed integer := 0;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'agent-open-check requiere service role' using errcode = '42501';
  end if;
  select * into v_check from public.agent_open_checks ticket where ticket.id = p_check_id and ticket.state = 'running' for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_running');
  end if;
  if v_check.case_id is not null then
    -- Una pregunta del examen: se guarda la respuesta y no se toca nada.
    update public.agent_open_checks ticket
       set state = case when p_error_code is null then 'done' else 'failed' end, error_code = left(p_error_code, 80),
           answer = p_result->'pendientes', usage = coalesce(p_usage, '{}'::jsonb), model = left(p_model, 80),
           cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
     where ticket.id = v_check.id;
    return jsonb_build_object('ok', true, 'state', 'exam');
  end if;
  if p_error_code is not null then
    update public.agent_open_checks ticket
       set state = 'failed', error_code = left(p_error_code, 80), usage = coalesce(p_usage, '{}'::jsonb), model = left(p_model, 80),
           cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
     where ticket.id = v_check.id;
    perform public.chat_review_notify_failure_internal(v_check.tenant_id, left(p_error_code, 80));
    return jsonb_build_object('ok', true, 'state', 'failed');
  end if;

  for v_item in
    select item.item_kind, item.item_id, item.title, item.by_claude, item.left_at,
           case said.value->>'estado' when 'hecho' then 'done' when 'no_corresponde' then 'gone' when 'no_se_ve' then 'unseen' else 'open' end as verdict,
           nullif(left(btrim(coalesce(said.value->>'prueba', '')), 300), '') as proof,
           public.chat_review_local_time_internal(said.value->>'cuando') as proof_at,
           nullif(left(btrim(coalesce(said.value->>'falta', '')), 200), '') as missing
      from jsonb_array_elements(case when jsonb_typeof(p_result->'pendientes') = 'array' then p_result->'pendientes' else '[]'::jsonb end) said(value)
      join public.agent_open_items_internal(v_check.tenant_id) item
        on item.subject = v_check.subject and item.item_id::text = said.value->>'id'
     limit 20
  loop
    -- Sin un dato, o con uno de antes de dejarlo, sigue pendiente: lo anterior ya
    -- se sabía. Lo que ya no corresponde puede venir de antes.
    if (v_item.verdict in ('done', 'gone') and v_item.proof is null)
       or (v_item.verdict = 'done' and (v_item.proof_at is null or v_item.proof_at < v_item.left_at - interval '2 minutes'
                                        or v_item.proof_at > clock_timestamp() + interval '2 minutes')) then
      v_item.verdict := 'open';
    end if;
    insert into public.agent_open_verdicts (tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, proof, proof_at, missing)
    values (v_check.tenant_id, v_check.id, v_item.item_kind, v_item.item_id, v_item.title, v_item.by_claude, v_item.verdict,
            v_item.proof, v_item.proof_at, v_item.missing)
    on conflict (check_id, item_kind, item_id) do nothing
    returning id into v_verdict;
    if v_verdict is null then
      continue;
    end if;
    v_seen := v_seen + 1;
    if v_check.mode = 'on' and public.agent_open_apply_internal(v_verdict) then
      v_closed := v_closed + 1;
    end if;
    v_verdict := null;
  end loop;

  update public.agent_open_checks ticket
     set state = 'done', usage = coalesce(p_usage, '{}'::jsonb) || jsonb_build_object('vistos', v_seen, 'cerrados', v_closed),
         model = left(p_model, 80), cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
   where ticket.id = v_check.id;
  return jsonb_build_object('ok', true, 'state', 'done', 'seen', v_seen, 'closed', v_closed);
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_tasks_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with tasks as (
    select task.*, coalesce(task.due_date, task.created_at) as moment, seen.item as seen
      from public.smart_tasks task
      left join lateral (
        -- Lo último que Claude vio de ella, si lo que muestra el ERP dice que ya está.
        -- La que escribió una persona no la cierra él: la deja a un toque.
        select case when verdict.verdict in ('done', 'gone') and verdict.proof is not null and verdict.reopened_at is null
                 then jsonb_strip_nulls(jsonb_build_object('verdict', verdict.verdict, 'proof', verdict.proof, 'at', verdict.proof_at)) end as item
          from public.agent_open_verdicts verdict
          join public.agent_open_checks checked on checked.id = verdict.check_id and checked.case_id is null
         where verdict.tenant_id = p_tenant_id and verdict.item_kind = 'task' and verdict.item_id = task.id
         order by verdict.created_at desc
         limit 1) seen on true
     where task.tenant_id = p_tenant_id and task.status not in ('completed', 'cancelled')
       and public.smart_task_visible_to_internal_v1(task.visibility, task.created_by, task.assigned_to, p_actor)
  )
  -- Con fecha, o sin fecha y de este mes. Arriba sólo la que vence hoy o venció
  -- hace poco; una que lleva semanas vencida no es lo primero de la mañana, y una
  -- que parece hecha no apura.
  select 'task:' || task.id, 'task',
         case when task.seen is null and task.due_date between p_now - interval '3 days' and p_now + interval '12 hours' then 'first' else 'calm' end,
         'shop', case lower(coalesce(task.priority, 'normal')) when 'urgent' then 5 when 'high' then 15 else 40 end::numeric,
         task.moment, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'task', jsonb_build_object('id', task.id, 'title', task.title,
             'detail', left(nullif(btrim(coalesce(task.description, '')), ''), 240),
             'due', task.due_date, 'version', task.version, 'status', task.status,
             'mine', nullif(coalesce(task.assigned_to = p_actor, false), false), 'seen', task.seen),
           'job', case when job.id is not null then jsonb_build_object('id', job.id, 'number', job.job_number) end))
    from tasks task
    left join public.mechanic_jobs job on job.id = task.linked_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null
   where task.moment between p_now - interval '30 days' and p_now + interval '36 hours'
      -- Las antiguas que parecen hechas salen de a una: se terminan con un toque.
      or (task.moment < p_now - interval '30 days' and task.seen is not null)

  union all
  select 'tasks:old:' || to_char(p_now, 'YYYY-MM'), 'tasks_old', 'calm', 'shop', 80::numeric, min(task.moment), null::timestamptz,
         jsonb_build_object('count', count(*), 'since', min(task.moment))
    from tasks task
   where task.moment < p_now - interval '30 days' and task.seen is null
  having count(*) > 0

  union all
  -- Cómo se hace aquí, de a una.
  select 'questions:' || manual.day, 'questions', 'calm', 'shop', 60::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', manual.left_today, 'ask', manual.ask)
    from public.shop_manual_next_internal(p_tenant_id, p_actor, p_now) manual
$function$;

drop function public.agent_open_facts_items_internal(uuid, text, uuid[]);
drop function public.agent_open_items_due_internal(uuid, text[], boolean);
drop function public.agent_open_evidence_hash_internal(uuid, text);
drop function public.agent_open_evidence_internal(uuid, text);
drop function public.agent_open_watch_internal(text, jsonb, text, boolean);
drop table public.agent_open_check_items;

notify pgrst, 'reload schema';

commit;
