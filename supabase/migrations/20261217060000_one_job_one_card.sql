-- Un trabajo, una tarjeta (2026-12-16).
--
-- Un trabajo con dos cosas por hacer salía dos veces en «Hoy»: lo segundo que
-- Claude leyó en el chat iba en su propia fila, más abajo y sin decir de qué
-- trabajo era. Ahora la fila del trabajo trae en `asks` lo demás que se leyó de
-- él, como ya traía sus tareas en `tasks`, y la pantalla lo dibuja junto. La fila
-- suelta se queda en la lista: una versión anterior no sabe leerla dentro de otra.
--
-- Cada lectura trae además los mensajes que la sostienen (`messages`), con su hora
-- y quién los escribió. Una cita sola no alcanza para decidir: lo que ofreció el
-- taller y lo que contestó el cliente son dos mensajes.
--
-- Y lo acordado con líneas dice en cuánto queda el trabajo (`total_after`), sólo
-- cuando el total es la suma de sus líneas: con un descuento de por medio, sumar
-- daría una cifra que nadie va a cobrar.

begin;

set local lock_timeout = '5s';

do $guard$
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = 'public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure)
       is distinct from '4d2bdc05cd836e87b8590420c7d3a187'
     or (select md5(p.prosrc) from pg_proc p where p.oid = 'public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure)
       is distinct from '79d44f96c8f1e3422e2bfbf10fbe4fa8'
     or (select md5(p.prosrc) from pg_proc p where p.oid = 'public.agent_today_ask_internal(uuid,jsonb,text,timestamptz)'::regprocedure)
       is distinct from '4bf21d69a3f91643c6faca430f3d093b' then
    raise exception 'Las funciones de «Hoy» no son las que se revisaron';
  end if;
end;
$guard$;

-- El mensaje citado y los últimos de los que sostienen la lectura: hasta tres, en el
-- orden en que se escribieron y con sus palabras.
create function public.chat_review_evidence_internal(p_tenant_id uuid, p_message_ids uuid[], p_quote text)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select jsonb_agg(picked.item order by picked.message_sequence)
    from (
      select message.message_sequence,
             jsonb_strip_nulls(jsonb_build_object(
               'text', case when length(said.text) > 280 then left(said.text, 279) || '…' else said.text end,
               'at', message.created_at,
               'from_customer', message.message_direction = 'inbound',
               'by', case when message.message_direction = 'outbound'
                 then nullif(split_part(btrim(coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id), '')), ' ', 1), '') end)) as item
        from public.messages message
       cross join lateral (select btrim(regexp_replace(coalesce(message.content, ''), '\s+', ' ', 'g')) as text) said
       where message.tenant_id = p_tenant_id and message.id = any (p_message_ids) and said.text <> ''
       order by coalesce(message.id = public.chat_review_quoted_message_internal(p_tenant_id, p_message_ids, p_quote), false) desc,
                message.message_sequence desc nulls last
       limit 3) picked
$function$;

-- Cuánto sube el trabajo con lo acordado: lo que se agrega, o la diferencia de lo
-- que cambia de precio. Nulo si de una línea no se sabe cuánto costaba.
create function public.chat_review_lines_delta_internal(p_payload jsonb)
returns numeric
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select case
    when jsonb_typeof(nullif(p_payload->'cambios', '[]'::jsonb)) = 'array' then (
      select case when bool_and(change ? 'antes')
               then sum(((change->>'precio')::numeric - (change->>'antes')::numeric) * coalesce((change->>'cantidad')::numeric, 1)) end
        from jsonb_array_elements(p_payload->'cambios') change)
    when jsonb_typeof(nullif(p_payload->'lineas', '[]'::jsonb)) = 'array' then (
      select sum((line->>'precio')::numeric * coalesce((line->>'cantidad')::numeric, 1))
        from jsonb_array_elements(p_payload->'lineas') line) end
$function$;

drop function public.agent_today_ask_internal(uuid, jsonb, text, timestamptz);

create function public.agent_today_ask_internal(p_id uuid, p_payload jsonb, p_quote text, p_at timestamptz, p_messages jsonb)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select case when p_id is not null then jsonb_strip_nulls(jsonb_build_object(
    'id', p_id, 'title', p_payload->>'tarea_titulo', 'detail', p_payload->>'tarea_detalle', 'type', p_payload->>'tarea_tipo',
    'due', p_payload->>'tarea_vence', 'lines', nullif(p_payload->'lineas', '[]'::jsonb), 'changes', nullif(p_payload->'cambios', '[]'::jsonb),
    'quote', left(p_quote, 240), 'at', p_at, 'messages', p_messages)) end
$function$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_step record;
begin
  -- Las seis lecturas traen sus mensajes.
  if (select count(*) from regexp_matches(v_def, 'agent_today_ask_internal\((\w+)\.id, \1\.payload, \1\.quote, \1\.created_at\)', 'g')) <> 6 then
    raise exception 'agent_today_work_internal no tiene las seis lecturas que se revisaron';
  end if;
  v_def := regexp_replace(v_def, 'agent_today_ask_internal\((\w+)\.id, \1\.payload, \1\.quote, \1\.created_at\)',
                          'agent_today_ask_internal(\1.id, \1.payload, \1.quote, \1.created_at, \1.messages)', 'g');

  for v_step in
    select * from (values
      (1, $a$           told.at as told_at, told.item as told
      from public.chat_review_actions action$a$,
          $b$           told.at as told_at, told.item as told,
           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action$b$),
      -- En cuánto queda, si el total es la suma de sus líneas.
      (2, $a$           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at, lines.messages) as lines_item,$a$,
          $b$           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at, lines.messages)
             || jsonb_strip_nulls(jsonb_build_object('total_after', case when lines.id is not null then (
                  select coalesce((plans.plan->>'total')::numeric, 0) + public.chat_review_lines_delta_internal(lines.payload)
                    from public.mechanic_job_items item
                   where item.tenant_id = p_tenant_id and item.job_id = active.job_id
                  having abs(coalesce(sum(item.quantity * item.unit_price), 0) - coalesce((plans.plan->>'total')::numeric, 0)) < 1) end)) as lines_item,$b$),
      -- Lo que va en su propia fila también dice de qué trabajo es.
      (3, $a$                    where job.id = asks.job_id and job.tenant_id = p_tenant_id and jobs.job_id is null),$a$,
          $b$                    where job.id = asks.job_id and job.tenant_id = p_tenant_id),$b$)
    ) step(n, was, becomes) order by n
  loop
    if position(v_step.was in v_def) = 0 then
      raise exception 'agent_today_work_internal no tiene el tramo % que se revisó', v_step.n;
    end if;
    v_def := replace(v_def, v_step.was, v_step.becomes);
  end loop;
  execute v_def;
end;
$patch$;

-- La lista entera. Una tarea de un trabajo que ya está en ella va justo antes que
-- él, y la fila del trabajo la trae en `tasks`: son pasos de lo mismo. Nunca baja
-- una que apura más que su trabajo. Lo demás que Claude leyó de ese trabajo va en
-- `asks`; un reclamo no se esconde dentro de una fila de más abajo.
CREATE OR REPLACE FUNCTION public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week', 'apps'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;

  with rows as (
    select r.item, r.n, r.item#>>'{data,job,id}' as job_id, (r.item->>'rank')::numeric as rank,
           (r.item->>'sort_at')::timestamptz as sort_at,
           array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], r.item->>'grp') as part
      from jsonb_array_elements(v_all) with ordinality r(item, n)
  ), jobs as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

revoke all on function public.chat_review_evidence_internal(uuid, uuid[], text) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_lines_delta_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_ask_internal(uuid, jsonb, text, timestamptz, jsonb) from public, anon, authenticated, service_role;

commit;
