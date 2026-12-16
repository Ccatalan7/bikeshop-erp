-- Vuelta atrás de 20261217050000: un cambio de precio vuelve a darse por hecho sólo con
-- el precio exacto del chat, y una tarea que parece hecha vuelve a salir como las
-- demás. Nada se borra.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_task_done_reason_internal(public.chat_review_actions)'::regprocedure);
  v_from text := $b$  if p_action.payload->>'tarea_tipo' = 'cambio' then
    select bool_and(seen.equal), bool_and(seen.equal or seen.decided) into v_equal, v_decided
      from jsonb_array_elements(v_lines) change
      left join lateral (
        select item.unit_price
          from public.mechanic_job_items item
         where item.tenant_id = v_job.tenant_id
           and item.job_id = v_job.id
           and item.id = coalesce(
                 (change->>'linea')::uuid,
                 (select line.id from public.chat_review_named_line_internal(
                    v_job.tenant_id, v_job.id, change->>'nombre') line))) item on true
      cross join lateral (
        select coalesce(abs(item.unit_price - (change->>'precio')::numeric) < 1, false) as equal,
               -- Ya no cuesta lo que costaba al leer el chat, o ya no está.
               change ? 'linea' and coalesce(abs(item.unit_price - (change->>'antes')::numeric) >= 1, true) as decided) seen;
    if v_equal then
      return 'already_added';
    elsif v_decided then
      return 'changed_since';
    end if;
  end if;$b$;
  v_to text := $a$  if p_action.payload->>'tarea_tipo' = 'cambio' and not exists (
       select 1
         from jsonb_array_elements(v_lines) change
        where not exists (
          select 1
            from public.mechanic_job_items item
           where item.tenant_id = v_job.tenant_id
             and item.job_id = v_job.id
             and item.id = coalesce(
                   (change->>'linea')::uuid,
                   (select line.id from public.chat_review_named_line_internal(
                      v_job.tenant_id, v_job.id, change->>'nombre') line))
             and abs(item.unit_price - (change->>'precio')::numeric) < 1)) then
    return 'already_added';
  end if;$a$;
begin
  if position(v_from in v_def) > 0 then
    execute replace(replace(v_def, v_from, v_to), E'  v_tokens text[];\n  v_equal boolean;\n  v_decided boolean;', '  v_tokens text[];');
  end if;
end;
$patch$;

CREATE OR REPLACE FUNCTION public.agent_today_tasks_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with tasks as (
    select task.*, coalesce(task.due_date, task.created_at) as moment
      from public.smart_tasks task
     where task.tenant_id = p_tenant_id and task.status not in ('completed', 'cancelled')
       and public.smart_task_visible_to_internal_v1(task.visibility, task.created_by, task.assigned_to, p_actor)
  )
  -- Con fecha, o sin fecha y de este mes. Arriba sólo la que vence hoy o venció
  -- hace poco; una que lleva semanas vencida no es lo primero de la mañana.
  select 'task:' || task.id, 'task',
         case when task.due_date between p_now - interval '3 days' and p_now + interval '12 hours' then 'first' else 'calm' end,
         'shop', case lower(coalesce(task.priority, 'normal')) when 'urgent' then 5 when 'high' then 15 else 40 end::numeric,
         task.moment, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'task', jsonb_build_object('id', task.id, 'title', task.title,
             'detail', left(nullif(btrim(coalesce(task.description, '')), ''), 240),
             'due', task.due_date, 'version', task.version, 'status', task.status,
             'mine', nullif(coalesce(task.assigned_to = p_actor, false), false)),
           'job', case when job.id is not null then jsonb_build_object('id', job.id, 'number', job.job_number) end))
    from tasks task
    left join public.mechanic_jobs job on job.id = task.linked_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null
   where task.moment between p_now - interval '30 days' and p_now + interval '36 hours'

  union all
  select 'tasks:old:' || to_char(p_now, 'YYYY-MM'), 'tasks_old', 'calm', 'shop', 80::numeric, min(task.moment), null::timestamptz,
         jsonb_build_object('count', count(*), 'since', min(task.moment))
    from tasks task
   where task.moment < p_now - interval '30 days'
  having count(*) > 0

  union all
  -- Hasta tres preguntas por día.
  select 'questions:' || today.d, 'questions', 'calm', 'shop', 60::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', least(3 - (
           select count(*) from public.shop_manual_questions seen
            where seen.tenant_id = p_tenant_id and seen.asked_on = today.d
              and (seen.answered_at is not null or seen.dropped_at is not null)), count(*)))
    from public.shop_manual_questions question
   cross join (select public.tenant_business_date(p_tenant_id, p_now) as d) today
   where question.tenant_id = p_tenant_id and question.answered_at is null and question.dropped_at is null
   group by today.d
  having (select count(*) from public.shop_manual_questions seen
           where seen.tenant_id = p_tenant_id and seen.asked_on = today.d
             and (seen.answered_at is not null or seen.dropped_at is not null)) < 3
$function$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure);
  v_from text := $b$ || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')$b$;
begin
  if position(v_from in v_def) > 0 then
    execute replace(v_def, v_from, '');
  end if;
end;
$patch$;
commit;
