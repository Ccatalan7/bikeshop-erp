-- La tabla sigue al chat, y ningún trabajo se cae de «Hoy» (2026-12-16).
--
-- El dueño: «qué tan bueno es para tener conciencia de cuando las cosas se hacen
-- por otro lado… y va actualizando la realidad en vivo del taller».
--
-- Medido ese día, a las cuatro de la tarde:
--
-- * Un mecánico le escribió al cliente «terminé el servicio» y que el total subía.
--   Claude leyó sólo el precio; la tabla decía «Pendiente» y «Hoy» pedía
--   diagnosticarla, con el cliente en camino.
-- * Otro avisó que no lo hacía y que pasaba ese día a buscar su bicicleta. Su
--   trabajo esperaba aprobación y no salía en ninguna parte de «Hoy»: ninguna regla
--   cubría ese caso, y la visita se escondía porque «ya estaba» su trabajo.
-- * «Dale, espero tus novedades» salía como un mensaje sin responder.
-- * Claude releía un chat sólo si escribía el cliente: lo último que dijo el taller
--   quedaba sin leer.
-- * Once de 28 tareas mostraban las palabras del mecánico firmadas por el cliente:
--   la cita se firmaba con el último mensaje de la prueba, que suele ser el «ok».
-- * «Agregar los patines al presupuesto antes de enviarlo» salía debajo de «Enviar».
--
-- Qué cambia:
-- * La lectura del chat trae dos cosas nuevas: en qué paso está el trabajo según lo
--   que escribió el taller (`paso`), y el cambio de precio de una línea que ya está
--   (`cambios`). Salen en «Hoy» con su botón, que corre el paso de siempre: Claude
--   nunca mueve la tabla solo. Si alguien la movió, la propuesta se cierra.
-- * También se lee lo que escribe el taller cuando ese cliente tiene un trabajo.
-- * Todo trabajo con alguien que viene hoy, y todo lo que Claude leyó, sale siempre.
-- * Decir en «Hoy» que algo no corresponde lo descarta también en la lista de los
--   chats; antes escondía el trabajo entero.
-- * Lo que se cerró solo sale en «Hecho hoy» con el dato que lo prueba.
-- * Cada cita lleva el nombre y la hora de quien la escribió.
-- * La tarea de un trabajo va justo antes que él, y la fila del trabajo la trae.

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.chat_review_task_done_reason_internal(public.chat_review_actions)', '57350bafcdc6d24893e05b859eb7ae79'),
    ('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', '6056a1d5956024f454eb2824bd455fda'),
    ('public.chat_review_apply_action_internal(uuid,uuid,boolean)', '33a253243cad5e218b72669bea0d35bd'),
    ('public.chat_review_action_command_v1(uuid,uuid,text)', 'e260c111b463b6c3992686177694380d'),
    ('public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'f8992dbefdfee2a76c43e9a934b095f0'),
    ('public.agent_today_chats_internal(uuid,timestamptz)', '126fb80f1119302b5ee2bb041847385b'),
    ('public.agent_today_work_internal(uuid,uuid,timestamptz)', 'c68c6b63e387fc56285d95d4588869ad'),
    ('public.agent_today_v1()', 'd1ef821e42c6085ec235e92b9a9e095f'),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)', 'ae63e278c6791ddf7ac45ce321c70fda'),
    ('public.agent_today_list_internal(uuid,uuid,timestamptz)', '0dfb9573e568adfa42d2ccdda1ea8f1b'),
    ('public.chat_review_action_json_internal(public.chat_review_actions)', '2ed3ce744dbd046432a3df17beac79e4')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Estas funciones cambiaron desde que se escribió la migración: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. El paso que dice el chat
-- ---------------------------------------------------------------------------

-- Si la tabla todavía no muestra ese paso. Los códigos son los de
-- `mechanic_job_next_steps_v1`: la pantalla corre el mismo comando.
create function public.chat_review_step_pending_internal(p_job public.mechanic_jobs, p_step text)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select case p_step
           when 'finish' then not job.closed
           when 'decline' then job.code not in ('RETIRO_SIN_SERVICIO', 'CANCELADO', 'ENTREGADO')
           when 'deliver' then job.code not in ('RETIRO_SIN_SERVICIO', 'CANCELADO', 'ENTREGADO')
           when 'start' then job.code <> 'EN_CURSO' and not job.closed
           when 'missing_part' then job.code <> 'ESPERANDO_REPUESTOS' and not job.closed
           when 'pause' then job.code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS') and not job.closed
           when 'approve' then job.code = any (public.chat_review_waiting_statuses_internal(p_job.tenant_id))
           else false end
    from (select upper(btrim(p_job.status)) as code,
                 public.chat_review_job_phase_internal(p_job) is not distinct from 'complete' as closed) job
$function$;

comment on function public.chat_review_step_pending_internal(public.mechanic_jobs, text) is
  'Si la tabla todavía no muestra el paso que dice el chat (20261217040000).';

-- El mensaje del que sale la cita. Una propuesta se apoya en varios («subiría a
-- $7.000», «ok»); si ninguno la trae, el último, que es el que más pesa.
create function public.chat_review_quoted_message_internal(p_tenant_id uuid, p_message_ids uuid[], p_quote text)
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select message.id
    from public.messages message
   where message.tenant_id = p_tenant_id and message.id = any (p_message_ids)
   order by position(btrim(regexp_replace(public.unaccent(lower(coalesce(p_quote, ''))), '[^a-z0-9$]+', ' ', 'g'))
                  in btrim(regexp_replace(public.unaccent(lower(coalesce(message.content, ''))), '[^a-z0-9$]+', ' ', 'g'))) > 0 desc,
            array_position(p_message_ids, message.id) desc
   limit 1
$function$;

comment on function public.chat_review_quoted_message_internal(uuid, uuid[], text) is
  'El mensaje que dice la cita de una propuesta, para firmarla con quien la escribió (20261217040000).';

do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_action_json_internal(public.chat_review_actions)'::regprocedure);
  v_from text := $a$         and message.id = p_action.evidence_message_ids[
               cardinality(p_action.evidence_message_ids)]$a$;
  v_to text := $b$         and message.id = public.chat_review_quoted_message_internal(
               p_action.tenant_id, p_action.evidence_message_ids, p_action.quote)$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'chat_review_action_json_internal no tiene las líneas esperadas';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

-- La línea del trabajo de la que habla un cambio de precio: la que comparte más
-- palabras con el nombre que escribió Claude. Se guarda con la propuesta, para
-- cambiar esa y no otra.
create function public.chat_review_named_line_internal(p_tenant_id uuid, p_job_id uuid, p_name text, p_taken uuid[] default '{}')
returns table (id uuid, unit_price numeric)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with words as (
    select distinct case when length(word) > 4 then regexp_replace(word, 's$', '') else word end as token
      from regexp_split_to_table(regexp_replace(public.unaccent(lower(coalesce(p_name, ''))), '[^a-z0-9]+', ' ', 'g'), '\s+') word
     where length(word) >= 4)
  select item.id, item.unit_price
    from public.mechanic_job_items item
   cross join lateral (
     select count(*) as hits from words where public.unaccent(lower(item.product_name)) like '%' || words.token || '%') shared
   where item.tenant_id = p_tenant_id and item.job_id = p_job_id and shared.hits > 0
     and not (item.id = any (coalesce(p_taken, '{}')))
   order by shared.hits desc, item.created_at, item.id
   limit 1
$function$;

comment on function public.chat_review_named_line_internal(uuid, uuid, text, uuid[]) is
  'La línea del trabajo que nombra un cambio de precio acordado en el chat (20261217040000).';

CREATE OR REPLACE FUNCTION public.chat_review_task_done_reason_internal(p_action chat_review_actions)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_first_at timestamptz;
  v_amount numeric;
  v_line jsonb;
  v_used uuid[] := '{}';
  v_item_id uuid;
  v_tokens text[];
  -- Lo acordado con precio: líneas que faltan, o el precio nuevo de una que está.
  v_lines jsonb := case
    when jsonb_typeof(p_action.payload->'lineas') = 'array' and p_action.payload->'lineas' <> '[]'::jsonb then p_action.payload->'lineas'
    when jsonb_typeof(p_action.payload->'cambios') = 'array' then p_action.payload->'cambios'
    else '[]'::jsonb end;
begin
  if p_action.kind <> 'task' then
    return null;
  end if;
  -- El paso que dijo el chat: hecho cuando la tabla lo muestra, o cuando alguien
  -- movió el trabajo después de lo que Claude leyó (20261217040000).
  if p_action.payload->>'paso' is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.tenant_id = p_action.tenant_id
       and job.id = p_action.job_id
       and job.deleted_at is null;
    if not found then
      return 'job_gone';
    end if;
    if not public.chat_review_step_pending_internal(v_job, p_action.payload->>'paso')
       or exists (
         select 1
           from public.mechanic_job_status_transitions moved
          where moved.tenant_id = p_action.tenant_id
            and moved.job_id = p_action.job_id
            and moved.occurred_at > (
              select coalesce(review.started_at, review.dispatched_at)
                from public.chat_reviews review
               where review.tenant_id = p_action.tenant_id
                 and review.id = p_action.review_id)
       ) then
      return 'already_moved';
    end if;
    return null;
  end if;
  -- Lo que no es un pago ni lleva líneas (contestar, mandar el presupuesto)
  -- se da por hecho con lo que muestran el chat y el trabajo (20261216080000).
  if coalesce(p_action.payload->>'tarea_tipo', 'otra')
       not in ('pago', 'adicional')
     and v_lines = '[]'::jsonb then
    return public.chat_review_other_task_done_internal(p_action);
  end if;
  if p_action.job_id is null then
    return null;
  end if;
  select * into v_job
    from public.mechanic_jobs job
   where job.tenant_id = p_action.tenant_id
     and job.id = p_action.job_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;
  -- El precio nuevo de una línea que ya está: hecho cuando esa línea lo tiene, lo
  -- haya cambiado quien sea y cuando sea.
  if p_action.payload->>'tarea_tipo' = 'cambio' and not exists (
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
  end if;
  select min(m.created_at) into v_first_at
    from public.messages m
   where m.tenant_id = p_action.tenant_id
     and m.id = any (p_action.evidence_message_ids);
  if v_first_at is null then
    return null;
  end if;

  if p_action.payload->>'tarea_tipo' = 'pago' then
    if v_job.invoice_id is null then
      return null;
    end if;
    select * into v_invoice
      from public.sales_invoices invoice
     where invoice.tenant_id = v_job.tenant_id
       and invoice.id = v_job.invoice_id;
    if not found or v_invoice.voided_at is not null then
      return null;
    end if;
    -- Pagada entera, o con un pago por ese monto registrado cerca del aviso
    -- del cliente o después (la gente avisa después de transferir, y a veces
    -- el taller lo registra antes de que avise).
    if coalesce(v_invoice.total, 0) > 0
       and coalesce(v_invoice.balance, 0) <= 0 then
      return 'already_paid';
    end if;
    v_amount := case
      when coalesce(p_action.payload->>'monto', '') ~ '^\d{1,9}(\.\d{1,2})?$'
      then (p_action.payload->>'monto')::numeric end;
    if exists (
      select 1
        from public.sales_payments payment
       where payment.tenant_id = v_job.tenant_id
         and payment.invoice_id = v_job.invoice_id
         and payment.deleted_at is null
         and payment.created_at >= v_first_at - interval '12 hours'
         and (coalesce(v_amount, 0) <= 0
              or abs(payment.amount - v_amount) < 1)
    ) then
      return 'already_paid';
    end if;
    return null;
  end if;

  if jsonb_array_length(v_lines) > 0 then
    -- Cada línea acordada tiene la suya en el trabajo: mismo precio, alguna
    -- palabra del nombre, y agregada o cambiada desde esa conversación. Una
    -- línea que estaba de antes con el mismo precio no cuenta.
    for v_line in
      select value from jsonb_array_elements(v_lines)
    loop
      select array_agg(distinct case when length(word) > 4
                                then regexp_replace(word, 's$', '')
                                else word end)
        into v_tokens
        from regexp_split_to_table(
               regexp_replace(
                 public.unaccent(lower(coalesce(v_line->>'nombre', ''))),
                 '[^a-z0-9]+', ' ', 'g'), '\s+') word
       where length(word) >= 4;
      if coalesce(cardinality(v_tokens), 0) = 0 then
        return null;
      end if;
      select item.id into v_item_id
        from public.mechanic_job_items item
       where item.tenant_id = v_job.tenant_id
         and item.job_id = v_job.id
         and not (item.id = any (v_used))
         and abs(item.unit_price - (v_line->>'precio')::numeric) < 1
         and greatest(item.created_at, coalesce(item.updated_at, item.created_at))
               >= v_first_at - interval '1 hour'
         and exists (
           select 1
             from unnest(v_tokens) token
            where public.unaccent(lower(item.product_name))
                    like '%' || token || '%'
         )
       order by item.created_at
       limit 1;
      if v_item_id is null then
        return null;
      end if;
      v_used := v_used || v_item_id;
      v_item_id := null;
    end loop;
    return 'already_added';
  end if;

  return null;
end;
$function$;

-- Las tareas con un paso o un cambio de precio se ponen al día como las demás.
do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_settle_internal(uuid,uuid,uuid)'::regprocedure);
  v_from text := $a$                       in ('pago', 'otra')
                     or action.payload->'lineas' is not null)))$a$;
  v_to text := $b$                       in ('pago', 'otra', 'estado')
                     or action.payload->'lineas' is not null
                     or action.payload->'cambios' is not null)))$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'chat_review_settle_internal no tiene las líneas esperadas';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

CREATE OR REPLACE FUNCTION public.finish_chat_review(p_review_id uuid, p_result jsonb, p_usage jsonb, p_model text, p_cost_usd numeric, p_error_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_review public.chat_reviews%rowtype;
  v_customer_id uuid;
  v_action jsonb;
  v_action_id uuid;
  v_kind text;
  v_job_id uuid;
  v_evidence uuid[];
  v_lines jsonb;
  v_changes jsonb;
  v_change jsonb;
  v_line record;
  v_taken uuid[];
  v_step text;
  v_task_kind text;
  v_state text;
  v_saved integer := 0;
  v_dropped integer := 0;
  v_repeated integer := 0;
  v_applied integer := 0;
  v_done integer := 0;
begin
  if v_role <> 'service_role' then
    raise exception 'chat-review requiere service role'
      using errcode = '42501';
  end if;

  select * into v_review
    from public.chat_reviews review
   where review.id = p_review_id
     and review.state = 'running'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_running');
  end if;

  if p_error_code is not null then
    update public.chat_reviews review
       set state = 'failed',
           error_code = left(p_error_code, 80),
           usage = coalesce(p_usage, '{}'::jsonb),
           model = left(p_model, 80),
           cost_usd = p_cost_usd,
           lease_until = null,
           finished_at = clock_timestamp()
     where review.id = v_review.id;
    perform public.chat_review_notify_failure_internal(
      v_review.tenant_id, left(p_error_code, 80));
    return jsonb_build_object('ok', true, 'state', 'failed');
  end if;

  select binding.customer_id into v_customer_id
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  for v_action in
    select value
      from jsonb_array_elements(
        case when jsonb_typeof(p_result->'acciones') = 'array'
          then p_result->'acciones' else '[]'::jsonb end
      )
     limit 12
  loop
    v_kind := case v_action->>'tipo'
      when 'aprobacion_presupuesto' then 'quote_approval'
      when 'plazo' then 'deadline'
      when 'tarea' then 'task'
    end;

    -- La prueba tiene que ser un mensaje de esta conversación, de lo leído.
    select array_agg(m.id order by m.message_sequence) into v_evidence
      from public.messages m
     where m.tenant_id = v_review.tenant_id
       and m.conversation_id = v_review.conversation_id
       and m.message_sequence <= v_review.to_sequence
       and m.id::text in (
         select jsonb_array_elements_text(
           case when jsonb_typeof(v_action->'mensajes_evidencia') = 'array'
             then v_action->'mensajes_evidencia' else '[]'::jsonb end
         )
       );

    v_job_id := null;
    if nullif(btrim(v_action->>'trabajo'), '') is not null then
      select j.id into v_job_id
        from public.mechanic_jobs j
       where j.tenant_id = v_review.tenant_id
         and j.customer_id = v_customer_id
         and j.deleted_at is null
         and j.job_number = btrim(v_action->>'trabajo');
    end if;

    if v_kind is null
       or coalesce(cardinality(v_evidence), 0) = 0
       or nullif(btrim(v_action->>'cita'), '') is null
       or nullif(btrim(v_action->>'motivo'), '') is null
       or coalesce(v_action->>'seguridad', '') not in ('alta', 'media', 'baja')
       or (v_kind in ('quote_approval', 'deadline') and v_job_id is null)
       or (v_kind = 'deadline'
           and public.chat_review_local_time_internal(v_action->>'plazo')
                 is null)
       or (v_kind = 'task' and nullif(btrim(v_action->>'tarea_titulo'), '') is null)
    then
      v_dropped := v_dropped + 1;
      continue;
    end if;

    -- En qué paso está el trabajo, según lo que escribió el taller.
    v_step := case
      when v_kind = 'task' and v_job_id is not null and v_action->>'tarea_tipo' = 'estado' then
        case v_action->>'paso' when 'terminar' then 'finish' when 'no_acepto' then 'decline' when 'empezar' then 'start'
          when 'falta_repuesto' then 'missing_part' when 'pausar' then 'pause' when 'entregado' then 'deliver' end
      end;

    -- Lo mismo, del mismo mensaje y para el mismo trabajo, ya se propuso en
    -- otra revisión: no se repite (ni vuelve lo que alguien deshizo). Un mismo
    -- mensaje puede decir dos cosas: que está lista y que cuesta más.
    if exists (
      select 1
        from public.chat_review_actions previous
       where previous.tenant_id = v_review.tenant_id
         and previous.conversation_id = v_review.conversation_id
         and previous.review_id <> v_review.id
         and previous.kind = v_kind
         and previous.job_id is not distinct from v_job_id
         and previous.payload->>'paso' is not distinct from v_step
         and previous.evidence_message_ids && v_evidence
    ) then
      v_repeated := v_repeated + 1;
      continue;
    end if;

    -- Las líneas de un adicional: nombre, cantidad y precio unitario. Sólo
    -- con trabajo, y sólo las que se entienden.
    v_lines := null;
    if v_kind = 'task' and v_job_id is not null
       and jsonb_typeof(v_action->'lineas') = 'array' then
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'nombre', left(btrim(line.value->>'nombre'), 160),
               'cantidad', (line.value->>'cantidad')::numeric,
               'precio', round((line.value->>'precio')::numeric),
               'sku', nullif(left(btrim(coalesce(line.value->>'sku', '')), 80), '')
             )) order by line.ordinality)
        into v_lines
        from jsonb_array_elements(v_action->'lineas')
               with ordinality as line(value, ordinality)
       where line.ordinality <= 8
         and jsonb_typeof(line.value) = 'object'
         and nullif(btrim(line.value->>'nombre'), '') is not null
         and case
               when coalesce(line.value->>'cantidad', '')
                      ~ '^\d{1,2}(\.\d{1,2})?$'
               then (line.value->>'cantidad')::numeric > 0
               else false
             end
         and coalesce(line.value->>'precio', '') ~ '^\d{1,8}(\.\d{1,2})?$';
    end if;
    -- El precio nuevo de una línea que ya está no es otra línea: agregarla la
    -- cobraría dos veces.
    v_changes := null;
    if v_action->>'tarea_tipo' = 'cambio' and v_lines is not null then
      v_changes := '[]'::jsonb;
      v_taken := '{}';
      for v_change in select value from jsonb_array_elements(v_lines)
      loop
        select line.* into v_line
          from public.chat_review_named_line_internal(v_review.tenant_id, v_job_id, v_change->>'nombre', v_taken) line;
        if found then
          v_taken := v_taken || v_line.id;
          v_change := v_change || jsonb_build_object('linea', v_line.id, 'antes', round(v_line.unit_price));
        end if;
        v_changes := v_changes || v_change;
      end loop;
      v_lines := null;
    end if;
    v_task_kind := case
      when v_kind <> 'task' then null
      when v_step is not null then 'estado'
      when v_changes is not null then 'cambio'
      when v_lines is not null then 'adicional'
      when v_action->>'tarea_tipo' = 'pago' then 'pago'
      else 'otra' end;

    insert into public.chat_review_actions (
      tenant_id, review_id, conversation_id, job_id, kind, confidence,
      quote, reason, evidence_message_ids, payload, state
    ) values (
      v_review.tenant_id,
      v_review.id,
      v_review.conversation_id,
      v_job_id,
      v_kind,
      v_action->>'seguridad',
      left(btrim(v_action->>'cita'), 600),
      left(btrim(v_action->>'motivo'), 900),
      v_evidence[1:10],
      jsonb_strip_nulls(jsonb_build_object(
        'plazo', case when v_kind = 'deadline' then v_action->>'plazo' end,
        'plazo_acordado', case when v_kind = 'deadline'
          then nullif(left(btrim(v_action->>'plazo_acordado'), 200), '') end,
        'tarea_titulo', case when v_kind = 'task'
          then left(btrim(v_action->>'tarea_titulo'), 200) end,
        'tarea_detalle', case when v_kind = 'task'
          then nullif(left(btrim(v_action->>'tarea_detalle'), 1000), '') end,
        'tarea_vence', case when v_kind = 'task'
          and public.chat_review_local_time_internal(
                (v_action->>'tarea_vence') || ' 18:00') is not null
          then v_action->>'tarea_vence' end,
        'tarea_tipo', v_task_kind,
        'monto', case
          when v_task_kind = 'pago'
           and coalesce(v_action->>'monto', '') ~ '^\d{1,9}(\.\d{1,2})?$'
           and (v_action->>'monto')::numeric > 0
          then round((v_action->>'monto')::numeric) end,
        'lineas', case when v_step is null then v_lines end,
        'cambios', case when v_step is null then v_changes end,
        'paso', v_step,
        -- Lo que Claude comprobó en el ERP antes de proponerlo.
        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )),
      'proposed'
    )
    returning id into v_action_id;
    v_saved := v_saved + 1;

    -- La base comprueba lo mismo por su cuenta: lo que ya está hecho queda
    -- descartado con su motivo, en sombra o actuando.
    v_state := public.chat_review_settle_action_internal(v_action_id);
    if v_state = 'skipped' then
      v_done := v_done + 1;
    elsif v_review.mode = 'act' then
      v_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_state = 'applied' then
        v_applied := v_applied + 1;
      elsif v_state = 'skipped' then
        v_done := v_done + 1;
      end if;
    end if;
  end loop;

  update public.chat_reviews review
     set state = 'done',
         summary = nullif(left(btrim(coalesce(p_result->>'resumen', '')), 600), ''),
         usage = coalesce(p_usage, '{}'::jsonb)
           || jsonb_build_object('acciones_guardadas', v_saved,
                                 'acciones_descartadas', v_dropped,
                                 'acciones_repetidas', v_repeated,
                                 'acciones_aplicadas', v_applied,
                                 'acciones_ya_hechas', v_done),
         model = left(p_model, 80),
         cost_usd = p_cost_usd,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.id = v_review.id;

  perform public.chat_review_notify_internal(v_review.id);

  return jsonb_build_object('ok', true, 'state', 'done',
                            'saved', v_saved, 'dropped', v_dropped,
                            'applied', v_applied, 'already_done', v_done);
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_apply_action_internal(p_action_id uuid, p_actor uuid, p_auto boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_target public.job_statuses%rowtype;
  v_customer_id uuid;
  v_deadline timestamptz;
  v_due timestamptz;
  v_task_id uuid;
  v_before jsonb := null;
  v_result jsonb := '{}'::jsonb;
  v_state text := 'applied';
  v_closed boolean := false;
  v_waiting boolean := false;
  v_moves boolean := false;
  v_already boolean := false;
  v_already_channel text;
  v_error text;
begin
  -- Antes de nada, lo que el ERP muestra hoy: lo que ya está hecho no se
  -- aplica, lo pida Claude o una persona.
  if public.chat_review_settle_action_internal(p_action_id) = 'skipped' then
    return 'skipped';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;
  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;

  -- Sin tomar la fila del trabajo: el cambio de estado canónico toma primero
  -- la factura y después el trabajo, y tomarlo aquí antes invertiría ese
  -- orden frente a un pago que se esté registrando.
  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
    v_closed := coalesce(
      v_job.status in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'),
      false);
  end if;

  begin
    if v_action.kind = 'quote_approval' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_target := public.chat_review_approved_status_internal(
        v_action.tenant_id);
      v_waiting := upper(btrim(v_job.status)) = any (
        public.chat_review_waiting_statuses_internal(v_action.tenant_id));
      -- Claude mueve solo un trabajo que espera el sí. Uno que todavía no
      -- parte y está en otro estado (diagnóstico, pendiente) lo mueve una
      -- persona, al aplicar.
      v_moves := v_target.id is not null
        and v_job.status_id is distinct from v_target.id
        and (v_waiting or not p_auto);
      -- Ya consta: el trabajo tiene una aprobación vigente, por cualquier
      -- canal (el botón, el mesón, este mismo sí desde otro mensaje). B1.2.
      select approval.channel into v_already_channel
        from public.mechanic_job_approvals approval
       where approval.tenant_id = v_action.tenant_id
         and approval.job_id = v_job.id
         and approval.undone_at is null
       order by approval.approved_at desc, approval.created_at desc
       limit 1;
      v_already := v_already_channel is not null;
      -- Ya consta y no hay adónde moverlo: nada que hacer. Un trabajo que
      -- el cliente aprobó con el botón y sigue fuera de la espera sin haber
      -- partido queda para una persona, igual que cualquier otro.
      if v_already and not v_moves and (v_waiting or not p_auto) then
        v_state := 'skipped';
        v_result := jsonb_build_object('skip_reason', 'already_approved');
      elsif p_auto and (
              v_action.confidence <> 'alta'
              or v_closed
              or not v_waiting
              or coalesce(v_job.quotation_status, 'pending')
                   not in ('pending', 'approved')
            ) then
        return 'proposed';
      else
        v_before := jsonb_build_object(
          'status', v_job.status,
          'status_id', v_job.status_id
        );
        if v_moves then
          perform public.transition_mechanic_job_status(
            v_job.id, v_target.id,
            'chat-review-approval:' || v_action.id::text);
        end if;
        -- El sí escrito queda como hecho; su línea del historial la escribe
        -- el comando de la aprobación (B1.2).
        if not v_already then
          perform public.chat_review_register_approval_internal(
            v_action.id, p_actor, 'quote', 'chat-review:');
        end if;
        v_result := jsonb_strip_nulls(jsonb_build_object(
          'total', public.workshop_notice_quote_total_internal(v_job),
          'job_status', v_job.status,
          'moved_to', case when v_moves then upper(btrim(v_target.code)) end,
          'moved_to_id', case when v_moves then v_target.id end,
          'moved_to_name', case when v_moves then v_target.name end,
          'by_button', case when v_already_channel = 'whatsapp_button'
            then true end,
          'already_channel', v_already_channel
        ));
      end if;

    elsif v_action.kind = 'deadline' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_deadline := public.chat_review_local_time_internal(
        v_action.payload->>'plazo');
      if v_deadline is null then
        raise exception 'La fecha de entrega no se entiende.';
      end if;
      if p_auto and v_action.confidence not in ('alta', 'media') then
        return 'proposed';
      end if;
      v_before := jsonb_build_object('deadline', v_job.deadline);
      update public.mechanic_jobs job
         set deadline = v_deadline
       where job.id = v_job.id
         and job.tenant_id = v_action.tenant_id;
      v_result := jsonb_build_object('deadline', v_deadline);

    elsif v_action.kind = 'task' then
      -- Mover la tabla o cambiar un precio tiene su botón en «Hoy»: una tarea
      -- aparte sería lo mismo dos veces.
      if p_auto and (v_action.payload->>'paso' is not null or v_action.payload->'cambios' is not null) then
        return 'proposed';
      end if;
      -- Un adicional o un pago de un trabajo ya cerrado no se arregla con
      -- una tarea más: lo mira una persona.
      if p_auto and (
           v_action.confidence not in ('alta', 'media')
           or (v_closed and (v_action.payload->'lineas' is not null
                             or v_action.payload->>'tarea_tipo' = 'pago'))
         ) then
        return 'proposed';
      end if;
      -- Una tarea tiene un solo contexto: el trabajo, o el cliente cuando no
      -- hay trabajo.
      if v_job.id is null then
        select binding.customer_id into v_customer_id
          from public.whatsapp_conversation_bindings binding
         where binding.tenant_id = v_action.tenant_id
           and binding.conversation_id = v_action.conversation_id
           and binding.customer_id is not null
         order by binding.last_inbound_at desc nulls last
         limit 1;
      end if;
      v_due := public.chat_review_local_time_internal(
        (v_action.payload->>'tarea_vence') || ' 18:00');
      insert into public.smart_tasks (
        tenant_id, title, description, task_kind, visibility, status,
        priority, due_date, created_by, linked_job_id, linked_customer_id
      ) values (
        v_action.tenant_id,
        left(v_action.payload->>'tarea_titulo', 200),
        left(concat_ws(
          E'\n\n',
          nullif(v_action.payload->>'tarea_detalle', ''),
          'Del chat de WhatsApp: «' || v_action.quote || '»',
          'En el ERP: ' || nullif(v_action.payload->>'erp', ''),
          'La dejó Claude al leer el chat.'
        ), 2000),
        'task',
        'team',
        'pending',
        'normal',
        v_due,
        p_actor,
        v_job.id,
        v_customer_id
      )
      returning id into v_task_id;
      v_result := jsonb_build_object('task_id', v_task_id);

    else
      raise exception 'Tipo de acción desconocido.';
    end if;
  exception
    when others then
      get stacked diagnostics v_error = message_text;
      update public.chat_review_actions action
         set state = 'failed',
             apply_error = left(v_error, 400)
       where action.id = v_action.id;
      return 'failed';
  end;

  update public.chat_review_actions action
     set state = v_state,
         applied_at = case when v_state = 'applied'
           then clock_timestamp() end,
         applied_by = case when v_state = 'applied' then p_actor end,
         applied_auto = v_state = 'applied' and p_auto,
         dismissed_at = case when v_state = 'skipped'
           then clock_timestamp() end,
         before = v_before,
         result = v_result,
         apply_error = null
   where action.id = v_action.id;
  return v_state;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_action_command_v1(p_tenant_id uuid, p_action_id uuid, p_command text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_action public.chat_review_actions%rowtype;
  v_task public.smart_tasks%rowtype;
begin
  if v_actor is null
     or not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
     and action.tenant_id = p_tenant_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;

  if p_command = 'apply' then
    perform public.chat_review_apply_action_internal(v_action.id, v_actor, false);

  elsif p_command = 'dismiss' then
    update public.chat_review_actions action
       set state = 'skipped',
           dismissed_at = clock_timestamp(),
           dismissed_by = v_actor
     where action.id = v_action.id
       and action.state in ('proposed', 'failed');

  elsif p_command = 'undo' then
    perform public.chat_review_undo_action_internal(v_action.id, v_actor);

  elsif p_command = 'reopen_for_lines' then
    -- El adicional va a un trabajo cuyo presupuesto el cliente ya aprobó con
    -- el botón: sus líneas están cerradas. Se reabre por el comando canónico,
    -- con el motivo, para que el mecánico las agregue; al guardarlas
    -- («lines_added») vuelve a quedar aprobado.
    -- Sirve también con la propuesta que nadie aceptó aparte: sigue propuesta
    -- hasta que se guarden sus líneas.
    if v_action.kind <> 'task' or v_action.state not in ('proposed', 'applied')
       or coalesce(v_action.payload->'lineas', v_action.payload->'cambios') is null or v_action.job_id is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if exists (
      select 1
        from public.mechanic_jobs job
       where job.id = v_action.job_id
         and job.tenant_id = p_tenant_id
         and job.deleted_at is null
         and job.workflow_kind = 'quotation'
         and job.quotation_status = 'approved'
    ) then
      perform public.transition_mechanic_job_quotation(
        v_action.job_id,
        'pending',
        left('Adicional acordado por WhatsApp: «' || v_action.quote || '»', 500),
        md5('chat-review-lines-reopen:' || v_action.id::text)::uuid
      );
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'reopened_for_lines_at', clock_timestamp(),
               'reopened_for_lines_by', v_actor)
       where action.id = v_action.id;
    end if;

  elsif p_command = 'lines_added' then
    -- El mecánico guardó en el trabajo las líneas del adicional: la tarea
    -- queda hecha, y un presupuesto que se reabrió para eso vuelve a quedar
    -- aprobado, con lo que el cliente aceptó por chat.
    if v_action.kind <> 'task' or v_action.state not in ('proposed', 'applied')
       or coalesce(v_action.payload->'lineas', v_action.payload->'cambios') is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if v_action.state = 'proposed' then
      -- Guardar sus líneas es aceptarla: queda registrada sin crear una tarea
      -- que ya está hecha.
      update public.chat_review_actions action
         set state = 'applied',
             applied_at = clock_timestamp(),
             applied_by = v_actor,
             applied_auto = false
       where action.id = v_action.id
      returning * into v_action;
    end if;
    if v_action.result->>'lines_added_at' is null then
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'lines_added_at', clock_timestamp(),
               'lines_added_by', v_actor)
       where action.id = v_action.id;
      -- B1.2: el adicional que el cliente aceptó por escrito queda como
      -- aprobación del cambio, con el total de hoy (ya con las líneas). Si
      -- no se pudo anotar, las líneas quedan igual.
      if v_action.job_id is not null then
        begin
          perform public.chat_review_register_approval_internal(
            v_action.id, v_actor, 'change', 'chat-review-lines:');
        exception
          when others then
            raise warning 'mechanic_job_approval_not_recorded action=% error=%',
              v_action.id, sqlerrm;
        end;
      end if;
      if v_action.result->>'reopened_for_lines_at' is not null and exists (
        select 1
          from public.mechanic_jobs job
         where job.id = v_action.job_id
           and job.tenant_id = p_tenant_id
           and job.deleted_at is null
           and job.workflow_kind = 'quotation'
           and job.quotation_status = 'pending'
      ) then
        perform public.transition_mechanic_job_quotation(
          v_action.job_id,
          'approved',
          left('Adicional aceptado por escrito en WhatsApp: «'
               || v_action.quote || '»', 500),
          md5('chat-review-lines-approve:' || v_action.id::text)::uuid
        );
      end if;
      select * into v_task
        from public.smart_tasks task
       where task.tenant_id = p_tenant_id
         and task.id::text = v_action.result->>'task_id'
       for update;
      if found and v_task.status in ('pending', 'in_progress', 'blocked') then
        update public.smart_tasks task
           set status = 'completed'
         where task.id = v_task.id
           and task.tenant_id = p_tenant_id;
      end if;
    end if;

  else
    raise exception 'chat_review_invalid_command' using errcode = '22023';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id;
  return jsonb_build_object(
    'item', public.chat_review_action_json_internal(v_action));
end;
$function$;

CREATE OR REPLACE FUNCTION public.dispatch_chat_reviews(p_conversation_ids uuid[] DEFAULT NULL::uuid[], p_force boolean DEFAULT false, p_restart boolean DEFAULT false)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_local timestamp := clock_timestamp() at time zone 'America/Santiago';
  v_row record;
  v_token text;
  v_review_id uuid;
  v_mode text;
  v_count integer := 0;
begin
  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;
  if not found then
    return 0;
  end if;
  -- Volver a leer desde el principio es a mano y conversación por
  -- conversación: nunca un barrido.
  if p_restart and (not p_force or p_conversation_ids is null) then
    raise exception 'chat_review_restart_needs_force_and_conversations'
      using errcode = '22023';
  end if;

  -- Cada vuelta de la agenda, a cualquier hora y con la revisión encendida o
  -- no: lo que Claude dejó pendiente se pone al día con el ERP.
  if not p_force then
    perform public.chat_review_settle_internal(pending.tenant_id)
       from (
         select distinct action.tenant_id
           from public.chat_review_actions action
          where action.state in ('proposed', 'applied')
            and action.created_at > clock_timestamp() - interval '60 days'
       ) pending;
  end if;

  -- La agenda sólo corre encendida y en horario de atención. Forzar (para
  -- revisar a mano unas conversaciones) se salta el interruptor, el horario y
  -- la calma, pero nunca el boleto ni la validación.
  if not p_force and (
       not v_runtime.enabled
       or extract(hour from v_local) < 9
       or extract(hour from v_local) >= 21
     ) then
    return 0;
  end if;

  -- Una revisión que no terminó en su plazo se da por fallida, para que la
  -- conversación vuelva a la fila.
  update public.chat_reviews review
     set state = 'failed',
         error_code = coalesce(review.error_code, 'timeout'),
         token_hash = null,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.state in ('dispatched', 'running')
     and review.lease_until < clock_timestamp();

  for v_row in
    select binding.tenant_id,
           binding.conversation_id,
           last_message.max_sequence,
           case when p_restart then 0
                else coalesce(previous.to_sequence, old.before_sequence, 0)
           end as from_sequence,
           public.chat_review_tenant_mode_internal(binding.tenant_id)
             as tenant_mode
      from (
        select distinct on (b.conversation_id)
               b.tenant_id, b.conversation_id, b.customer_id
          from public.whatsapp_conversation_bindings b
         where b.customer_id is not null
           and (p_conversation_ids is null
                or b.conversation_id = any (p_conversation_ids))
         order by b.conversation_id, b.last_inbound_at desc nulls last
      ) binding
      join lateral (
        select max(m.message_sequence) as max_sequence,
               max(m.created_at) as last_at,
               max(m.message_sequence)
                 filter (where m.message_direction = 'inbound')
                 as max_inbound_sequence
          from public.messages m
         where m.tenant_id = binding.tenant_id
           and m.conversation_id = binding.conversation_id
      ) last_message on true
      left join lateral (
        select review.to_sequence
          from public.chat_reviews review
         where review.tenant_id = binding.tenant_id
           and review.conversation_id = binding.conversation_id
           and review.state = 'done'
         order by review.to_sequence desc
         limit 1
      ) previous on true
      -- Una conversación que se lee por primera vez parte en sus últimas dos
      -- semanas: lo anterior es contexto, no algo que registrar hoy.
      left join lateral (
        select max(m.message_sequence) as before_sequence
          from public.messages m
         where m.tenant_id = binding.tenant_id
           and m.conversation_id = binding.conversation_id
           and m.created_at < clock_timestamp() - interval '14 days'
      ) old on true
     where (last_message.max_inbound_sequence
             > case when p_restart then 0
                    else coalesce(previous.to_sequence, old.before_sequence, 0)
               end
            -- O escribió alguien del taller, y ese cliente tiene un trabajo: «ya
            -- está lista» también mueve la tabla (20261217040000).
            or (exists (
                  select 1
                    from public.messages said
                   where said.tenant_id = binding.tenant_id
                     and said.conversation_id = binding.conversation_id
                     and said.message_direction = 'outbound'
                     and coalesce(said.type, 'text') <> 'system'
                     and said.message_sequence > coalesce(previous.to_sequence, old.before_sequence, 0)
                     and not public.chat_after_hours_is_automatic_internal(said.metadata))
                and exists (
                  select 1
                    from public.mechanic_jobs job
                   where job.tenant_id = binding.tenant_id
                     and job.customer_id = binding.customer_id
                     and job.deleted_at is null
                     and job.status not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'))))
       and (p_force
            or public.chat_review_tenant_mode_internal(binding.tenant_id)
                 in ('shadow', 'act'))
       and (p_force
            or last_message.last_at < clock_timestamp()
                 - make_interval(mins => v_runtime.quiet_minutes))
       and not exists (
         select 1
           from public.chat_reviews open_review
          where open_review.conversation_id = binding.conversation_id
            and open_review.state in ('dispatched', 'running')
       )
       -- Tras una falla (sin saldo, proveedor caído) se espera media hora
       -- antes de reintentar la misma conversación.
       and (p_force or not exists (
         select 1
           from public.chat_reviews failed_review
          where failed_review.tenant_id = binding.tenant_id
            and failed_review.conversation_id = binding.conversation_id
            and failed_review.state = 'failed'
            and failed_review.finished_at
                  > clock_timestamp() - interval '30 minutes'
       ))
     order by last_message.last_at
     limit case when p_force then 30 else v_runtime.max_per_run end
  loop
    -- Una revisión forzada en un taller apagado sólo propone.
    v_mode := case when v_row.tenant_mode = 'act' then 'act' else 'shadow' end;
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.chat_reviews (
      tenant_id, conversation_id, mode, state, token_hash, lease_until,
      from_sequence, to_sequence
    ) values (
      v_row.tenant_id,
      v_row.conversation_id,
      v_mode,
      'dispatched',
      encode(extensions.digest(v_token, 'sha256'), 'hex'),
      clock_timestamp() + interval '2 minutes',
      least(v_row.from_sequence, v_row.max_sequence),
      v_row.max_sequence
    )
    returning id into v_review_id;

    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('review_id', v_review_id, 'token', v_token),
      timeout_milliseconds := 10000
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- Un reclamo no espera a que haya tiempo.
create function public.chat_review_is_complaint_internal(p_payload jsonb, p_quote text)
returns boolean
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select lower(concat_ws(' ', p_payload->>'tarea_titulo', p_payload->>'tarea_detalle', p_quote)) ~ '(reclam|sernac|devoluci|reembols)'
      or lower(coalesce(p_payload->>'tarea_titulo', '')) ~ 'garant'
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_chats_internal(p_tenant_id uuid, p_now timestamp with time zone)
 RETURNS TABLE(conversation_id uuid, channel text, customer_id uuid, contact_name text, last_at timestamp with time zone, last_text text, last_from_customer boolean, answered_sequence bigint, asked_at timestamp with time zone, asked_text text, waits_answer boolean, promised boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select conv.id, conv.channel, wa.customer_id, coalesce(wa.contact_name, meta.contact_name, meta.username),
         last.created_at, last.content, coalesce(last.message_direction = 'inbound', false),
         coalesce(person.message_sequence, 0), asked.created_at, asked.content,
         asked.message_sequence is not null
           and (conv.resolved_at is null or conv.resolved_at < asked.created_at)
           and (coalesce(night.promised, false)
                or exists (select 1 from public.chat_review_actions action
                            where action.tenant_id = p_tenant_id and action.conversation_id = conv.id
                              and action.state = 'proposed' and action.created_at > p_now - interval '21 days'
                              -- Algo que contestarle, o un reclamo. «Avisar si llega la
                              -- pieza» es un pendiente, no un mensaje sin responder.
                              and (public.chat_review_task_closes_with_internal(action.payload) = 'reply'
                                   or public.chat_review_is_complaint_internal(action.payload, action.quote)))
                -- Claude ya leyó ese mensaje y no dejó nada pendiente: no hay
                -- qué contestar.
                or not (coalesce(night.answered, false)
                        or exists (select 1 from public.chat_reviews review
                                    where review.tenant_id = p_tenant_id and review.conversation_id = conv.id
                                      and review.state = 'done' and review.to_sequence >= asked.message_sequence))),
         coalesce(night.promised, false)
    from public.conversations conv
    left join lateral (
      select b.customer_id, b.contact_name, b.supplier_contact_id
        from public.whatsapp_conversation_bindings b
       where b.conversation_id = conv.id and b.tenant_id = p_tenant_id
       order by b.last_inbound_at desc nulls last
       limit 1) wa on true
    left join lateral (
      select b.contact_name, b.username
        from public.meta_conversation_bindings b
       where b.conversation_id = conv.id and b.tenant_id = p_tenant_id
       limit 1) meta on true
    join lateral (
      select m.created_at, m.content, m.message_direction
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and coalesce(m.type, 'text') <> 'system'
       order by m.message_sequence desc nulls last
       limit 1) last on true
    left join lateral (
      select m.message_sequence
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and m.message_direction = 'outbound'
         and coalesce(m.type, 'text') <> 'system' and not public.chat_after_hours_is_automatic_internal(m.metadata)
       order by m.message_sequence desc nulls last
       limit 1) person on true
    left join lateral (
      -- Lo último que preguntó desde que le contestó una persona. Un «gracias»
      -- después de la pregunta no la borra.
      select m.message_sequence, m.created_at, m.content
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and m.message_direction = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0) and m.created_at > p_now - interval '6 days'
         and not public.chat_after_hours_is_tap_internal(m.metadata)
         and public.agent_today_is_question_internal(m.content)
       order by m.message_sequence desc nulls last
       limit 1) asked on true
    left join lateral (
      select bool_or(reply.state = 'sent' and reply.kind = 'persona') as promised,
             bool_or((reply.state = 'sent' and reply.kind is distinct from 'persona')
                     or reply.skip_reason = 'nada_que_responder') as answered
        from public.chat_after_hours_replies reply
       where reply.tenant_id = p_tenant_id and reply.conversation_id = conv.id and not reply.replay
         and reply.to_sequence >= asked.message_sequence) night on true
   where conv.tenant_id = p_tenant_id and conv.type = 'support' and conv.counterparty_type = 'customer'
     and conv.status in ('pending', 'active') and wa.supplier_contact_id is null
     and conv.last_message_at > p_now - interval '60 days'
$function$;

-- ---------------------------------------------------------------------------
-- 2. «Hoy»
-- ---------------------------------------------------------------------------

create function public.agent_today_ask_internal(p_id uuid, p_payload jsonb, p_quote text, p_at timestamptz)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select case when p_id is not null then jsonb_strip_nulls(jsonb_build_object(
    'id', p_id, 'title', p_payload->>'tarea_titulo', 'detail', p_payload->>'tarea_detalle', 'type', p_payload->>'tarea_tipo',
    'due', p_payload->>'tarea_vence', 'lines', nullif(p_payload->'lineas', '[]'::jsonb), 'changes', nullif(p_payload->'cambios', '[]'::jsonb),
    'quote', left(p_quote, 240), 'at', p_at)) end
$function$;

-- Los trabajos, los chats, lo que leyó Claude y quién viene. Cada trabajo sale
-- una sola vez, con la primera línea que le calza; lo que Claude leyó y pide otra
-- cosa va en su propia fila.
CREATE OR REPLACE FUNCTION public.agent_today_work_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), active as (
    select a.job_id, a.job_number, a.intake_kind, a.deadline
      from public.workshop_active_jobs_internal_v1(p_tenant_id) a
  ), plans as (
    select p.job_id, p.plan
      from public.mechanic_job_step_plans_internal(
             p_tenant_id, coalesce((select array_agg(job_id) from active), '{}'::uuid[])) p
  ), chats as materialized (
    select * from public.agent_today_chats_internal(p_tenant_id, p_now)
  ), asks as materialized (
    -- Lo que Claude leyó en un chat y todavía nadie resolvió.
    select action.id, action.kind, action.job_id, action.conversation_id, action.payload, action.quote, action.created_at,
           jsonb_typeof(coalesce(nullif(action.payload->'lineas', '[]'::jsonb), nullif(action.payload->'cambios', '[]'::jsonb)))
             is not distinct from 'array' as has_lines,
           -- En qué paso está el trabajo según el chat. El sí escrito a un
           -- presupuesto también es un paso.
           case when action.kind = 'quote_approval' then 'approve' else action.payload->>'paso' end as step,
           public.chat_review_task_closes_with_internal(action.payload) as closes_with,
           public.chat_review_is_complaint_internal(action.payload, action.quote) as complaint,
           told.at as told_at, told.item as told
      from public.chat_review_actions action
      left join lateral (
        select m.created_at as at, jsonb_strip_nulls(jsonb_build_object('at', m.created_at, 'from_customer', m.message_direction = 'inbound',
                 'by', case when m.message_direction = 'outbound'
                   then nullif(split_part(btrim(coalesce(public.erp_actor_display_name(m.sender_id, m.tenant_id), '')), ' ', 1), '') end)) as item
          from public.messages m
         where m.tenant_id = p_tenant_id
           and m.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)) told on true
     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized (
    select visit.*, (visit.expected_from at time zone zone.z)::date = (p_now at time zone zone.z)::date as today,
           jsonb_strip_nulls(jsonb_build_object('id', visit.id, 'from', visit.expected_from, 'to', visit.expected_to,
             'purpose', visit.purpose, 'said', visit.said, 'said_at', visit.said_at)) as item
      from public.customer_visits visit cross join zone
     where visit.tenant_id = p_tenant_id and visit.replaced_at is null
       and (visit.expected_to at time zone zone.z)::date >= (p_now at time zone zone.z)::date
       and visit.expected_from < p_now + interval '8 days'
  ), jobs as materialized (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
           -- Como se llama en la tabla de este taller.
           (select status.name from public.job_statuses status
             where status.id = job.status_id and status.tenant_id = p_tenant_id) as status_name,
           plans.plan#>>'{steps,0,code}' as step,
           coalesce((plans.plan->>'balance')::numeric, 0) as balance,
           coalesce((plans.plan->>'total')::numeric, 0) as total,
           customer.id as customer_id, customer.name as customer_name,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike,
           chat.conversation_id, chat.last_at as chat_at, chat.last_text, chat.last_from_customer, chat.channel,
           chat.answered_sequence, chat.asked_at, chat.asked_text, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(chat.promised, false) as promised, job.status_updated_at,
           (plans.plan#>>'{facts,finished_at}')::timestamptz as finished_at,
           (plans.plan#>>'{facts,received_at}')::timestamptz as received_at,
           (plans.plan#>>'{facts,queued_at}')::timestamptz as queued_at,
           (plans.plan->>'quote_sent_at')::timestamptz as quote_sent_at,
           lines.id as lines_id, lines.created_at as lines_at,
           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at) as lines_item,
           public.agent_today_ask_internal(reply.id, reply.payload, reply.quote, reply.created_at) as reply_item,
           public.agent_today_ask_internal(quoting.id, quoting.payload, quoting.quote, quoting.created_at) as quoting_item,
           said.id as said_id, said.step as said_step, said.told_at as said_at,
           public.agent_today_ask_internal(said.id, said.payload, said.quote, said.created_at) as said_ask,
           case when said.id is not null then coalesce(said.told, '{}'::jsonb)
             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.has_lines order by a.created_at desc limit 1) lines on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and (a.closes_with = 'reply' or a.complaint) order by a.created_at desc limit 1) reply on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and a.closes_with = 'quote' order by a.created_at desc limit 1) quoting on true
      left join lateral (
        -- El chat va más adelante que la tabla, y nadie movió el trabajo desde
        -- que Claude lo leyó.
        select a.* from asks a where a.job_id = active.job_id and a.step is not null
           and public.chat_review_step_pending_internal(job, a.step)
           and coalesce(job.status_updated_at, job.created_at) <= a.created_at
         order by a.created_at desc limit 1) said on true
      left join lateral (
        -- Quien viene a dejar otra bici no viene por este trabajo.
        select v.id, v.expected_from, v.today, v.item from visits v
         where v.job_id = active.job_id
            or (v.job_id is null and v.customer_id = job.customer_id and v.purpose <> 'dropoff')
         order by v.expected_from limit 1) visit on true
  ), picked as materialized (
    select jobs.job_id, pick.place, pick.kind, pick.grp, pick.rank, pick.sort_at
      from jobs
      cross join lateral (
        select v.place, v.kind, v.grp, v.rank, v.sort_at
          from (values
            -- Lo acordado en el chat con líneas que el trabajo no tiene, o con
            -- otro precio.
            (1, 'job_lines', 'first', 10, jobs.lines_at, jobs.lines_id is not null),
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),
            -- El taller ya lo dijo en el chat y falta en la tabla. Va con el tipo
            -- de siempre para las versiones que no conocen `said`.
            (3, case jobs.stage when 'taller' then 'job_workshop' when 'recepcion' then 'job_diagnose' when 'para_retirar' then 'job_pickup'
                  else case when jobs.visit_today then 'visit' else 'ask' end end,
                case when jobs.visit_today then 'pickup' else 'first' end, case when jobs.visit_today then 4 else 12 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.said_at),
                jobs.said_step in ('finish', 'decline', 'deliver', 'approve')),
            (4, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null))),
            -- Terminada, y quedó de venir o se conversó hace poco.
            (5, 'job_pickup', 'pickup', case when jobs.visit_today then 5 when jobs.visit_id is null then 10 else 30 end,
                jobs.visit_from,
                jobs.stage = 'para_retirar'
                and (jobs.visit_id is not null or jobs.chat_at > p_now - interval '72 hours')),
            -- Primero la que vienen a buscar hoy, después la prometida, después
            -- la que ya está en curso.
            (6, 'job_workshop', 'workshop', case when jobs.visit_today then 2
                                                 when jobs.deadline < p_now + interval '1 day' then 5
                                                 when jobs.status_code = 'EN_CURSO' then 10 else 20 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.deadline, jobs.queued_at, jobs.received_at),
                jobs.stage = 'taller' and jobs.status_code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS')),
            (7, 'job_diagnose', 'workshop', case when jobs.visit_today then 3 else 60 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.received_at),
                jobs.stage = 'recepcion' and coalesce(jobs.intake_kind, '') in ('bike', 'component')
                and jobs.quote_sent_at is null),
            -- Viene hoy por un trabajo que ninguna regla de arriba muestra.
            (8, 'visit', 'pickup', 5, jobs.visit_from, jobs.visit_today),
            (9, 'job_unclaimed', 'calm', 20, jobs.finished_at, jobs.stage = 'para_retirar'),
            (10, 'job_paused', 'calm', 30, jobs.status_updated_at,
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),
            (11, 'job_no_answer', 'calm', 40, jobs.quote_sent_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at < p_now - interval '4 days'
                and coalesce(jobs.chat_at, jobs.quote_sent_at) < p_now - interval '3 days'),
            (12, 'job_open_quote', 'calm', 50, jobs.received_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at is null
                and jobs.received_at < p_now - interval '10 days')
          ) v(place, kind, grp, rank, sort_at, applies)
         where v.applies
         order by v.place
         limit 1) pick
  )
  select case
           -- Desde que contestó una persona: más mensajes del cliente son la
           -- misma cosa por hacer.
           when picked.place = 2 then 'job:' || jobs.job_id || ':reply:' || jobs.answered_sequence
           when picked.place = 1 then 'ask:' || jobs.lines_id
           when picked.place = 3 then 'ask:' || jobs.said_id
           when picked.place = 8 then 'visit:' || jobs.visit_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case when picked.place = 2 then jobs.asked_at when picked.place in (1, 3) then null
              when picked.place = 8 then (jobs.visit_item->>'said_at')::timestamptz else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
             'stage', jobs.stage, 'status', jobs.status_code, 'status_name', jobs.status_name, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case picked.kind
               when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'said', jobs.said_item,
           'chat', case
             when picked.place = 2 then jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case picked.place when 1 then jobs.lines_item when 2 then jobs.reply_item when 3 then jobs.said_ask
                                    when 4 then coalesce(jobs.quoting_item, jobs.reply_item) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo. Si Claude ya leyó qué pide, va
  -- con ese título.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'ask', (select public.agent_today_ask_internal(a.id, a.payload, a.quote, a.created_at) from asks a
                    where a.conversation_id = c.conversation_id and a.kind = 'task' and (a.closes_with = 'reply' or a.complaint)
                    order by a.created_at desc limit 1),
           'chat', jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
   where c.waits_answer
     and not exists (select 1 from jobs where jobs.conversation_id = c.conversation_id)

  union all
  -- Quien quedó de venir hoy y no es por un trabajo que ya está en la lista.
  select 'visit:' || v.id, 'visit', 'pickup', 'shop', 5::numeric, v.expected_from, v.said_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', v.customer_id, 'name', coalesce(customer.name, c.contact_name)),
           'conversation_id', v.conversation_id, 'visit', v.item))
    from visits v
    left join public.customers customer on customer.id = v.customer_id and customer.tenant_id = p_tenant_id
    left join chats c on c.conversation_id = v.conversation_id
   where v.today
     and not exists (select 1 from jobs where jobs.visit_id = v.id or jobs.job_id = v.job_id
                       or (v.purpose <> 'dropoff' and jobs.customer_id = v.customer_id))
     -- Ya vino: su trabajo se abrió o se entregó después de que lo dijo.
     and not exists (
       select 1 from public.mechanic_jobs job
        where job.tenant_id = p_tenant_id and job.customer_id = v.customer_id and job.deleted_at is null
          and greatest(job.created_at, job.delivered_at) > v.said_at)

  union all
  -- Lo que Claude leyó y no es lo que ya dice la fila de su trabajo o de su chat.
  -- Un reclamo no espera a que haya calma.
  select 'ask:' || asks.id, 'ask', case when asks.complaint then 'first' else 'calm' end, 'shop',
         case when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asks.conversation_id,
           'job', (select jsonb_build_object('id', job.id, 'number', job.job_number,
                     'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''))
                     from public.mechanic_jobs job
                     left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
                    where job.id = asks.job_id and job.tenant_id = p_tenant_id and jobs.job_id is null),
           'customer', coalesce(
             case when jobs.customer_id is not null then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
             (select jsonb_build_object('id', c.customer_id, 'name', coalesce(customer.name, c.contact_name))
                from chats c
                left join public.customers customer on customer.id = c.customer_id and customer.tenant_id = p_tenant_id
               where c.conversation_id = asks.conversation_id limit 1)),
           'ask', public.agent_today_ask_internal(asks.id, asks.payload, asks.quote, asks.created_at)))
    from asks
    left join jobs on jobs.job_id = asks.job_id
    left join picked on picked.job_id = asks.job_id
   where asks.kind = 'task'
     and not ((asks.closes_with = 'reply' or asks.complaint)
              and exists (select 1 from chats c where c.conversation_id = asks.conversation_id and c.waits_answer)
              and (jobs.job_id is null or picked.place = 2))
     and (jobs.job_id is null
          or (not asks.has_lines and asks.step is null
              -- El presupuesto ya es la fila del trabajo, o lo será.
              and not (asks.closes_with = 'quote' and jobs.step in ('prepare_quote', 'send_quote', 'resend_quote'))
              and not (picked.place = 4 and asks.closes_with = 'reply')))
$function$;

-- La lista entera. Una tarea de un trabajo que ya está en ella va justo antes que
-- él, y la fila del trabajo la trae en `tasks`: son pasos de lo mismo. Nunca baja
-- una que apura más que su trabajo.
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
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when mine.tasks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data' || jsonb_build_object('tasks', mine.tasks)) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true;
  return v_all;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_day date;
  v_owner uuid;
  v_rows jsonb;
  v_result jsonb;
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  v_day := public.tenant_business_date(v_tenant, v_now);
  v_owner := public.agent_today_owner_internal(v_tenant);

  v_rows := public.agent_today_rows_internal(v_tenant, v_actor, v_now);

  -- Lo que se vio hoy. Dos pantallas que leen a la vez no se esperan: la
  -- segunda sólo lee. Si una fuente falló, nada se da por hecho.
  if pg_try_advisory_xact_lock(hashtextextended('agent_today:' || v_tenant::text, 0)) then
    insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot)
    select v_tenant, v_day, n.item_key, n.kind, n.audience,
           jsonb_strip_nulls(jsonb_build_object('group', n.grp, 'title', public.agent_today_title_internal(n.kind, n.data),
             'job_id', n.data#>>'{job,id}', 'job_number', n.data#>>'{job,number}',
             'said', n.data#>>'{said,step}',
             'asked_at', case when n.kind in ('chat_reply', 'job_reply') then n.data#>>'{chat,at}' end))
      from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, data jsonb)
     where n.grp <> 'coming' and n.kind <> 'source_down'
       and not exists (select 1 from public.agent_today_items i
                        where i.tenant_id = v_tenant and i.day = v_day and i.item_key = n.item_key and i.gone_at is null)
    on conflict (tenant_id, day, item_key) do update set gone_at = null, outcome = null;

    if not exists (select 1 from jsonb_to_recordset(v_rows) n(kind text) where n.kind = 'source_down') then
      update public.agent_today_items i
         set gone_at = v_now,
             outcome = case
               when exists (select 1 from public.agent_today_marks m
                             where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision = 'dismissed'
                               and m.created_at >= i.first_seen_at) then 'dismissed'
               -- Dejó de ser de hoy sin que nadie lo hiciera.
               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
               when (i.snapshot->>'asked_at')::timestamptz < v_now - interval '6 days' then 'moved'
               when i.kind in ('job_pickup', 'job_workshop', 'job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')
                    and exists (select 1 from jsonb_to_recordset(v_rows) n(kind text, data jsonb)
                                 where n.data#>>'{job,id}' = i.snapshot->>'job_id'
                                   and n.kind in ('job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')) then 'moved'
               else 'done' end
       where i.tenant_id = v_tenant and i.day = v_day and i.gone_at is null
         and not exists (select 1 from jsonb_to_recordset(v_rows) n(item_key text) where n.item_key = i.item_key)
         -- Una tarea depende de quién mira: no se da por hecha porque otra
         -- persona no la vea.
         and (i.kind not in ('task', 'tasks_old')
              or exists (select 1 from public.agent_today_marks m
                          where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision in ('done', 'dismissed'))
              or (i.kind = 'task' and not exists (
                    select 1 from public.smart_tasks t
                     where t.tenant_id = v_tenant and 'task:' || t.id = i.item_key and t.status not in ('completed', 'cancelled'))));
    end if;
  end if;

  select jsonb_build_object(
    'day', v_day,
    'now', v_now,
    'is_owner', v_owner is not null and v_owner = v_actor,
    'hours', (select jsonb_build_object('opens_at', p.opens_at, 'closes_at', p.closes_at)
                from public.workshop_open_periods_internal(v_tenant, v_day, v_day) p order by p.opens_at limit 1),
    'rhythm', public.agent_today_rhythm_internal(v_tenant, v_now),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('key', n.item_key, 'kind', n.kind, 'group', n.grp, 'audience', n.audience)
                       || n.data order by
               case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
               n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key)
        from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, rank numeric,
                                          sort_at timestamptz, data jsonb, later_until timestamptz)
       where (n.later_until is null or n.later_until <= v_now)
         and (n.audience = 'shop' or v_owner is null or v_owner = v_actor)), '[]'::jsonb),
    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
               where n.later_until > v_now and n.audience = 'shop'),
    'done', coalesce((
      with seen as (
        -- Lo que Claude vio hecho y cerró solo, con el dato que lo prueba.
        select case verdict.item_kind when 'task' then 'task:' else 'ask:' end || verdict.item_id as key, verdict.*
          from public.agent_open_verdicts verdict
         where verdict.tenant_id = v_tenant and verdict.reopened_at is null and verdict.applied_at > v_now - interval '36 hours'
           and public.tenant_business_date(v_tenant, verdict.applied_at) = v_day
      )
      select jsonb_agg(d.item order by d.at desc)
        from (select merged.item, merged.at
                from (
                  select jsonb_strip_nulls(jsonb_build_object('key', seen.key, 'kind', case seen.item_kind when 'task' then 'task' else 'ask' end,
                           'title', seen.title, 'group', coalesce(i.snapshot->>'group', 'calm'), 'job_id', i.snapshot->>'job_id',
                           'job_number', i.snapshot->>'job_number', 'at', seen.applied_at, 'proof', seen.proof, 'proof_at', seen.proof_at,
                           'reopen_id', seen.id)) as item, seen.applied_at as at
                    from seen
                    left join public.agent_today_items i on i.tenant_id = v_tenant and i.day = v_day and i.item_key = seen.key
                  union all
                  select jsonb_strip_nulls(jsonb_build_object('key', i.item_key, 'kind', i.kind, 'title', i.snapshot->>'title',
                           'group', i.snapshot->>'group', 'job_id', i.snapshot->>'job_id',
                           'job_number', i.snapshot->>'job_number', 'at', i.gone_at)), i.gone_at
                    from public.agent_today_items i
                   where i.tenant_id = v_tenant and i.day = v_day and i.outcome = 'done' and i.audience = 'shop'
                     and not exists (select 1 from seen where seen.key = i.item_key)) merged
               order by merged.at desc limit 40) d), '[]'::jsonb),
    'claude', coalesce((
      select jsonb_agg(c.item order by c.at desc) from (
        -- Lo que el ERP y Claude hicieron solos desde que cerró el taller ayer.
        select jsonb_strip_nulls(jsonb_build_object('what', 'notice', 'kind', notice.kind, 'at', notice.sent_at,
                 'customer', customer.name, 'job_number', job.job_number, 'job_id', job.id)) as item, notice.sent_at as at
          from public.workshop_customer_notices notice
          join public.mechanic_jobs job on job.id = notice.job_id and job.tenant_id = notice.tenant_id
          left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
         where notice.tenant_id = v_tenant and notice.state = 'sent' and notice.requested_by is null
           and notice.sent_at > v_now - interval '24 hours'
        union all
        select jsonb_strip_nulls(jsonb_build_object('what', 'reply', 'kind', reply.kind, 'at', reply.sent_at,
                 'text', left(reply.reply_text, 240), 'conversation_id', reply.conversation_id,
                 'customer', coalesce((select customer.name from public.whatsapp_conversation_bindings b
                                         join public.customers customer on customer.id = b.customer_id and customer.tenant_id = v_tenant
                                        where b.conversation_id = reply.conversation_id and b.tenant_id = v_tenant limit 1),
                                      (select coalesce(b.contact_name, b.username) from public.meta_conversation_bindings b
                                        where b.conversation_id = reply.conversation_id and b.tenant_id = v_tenant limit 1)))), reply.sent_at
          from public.chat_after_hours_replies reply
         where reply.tenant_id = v_tenant and reply.state = 'sent' and not reply.replay
           and reply.sent_at > v_now - interval '24 hours'
        union all
        select jsonb_strip_nulls(jsonb_build_object('what', 'chat', 'kind', action.kind, 'at', action.applied_at,
                 'title', action.payload->>'tarea_titulo', 'action_id', action.id,
                 'conversation_id', action.conversation_id)), action.applied_at
          from public.chat_review_actions action
         where action.tenant_id = v_tenant and action.state = 'applied' and action.applied_auto
           and action.applied_at > v_now - interval '24 hours'
         limit 40) c), '[]'::jsonb))
    into v_result;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

-- Decir en «Hoy» que algo no corresponde, o que ya está, lo saca también de la
-- lista de los chats. Antes sólo se escondía la fila: la propuesta seguía abierta y,
-- mientras lo estuviera, el trabajo entero no salía.
do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_mark_v1(text,text,text,timestamptz,text)'::regprocedure);
  v_from text := $a$  values (v_tenant, p_key, p_kind, p_decision, v_until, nullif(btrim(p_note), ''), auth.uid());$a$;
  v_to text := $b$  values (v_tenant, p_key, p_kind, p_decision, v_until, nullif(btrim(p_note), ''), auth.uid());
  if p_key ~ '^ask:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    if p_decision in ('dismissed', 'done') then
      update public.chat_review_actions action
         set state = 'skipped', dismissed_at = clock_timestamp(), dismissed_by = auth.uid(),
             result = action.result || jsonb_build_object('today', p_decision)
       where action.tenant_id = v_tenant and action.id = substr(p_key, 5)::uuid and action.state = 'proposed';
    elsif p_decision = 'back' then
      update public.chat_review_actions action
         set state = 'proposed', dismissed_at = null, dismissed_by = null, result = action.result - 'today'
       where action.tenant_id = v_tenant and action.id = substr(p_key, 5)::uuid and action.state = 'skipped'
         and action.result ? 'today';
    end if;
  end if;$b$;
begin
  if position(v_from in v_def) = 0 then
    raise exception 'agent_today_mark_v1 no tiene la línea esperada';
  end if;
  execute replace(v_def, v_from, v_to);
end;
$patch$;

revoke all on function public.chat_review_step_pending_internal(public.mechanic_jobs, text) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_quoted_message_internal(uuid, uuid[], text) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_named_line_internal(uuid, uuid, text, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_is_complaint_internal(jsonb, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_ask_internal(uuid, jsonb, text, timestamptz) from public, anon, authenticated, service_role;

commit;
