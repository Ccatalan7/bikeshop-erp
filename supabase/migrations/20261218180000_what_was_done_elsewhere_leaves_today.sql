-- Lo que se hizo por otro lado deja «Hoy» (2026-12-18).
--
-- El dueño, al ver en «Hoy» que había que escuchar unos audios y responderle a una
-- clienta a la que ya le habían contestado: «estuvieran al día, tuvieran como una
-- conciencia… ¿por qué sigue esa tarea ahí todavía pendiente?… no sé si están descartando
-- las cosas que se están realizando paralelamente».
--
-- Medido ese día con los pendientes escritos de «Hoy»: la mitad ya estaban hechos o ya no
-- correspondían, y ninguno se iba a ir solo.
--   * Claude ya los había vuelto a mirar (`agent_open_verdicts`, 20261217020000) y había
--     dicho «hecho» o «no corresponde», con su dato, en tareas que anotó una persona
--     (cámaras y pastillas ya compradas, un servicio terminado y entregado). Pero sólo
--     cerraba lo que había dejado él: se miraban una y otra vez.
--   * Dos tareas para «antes de entregar» y «sumar al presupuesto» siguieron después de
--     entregarse la bici: la revisión dijo «sigue» diez y cinco veces.
--   * «Escuchar los audios y responderle» esperaba a una persona porque su detalle decía
--     «ver si es un reclamo»; el taller contestó al rato.
-- Corrige lo del 2026-12-16 («cierra sólo lo que dejó Claude»): también cierra lo que
-- anotó una persona, si está pendiente (no en curso), sin cambios desde que se miró y con
-- un dato que tiene hora; se reabre desde «Hoy» igual que antes. Lo que una persona
-- reabrió no lo vuelve a cerrar ninguna regla. Un reclamo lo sigue cerrando una persona.
-- Nada se cierra sólo por viejo.

begin;

set local lock_timeout = '5s';

-- Lo que una persona volvió a abrir, desde «Hoy» o desde la tarea.
create or replace function public.agent_item_reopened_internal(p_tenant_id uuid, p_action_id uuid, p_task_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (
           select 1 from public.agent_open_verdicts seen
            where seen.tenant_id = p_tenant_id and seen.reopened_at is not null
              and ((seen.item_kind = 'action' and seen.item_id = p_action_id)
                   or (seen.item_kind = 'task' and seen.item_id = p_task_id)))
      or exists (
           select 1 from public.smart_task_events event
            where event.tenant_id = p_tenant_id and event.task_id = p_task_id and event.event_type = 'reopened')
$$;

revoke all on function public.agent_item_reopened_internal(uuid, uuid, uuid) from public, anon, authenticated, service_role;

-- Lo que era trabajo sobre la bici o su presupuesto (mirar el freno antes de entregar,
-- sumar una pieza, terminar el servicio). Un verbo solo no basta: tiene que nombrar la
-- bici, el trabajo o una pieza, y nada de plata ni de reclamos. Preguntarle o avisarle
-- algo al cliente, cobrar, facturar, corregir la ficha o pedir una pieza no entran.
create or replace function public.agent_task_moot_after_delivery_internal(p_title text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select (title.t ~ '^(mirar|revisar|chequear|probar|hacer|terminar|cambiar|ajustar|regular|reemplazar|instalar|montar|sumar|agregar|incluir|quitar|sacar|armar|rearmar|rehacer|preparar|dejar|limpiar|lubricar|purgar|centrar)\M'
          or title.t ~ 'antes de (entregar|la entrega|que (la )?retire)')
     and title.t ~ '(bici|trabajo|servicio|presupuesto|freno|patin|pastilla|zapata|disco|rotor|caliper|cadena|cambio|desviador|cassette|pi[nñ]on|plato|biela|pedal|motor|pedalier|direcci|rueda|\maro|llanta|neum|c[aá]mara|maza|rayo|\meje|horquilla|suspensi|amortigu|tija|sill[ií]n|manubrio|pu[nñ]o|cable|piola|funda|mantenci|ajuste|regulaci|centrad|enrayad|limpieza|purg|sangr|l[ií]nea|repuesto|pieza)'
     and title.t !~ '\m(pag|cobr|factur|boleta|devoluci|reembols|garant|transfer|abono|saldo|reclam|sernac)'
    from (select lower(btrim(coalesce(p_title, ''))) as t) title
$$;

revoke all on function public.agent_task_moot_after_delivery_internal(text) from public, anon, authenticated, service_role;

-- Un reclamo lo cierra una persona. Un detalle escrito por Claude que duda («ver si es un
-- reclamo») no lo vuelve reclamo: así quedaba esperando a alguien lo que se cerraba con
-- contestar. Lo que dicen el título y el cliente se lee tal cual.
create or replace function public.chat_review_is_complaint_internal(p_payload jsonb, p_quote text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select lower(coalesce(p_payload->>'tarea_titulo', '')) ~ '(reclam|sernac|devoluci|reembols|garant)'
      or regexp_replace(lower(coalesce(p_payload->>'tarea_detalle', '')),
                        '(ver |saber |revisar )?si (es|era|fuera|se trata de) (un |una )?(posible )?(reclam|devoluci)[a-z]*',
                        ' ', 'g') ~ '(reclam|sernac|devoluci|reembols)'
      or lower(coalesce(p_quote, '')) ~ '(reclam|sernac|devoluci|reembols)'
$function$;

-- Qué cierra una tarea. «Escuchar los audios y responderle» se cierra con la respuesta:
-- leer lo que mandó es parte de contestarlo. «Comprar la pieza y responderle» no.
create or replace function public.chat_review_task_closes_with_internal(p_payload jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  -- El título empieza con un verbo (lo exige la instrucción de Claude). Sólo
  -- se cierran solas las que el ERP puede ver hechas: contestar y mandar el
  -- presupuesto. «Avisar cuando llegue», «corregir la ficha» o una tarea que
  -- además pide otra cosa esperan a una persona. Un reclamo también, aunque
  -- alguien haya escrito: contestarlo no es resolverlo.
  select case
    when public.chat_review_is_complaint_internal(p_payload, null) then 'person'
    when title ~ ' y (corregir|cambiar|agregar|cargar|arreglar|anotar|registrar|cotizar) '
      then 'person'
    when title ~ '^(responder|contestar|confirmar|contactar|aclarar) ' then 'reply'
    when title ~ '^(escuchar|leer|ver|oir|revisar|mirar) '
     and title ~ '(audio|mensaje|nota de voz|notas de voz|video|foto|lo que (mand|dij|escrib|pregunt))'
     and title ~ ' y (responder|contestar)(le|les)? ' then 'reply'
    when title ~ '^(armar|rearmar|rehacer|ajustar|mandar|enviar|reenviar) '
     and title ~ 'presupuesto' then 'quote'
    else 'person'
  end
  from (
    select lower(btrim(coalesce(p_payload->>'tarea_titulo', ''))) || ' ' as title
  ) task;
$function$;

-- Lo que espera a una persona también se cierra cuando ya no corresponde: era trabajo
-- sobre la bici y la bici se entregó.
CREATE OR REPLACE FUNCTION public.chat_review_other_task_done_internal(p_action chat_review_actions)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_closes_with text := public.chat_review_task_closes_with_internal(p_action.payload);
  v_review public.chat_reviews%rowtype;
  v_read_at timestamptz;
begin
  -- Un reclamo lo cierra una persona, también cuando sólo se lee en lo que escribió el
  -- cliente: contestarlo no es resolverlo.
  if public.chat_review_is_complaint_internal(p_action.payload, p_action.quote) then
    return null;
  end if;
  -- Cuenta lo que pasó después de lo que Claude leyó: lo anterior ya lo sabía
  -- cuando dejó la tarea. (Con la hora del mensaje citado, el «nos vemos» que
  -- cerró una conversación diez días antes daba por hecho un seguimiento.)
  select * into v_review
    from public.chat_reviews review
   where review.tenant_id = p_action.tenant_id
     and review.id = p_action.review_id;
  if not found then
    return null;
  end if;
  v_read_at := coalesce(v_review.started_at, v_review.dispatched_at);

  if v_closes_with = 'person' then
    -- Lo que era trabajo sobre la bici o su presupuesto ya no corresponde si la bici se
    -- entregó o el trabajo se cerró después de leerlo. Lo que el diagnóstico pedía y
    -- nadie hizo sigue en la historia de la bici, para la próxima visita.
    if p_action.job_id is not null
       and public.agent_task_moot_after_delivery_internal(p_action.payload->>'tarea_titulo')
       and (exists (
              select 1 from public.mechanic_job_delivery_events event
               where event.tenant_id = p_action.tenant_id and event.job_id = p_action.job_id
                 and event.event_kind = 'delivered' and event.occurred_at > v_read_at)
            or exists (
              select 1 from public.mechanic_jobs job
               where job.id = p_action.job_id and job.tenant_id = p_action.tenant_id
                 and job.status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') and job.status_updated_at > v_read_at)) then
      return 'moot_delivered';
    end if;
    return null;
  end if;

  if v_closes_with = 'reply' and exists (
    select 1
      from public.messages m
     where m.tenant_id = p_action.tenant_id
       and m.conversation_id = p_action.conversation_id
       and m.message_direction = 'outbound'
       and m.message_sequence > v_review.to_sequence
       and not public.chat_after_hours_is_automatic_internal(m.metadata)
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
  ) then
    return 'answered';
  end if;

  if p_action.job_id is null then
    return null;
  end if;

  -- Salió con «Enviar presupuesto», o alguien adjuntó el PDF en el chat.
  if v_closes_with = 'quote' and (
    exists (
      select 1
        from public.mechanic_job_quote_versions version
       where version.tenant_id = p_action.tenant_id
         and version.job_id = p_action.job_id
         and version.last_sent_at > v_read_at
    ) or exists (
      select 1
        from public.messages m
       where m.tenant_id = p_action.tenant_id
         and m.conversation_id = p_action.conversation_id
         and m.message_direction = 'outbound'
         and m.type = 'file'
         and m.content ilike 'presupuesto%'
         and m.message_sequence > v_review.to_sequence
         and not public.chat_after_hours_is_automatic_internal(m.metadata)
         and coalesce(m.external_status, '') <> 'failed'
         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
    )
  ) then
    return 'quote_sent';
  end if;

  -- Vino a buscarla: lo que se le debía contestar se vio en el mesón.
  if exists (
    select 1
      from public.mechanic_job_delivery_events event
     where event.tenant_id = p_action.tenant_id
       and event.job_id = p_action.job_id
       and event.event_kind = 'delivered'
       and event.occurred_at > v_read_at
  ) then
    return 'job_delivered';
  end if;
  return null;
end;
$function$;

-- Ninguna regla vuelve a cerrar lo que una persona reabrió, y lo que ya no corresponde se
-- descarta en vez de darse por hecho.
do $settle$
declare
  v_def text := pg_get_functiondef('public.chat_review_settle_action_internal(uuid)'::regprocedure);
  v_was_open constant text := $a$   where action.id = p_action_id
   for update;
  if not found then
    return null;
  end if;
$a$;
  v_now_open constant text := $b$   where action.id = p_action_id
   for update;
  if not found then
    return null;
  end if;
  -- Lo que una persona volvió a abrir se queda abierto.
  if public.agent_item_reopened_internal(v_action.tenant_id, v_action.id,
       case when v_action.result->>'task_id' ~ '^[0-9a-f-]{36}$' then (v_action.result->>'task_id')::uuid end) then
    return v_action.state;
  end if;
$b$;
  v_was_close constant text := $a$    update public.smart_tasks task
       set status = 'completed'
     where task.id = v_task.id$a$;
  v_now_close constant text := $b$    update public.smart_tasks task
       set status = case when v_reason = 'moot_delivered' then 'cancelled' else 'completed' end
     where task.id = v_task.id$b$;
begin
  if position(v_now_open in v_def) > 0 and position(v_now_close in v_def) > 0 then
    return;
  end if;
  if position(v_was_open in v_def) = 0 or position(v_was_close in v_def) = 0 then
    raise exception 'chat_review_settle_action_internal no es la que se revisó';
  end if;
  execute replace(replace(v_def, v_was_open, v_now_open), v_was_close, v_now_close);
end;
$settle$;

-- Las tareas que Claude escribió directo (sin una propuesta del chat) para un trabajo: lo
-- mismo cuando la bici se entregó o el trabajo se cerró después de anotarlas.
create or replace function public.smart_task_settle_moot_internal(p_tenant_id uuid, p_job_id uuid default null)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_changed integer;
begin
  update public.smart_tasks task
     set status = 'cancelled'
   where task.tenant_id = p_tenant_id
     and (p_job_id is null or task.linked_job_id = p_job_id)
     and task.status = 'pending'
     and task.task_kind = 'task'
     and task.visibility <> 'private'
     and task.created_by is null
     and task.linked_job_id is not null
     and not exists (
           select 1 from public.chat_review_actions source
            where source.tenant_id = task.tenant_id and source.state = 'applied' and source.result->>'task_id' = task.id::text)
     and public.agent_task_moot_after_delivery_internal(task.title)
     and lower(concat_ws(' ', task.title, task.description)) !~ '(reclam|sernac|devoluci|reembols|garant)'
     and not public.agent_item_reopened_internal(task.tenant_id, null, task.id)
     and (exists (
            select 1 from public.mechanic_job_delivery_events event
             where event.tenant_id = task.tenant_id and event.job_id = task.linked_job_id
               and event.event_kind = 'delivered' and event.occurred_at > task.created_at)
          or exists (
            select 1 from public.mechanic_jobs job
             where job.id = task.linked_job_id and job.tenant_id = task.tenant_id
               and job.status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') and job.status_updated_at > task.created_at));
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$$;

revoke all on function public.smart_task_settle_moot_internal(uuid, uuid) from public, anon, authenticated, service_role;

-- El repaso de cada cinco minutos también las mira (no el de una sola conversación).
do $sweep$
declare
  v_def text := pg_get_functiondef('public.chat_review_settle_internal(uuid,uuid,uuid)'::regprocedure);
  v_was constant text := $a$  end loop;
  return v_changed;$a$;
  v_now constant text := $b$  end loop;
  if p_conversation_id is null then
    v_changed := v_changed + public.smart_task_settle_moot_internal(p_tenant_id, p_job_id);
  end if;
  return v_changed;$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'chat_review_settle_internal no tiene el final que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$sweep$;

-- Lo que Claude vio hecho, con su dato, se cierra también si lo anotó una persona: si
-- está pendiente y no en curso, si nadie lo cambió desde que se miró y si el dato tiene
-- hora. Un reclamo y lo que una persona reabrió no se cierran.
create or replace function public.agent_open_apply_internal(p_verdict_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_seen public.agent_open_verdicts%rowtype;
  v_item record;
  v_looked_at timestamptz;
  v_done boolean := false;
begin
  select * into v_seen from public.agent_open_verdicts seen where seen.id = p_verdict_id and seen.applied_at is null for update;
  if not found or v_seen.verdict not in ('done', 'gone') or nullif(btrim(v_seen.proof), '') is null then
    return false;
  end if;
  if public.agent_item_reopened_internal(v_seen.tenant_id,
       case when v_seen.item_kind = 'action' then v_seen.item_id end,
       case when v_seen.item_kind = 'task' then v_seen.item_id end) then
    return false;
  end if;
  select item.title, item.detail, item.quote, item.by_claude into v_item
    from public.agent_open_items_internal(v_seen.tenant_id) item
   where item.item_kind = v_seen.item_kind and item.item_id = v_seen.item_id;
  if not found or v_item.title is null
     or lower(concat_ws(' ', v_item.title, v_item.detail, v_item.quote)) ~ '(reclam|sernac|devoluci|reembols|garant)' then
    return false;
  end if;
  -- Se cierra lo mismo que se juzgó: si alguien cambió el pendiente después, se vuelve a mirar.
  if v_seen.title is distinct from v_item.title then
    return false;
  end if;
  select coalesce(checked.started_at, checked.dispatched_at) into v_looked_at
    from public.agent_open_checks checked where checked.id = v_seen.check_id;
  if v_seen.item_kind = 'task' and exists (
       select 1 from public.smart_tasks task
        where task.id = v_seen.item_id and task.tenant_id = v_seen.tenant_id
          and (task.updated_at > v_looked_at
               or (not v_item.by_claude and task.status <> 'pending'))) then
    return false;
  end if;
  if not v_item.by_claude and v_seen.proof_at is null then
    return false;
  end if;

  if v_seen.item_kind = 'task' then
    update public.smart_tasks task
       set status = case v_seen.verdict when 'done' then 'completed' else 'cancelled' end
     where task.id = v_seen.item_id and task.tenant_id = v_seen.tenant_id and task.status in ('pending', 'in_progress', 'blocked');
    v_done := found;
    -- La propuesta de donde salió la tarea sabe por qué se cerró.
    update public.chat_review_actions action
       set result = action.result || jsonb_build_object('closed_reason', 'seen_' || v_seen.verdict, 'closed_at', clock_timestamp(),
                                                        'closed_proof', v_seen.proof)
     where action.tenant_id = v_seen.tenant_id and action.kind = 'task' and action.state = 'applied'
       and action.result->>'task_id' = v_seen.item_id::text and v_done;
  else
    update public.chat_review_actions action
       set state = 'skipped', dismissed_at = clock_timestamp(),
           result = action.result || jsonb_build_object('skip_reason', 'seen_' || v_seen.verdict, 'settled', true,
                                                        'closed_proof', v_seen.proof)
     where action.id = v_seen.item_id and action.tenant_id = v_seen.tenant_id and action.state = 'proposed';
    v_done := found;
  end if;
  if v_done then
    update public.agent_open_verdicts seen set applied_at = clock_timestamp() where seen.id = v_seen.id;
  end if;
  return v_done;
end;
$function$;

-- Lo que ya se había visto hecho se cierra ahora, sin esperar otra vuelta: el último
-- veredicto de cada pendiente, de un taller con la revisión prendida.
do $backfill$
declare
  v_tenant uuid;
  v_id uuid;
begin
  for v_tenant in
    select distinct seen.tenant_id from public.agent_open_verdicts seen
     where public.agent_open_checks_mode_internal(seen.tenant_id) = 'on'
  loop
    for v_id in
      select latest.id
        from (select distinct on (seen.item_kind, seen.item_id) seen.id, seen.verdict, seen.applied_at,
                     seen.item_kind, seen.item_id, checked.mode
                from public.agent_open_verdicts seen
                join public.agent_open_checks checked on checked.id = seen.check_id
               where seen.tenant_id = v_tenant
               order by seen.item_kind, seen.item_id, seen.created_at desc) latest
        join public.agent_open_items_internal(v_tenant) item
          on item.item_kind = latest.item_kind and item.item_id = latest.item_id
       where latest.verdict in ('done', 'gone') and latest.applied_at is null and latest.mode = 'on'
    loop
      perform public.agent_open_apply_internal(v_id);
    end loop;
  end loop;
  for v_tenant in select tenant.id from public.tenants tenant where tenant.is_active loop
    perform public.chat_review_settle_internal(v_tenant);
  end loop;
end;
$backfill$;

commit;
