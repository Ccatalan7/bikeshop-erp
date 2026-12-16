-- El precio que ya decidió una persona (2026-12-16).
--
-- Minutos después de prender 20261217040000, un trabajo real lo mostró: el chat
-- decía que una línea subía a un precio, y al cobrar el taller le puso otro. La
-- propuesta seguía abierta, porque la línea no tenía el precio del chat.
--
-- Un cambio de precio está resuelto cuando la línea ya no cuesta lo que costaba al
-- leer el chat, o cuando ya no está: alguien decidió, y no se le vuelve a preguntar.
-- Si sigue en el precio de antes, la propuesta espera, aunque el trabajo se haya
-- entregado: es plata acordada que no se cobró.
--
-- Y una tarea que escribió una persona: Claude no la cierra, pero si lo que muestra el
-- ERP dice que ya está, «Hoy» la trae con ese dato (`task.seen`) para terminarla con un
-- toque. Las antiguas quedaban juntas en «N tareas antiguas» aunque llevaran meses hechas.

begin;

set local lock_timeout = '5s';

do $guard$
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = 'public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure)
       is distinct from '0543b5834f892800848f483c8567d56a' then
    raise exception 'agent_today_tasks_internal no es la que se revisó';
  end if;
end;
$guard$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_task_done_reason_internal(public.chat_review_actions)'::regprocedure);
  v_from text := $a$  if p_action.payload->>'tarea_tipo' = 'cambio' and not exists (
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
  v_to text := $b$  if p_action.payload->>'tarea_tipo' = 'cambio' then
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
begin
  if position(v_from in v_def) = 0 or position('  v_tokens text[];' in v_def) = 0 then
    raise exception 'chat_review_task_done_reason_internal no es la que se revisó';
  end if;
  execute replace(replace(v_def, v_from, v_to), '  v_tokens text[];', E'  v_tokens text[];\n  v_equal boolean;\n  v_decided boolean;');
end;
$patch$;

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

-- El asistente también lo dice.
do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure);
  v_from text := $a$      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}')$a$;
  v_to text := $b$      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'agent_today_line_internal no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

commit;
