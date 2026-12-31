-- Lo que el taller le contó al cliente que ya pidió queda listo para confirmar (R-376).
--
-- El taller le escribe al cliente «ya hicimos el pedido, llega la próxima semana» y nadie lo anota: el trabajo sigue
-- diciendo «por pedir», y otra persona puede pedirlo de nuevo. Pasó el 2026-12-30 con dos neumáticos.
--
-- Quien ya lee los chats lo deja propuesto (`paso` = `part_ordered` en `chat_review_actions`), unido al repuesto que
-- falta. **No lo anota solo**: lo confirma una persona, por `job_part_decide_v1`, el comando de siempre.
-- - La base comprueba: tiene que faltarle ese repuesto a ese trabajo, y tiene que haberlo dicho alguien del taller. Lo
--   que no se une a un repuesto que falta no se guarda, y queda en `usage.botadas` con su motivo.
-- - El proveedor va sólo si es uno del taller y está nombrado en el mensaje. La fecha, sólo si está por venir.
-- - Se lee en `job_parts_v1` (`heard`, en cada repuesto): de ahí lo muestran el panel, la tabla, el trabajo, «Hoy», el
--   Inicio y el chat del equipo, y lo cuenta el asistente.
-- - Mientras espera el sí no entra solo al pedido de nadie: una persona lo puede sumar igual.
-- - Confirmado, queda qué se le dijo al cliente y para cuándo (`job_part_tells`).
-- - Si llega el pedido por correo, o alguien dice que ya está, se cierra sola.
--
-- Interruptor: `company_settings.chat_part_ordered_mode` = `off`, `shadow` (sin fila: anota lo que habría propuesto y
-- nadie lo ve) u `on`.
--
-- No escribe datos. Prueba: supabase/tests/what_the_chat_says_was_ordered.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231710000_what_the_chat_says_was_ordered.sql

begin;

set local lock_timeout = '3s';

create function public.chat_part_ordered_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((
    select case lower(btrim(setting.value)) when 'on' then 'on' when 'off' then 'off' else 'shadow' end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = 'chat_part_ordered_mode'), 'shadow')
$$;

-- Los repuestos que nombra una propuesta y todavía nadie ha pedido.
create function public.chat_part_ordered_open_internal(p_tenant_id uuid, p_payload jsonb)
returns table (need_id uuid)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select need.id
    from jsonb_array_elements(case when jsonb_typeof(p_payload->'repuestos') = 'array' then p_payload->'repuestos' else '[]'::jsonb end) named
    join public.supply_needs need on need.tenant_id = p_tenant_id and need.id = (named.value->>'need')::uuid
   where need.usage_state = 'pending' and need.supply_state in ('open', 'committed')
     and not exists (select 1 from public.supply_need_links link where link.supply_need_id = need.id and link.undone_at is null)
$$;

-- El proveedor, sólo si es uno del taller y su nombre está en lo que escribió el taller.
create function public.chat_part_ordered_supplier_internal(p_tenant_id uuid, p_name text, p_evidence uuid[])
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with said as (
    select public.unaccent(lower(coalesce(p_name, ''))) as name,
           coalesce((select string_agg(public.unaccent(lower(coalesce(public.message_said_internal(message.content, message.metadata), ''))), ' ')
                       from public.messages message
                      where message.tenant_id = p_tenant_id and message.id = any (p_evidence) and message.message_direction = 'outbound'), '') as text
  ), named as (
    select distinct supplier.id, supplier.name
      from said
      join public.suppliers supplier on supplier.tenant_id = p_tenant_id and supplier.is_active
     cross join lateral regexp_split_to_table(public.unaccent(lower(supplier.name)), '[^a-z0-9]+') word
     where length(word) >= 3
       -- Palabras que lleva cualquiera: «la bicicleta» no nombra a nadie.
       and word not in ('bici', 'bicis', 'bicicleta', 'bicicletas', 'bike', 'bikes', 'bikers', 'chile', 'ciclismo', 'comercial', 'del', 'distribuidora',
                        'imports', 'importadora', 'industrial', 'las', 'los', 'point', 'pro', 'repuestos', 'shop', 'spa', 'store', 'taller', 'tienda')
       and said.name ~ ('\m' || word || '\M') and said.text ~ ('\m' || word || '\M')
  )
  select case when count(*) = 1 then jsonb_build_object('id', min(named.id::text), 'nombre', min(named.name)) end from named
$$;

-- Lo que se guarda de «ya se pidió»: qué repuestos de los que faltan, para cuándo y a quién. Si no se puede unir a
-- ninguno, por qué (`por`).
create function public.chat_part_ordered_read_internal(p_tenant_id uuid, p_job_id uuid, p_action jsonb, p_evidence uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_parts jsonb;
  v_on date;
  v_supplier jsonb;
begin
  if public.chat_part_ordered_mode_internal(p_tenant_id) = 'off' then
    return '{"por": "apagada"}'::jsonb;
  end if;
  -- Una sospecha no evita que se pida dos veces: confunde.
  if coalesce(p_action->>'seguridad', '') not in ('alta', 'media') then
    return '{"por": "dudosa"}'::jsonb;
  end if;
  if not exists (
    select 1 from public.messages message
     where message.tenant_id = p_tenant_id and message.id = any (p_evidence) and message.message_direction = 'outbound'
       and public.chat_message_class_internal(message.metadata) = 'chat'
       and not public.agent_today_message_failed_internal(message.external_status, message.metadata)) then
    return '{"por": "no_lo_dijo_el_taller"}'::jsonb;
  end if;

  with missing as (
    select need.id, left(coalesce(product.name, need.original_description), 120) as name
      from public.supply_needs need
      left join public.products product on product.id = need.product_id and product.tenant_id = need.tenant_id
     where need.tenant_id = p_tenant_id and need.mechanic_job_id = p_job_id and need.origin_kind = 'mechanic_job'
       and need.usage_state = 'pending' and need.supply_state in ('open', 'committed')
       and not exists (select 1 from public.supply_need_links link where link.supply_need_id = need.id and link.undone_at is null)
  ), named as (
    select line.ordinality as n, line.value->>'nombre' as name
      from jsonb_array_elements(case when jsonb_typeof(p_action->'lineas') = 'array' then p_action->'lineas' else '[]'::jsonb end)
             with ordinality as line(value, ordinality)
     where line.ordinality <= 8 and jsonb_typeof(line.value) = 'object' and nullif(btrim(line.value->>'nombre'), '') is not null
  ), ranked as (
    select named.n, missing.id, missing.name, close.same, close.hits,
           rank() over (partition by named.n order by close.same desc, close.hits desc) as place
      from named cross join missing
     cross join lateral (
       select public.job_line_name_key_internal(missing.name) = public.job_line_name_key_internal(named.name) as same,
              (select count(distinct word) from regexp_split_to_table(regexp_replace(public.unaccent(lower(named.name)), '[^a-z0-9]+', ' ', 'g'), '\s+') word
                where length(word) >= 4 and public.unaccent(lower(missing.name)) ~ public.search_word_pattern_internal(word)) as hits) close
     where close.same or close.hits > 0
  )
  -- Dos que calzan igual no se adivinan.
  select jsonb_agg(distinct jsonb_build_object('need', best.id, 'nombre', best.name)) into v_parts
    from ranked best
   where best.place = 1
     and (select count(*) from ranked tied where tied.n = best.n and tied.place = 1) = 1;
  if v_parts is null then
    return '{"por": "sin_repuesto"}'::jsonb;
  end if;

  v_on := (public.chat_review_local_time_internal(case when p_action->>'plazo' ~ '^\d{4}-\d{2}-\d{2}$'
             then (p_action->>'plazo') || ' 18:00' else p_action->>'plazo' end) at time zone 'America/Santiago')::date;
  if v_on < public.tenant_business_date(p_tenant_id, clock_timestamp()) or v_on > public.tenant_business_date(p_tenant_id, clock_timestamp()) + 120 then
    v_on := null;
  end if;
  v_supplier := public.chat_part_ordered_supplier_internal(p_tenant_id, p_action->>'proveedor', p_evidence);
  return jsonb_strip_nulls(jsonb_build_object('repuestos', v_parts, 'llega', v_on,
    'llega_dicho', case when v_on is not null then nullif(left(btrim(p_action->>'plazo_acordado'), 60), '') end, 'proveedor', v_supplier));
end;
$$;

-- Ya no hay qué confirmar.
create function public.chat_part_ordered_done_internal(p_action public.chat_review_actions, p_job public.mechanic_jobs)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select case when public.chat_review_job_phase_internal(p_job) is not distinct from 'complete' then 'job_closed'
              when not exists (select 1 from public.chat_part_ordered_open_internal(p_action.tenant_id, p_action.payload)) then 'already_ordered' end
$$;

-- Lo que decidió una persona sobre un repuesto, en la propuesta que lo nombra. La confirma cualquiera que lo anote como
-- pedido, también a mano; «Deshacer» la deja por confirmar otra vez.
create function public.chat_part_ordered_follow_internal(p_tenant_id uuid, p_need_id uuid, p_decision text, p_actor uuid)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_named jsonb := jsonb_build_array(jsonb_build_object('need', p_need_id));
  v_action public.chat_review_actions%rowtype;
begin
  if p_decision = 'back' then
    update public.chat_review_actions action
       set state = 'proposed', applied_at = null, applied_by = null, result = action.result - 'needs'
     where action.tenant_id = p_tenant_id and action.kind = 'task' and action.state = 'applied'
       and action.payload->>'paso' = 'part_ordered' and action.payload->'repuestos' @> v_named;
    return;
  end if;
  if p_decision <> 'ordered' then
    return;
  end if;
  for v_action in
    update public.chat_review_actions action
       set state = 'applied', applied_at = clock_timestamp(), applied_by = p_actor, applied_auto = false,
           result = action.result || jsonb_build_object('needs', (
             select jsonb_agg(named.value->'need') from jsonb_array_elements(action.payload->'repuestos') named))
     where action.tenant_id = p_tenant_id and action.kind = 'task' and action.state = 'proposed'
       and action.payload->>'paso' = 'part_ordered' and action.payload->'repuestos' @> v_named
       and not exists (select 1 from public.chat_part_ordered_open_internal(action.tenant_id, action.payload))
    returning action.*
  loop
    -- El cliente ya lo sabe: se lo dijo ese mensaje. Cuenta desde que salió.
    insert into public.job_part_tells (tenant_id, mechanic_job_id, conversation_id, promised_on, day_text, actor, created_at)
    select v_action.tenant_id, v_action.job_id, v_action.conversation_id, (v_action.payload->>'llega')::date, btrim(v_action.payload->>'llega_dicho'),
           message.sender_id, message.created_at
      from public.messages message
     where message.tenant_id = v_action.tenant_id
       and message.id = public.chat_review_quoted_message_internal(v_action.tenant_id, v_action.evidence_message_ids, v_action.quote)
       and message.message_direction = 'outbound' and v_action.payload ? 'llega'
       and length(btrim(coalesce(v_action.payload->>'llega_dicho', ''))) between 5 and 60
       and position(lower(btrim(v_action.payload->>'llega_dicho')) in lower(coalesce(message.content, ''))) > 0
       and not exists (select 1 from public.job_part_tells tell
                        where tell.tenant_id = v_action.tenant_id and tell.mechanic_job_id = v_action.job_id and tell.created_at = message.created_at);
  end loop;
end;
$$;

-- Confirmada entera, desde el chat o la lista de Claude: cada repuesto que falta, por el comando de siempre.
create function public.chat_part_ordered_apply_internal(p_action public.chat_review_actions)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_need uuid;
  v_needs uuid[] := '{}';
begin
  for v_need in select still.need_id from public.chat_part_ordered_open_internal(p_action.tenant_id, p_action.payload) still
  loop
    perform public.job_part_decide_v1(v_need, 'ordered', jsonb_strip_nulls(jsonb_build_object(
      'supplier_id', p_action.payload#>>'{proveedor,id}', 'expected_on', p_action.payload->>'llega')));
    v_needs := v_needs || v_need;
  end loop;
  return jsonb_build_object('needs', to_jsonb(v_needs));
end;
$$;

-- Lo que contestó una persona, deshecho: el «sí» suelta lo que anotó y el «todavía no» la trae de vuelta.
create function public.chat_part_ordered_undo_internal(p_action public.chat_review_actions)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_need uuid;
begin
  if p_action.state = 'skipped' and p_action.dismissed_by is not null then
    update public.chat_review_actions action
       set state = 'proposed', dismissed_at = null, dismissed_by = null
     where action.id = p_action.id;
  elsif p_action.state = 'applied' then
    for v_need in
      select link.supply_need_id
        from jsonb_array_elements_text(coalesce(p_action.result->'needs', '[]'::jsonb)) named
        join public.supply_need_links link on link.tenant_id = p_action.tenant_id and link.supply_need_id = named.value::uuid
         and link.undone_at is null and link.source = 'person'
        join public.supply_needs need on need.id = link.supply_need_id and need.tenant_id = p_action.tenant_id and need.usage_state = 'pending'
    loop
      -- `chat_part_ordered_follow_internal` la deja por confirmar.
      perform public.job_part_decide_v1(v_need, 'back');
    end loop;
  end if;
  return (select action.state from public.chat_review_actions action where action.id = p_action.id);
end;
$$;

revoke all on function public.chat_part_ordered_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_open_internal(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_supplier_internal(uuid, text, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_read_internal(uuid, uuid, jsonb, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_done_internal(public.chat_review_actions, public.mechanic_jobs) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_follow_internal(uuid, uuid, text, uuid) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_apply_internal(public.chat_review_actions) from public, anon, authenticated, service_role;
revoke all on function public.chat_part_ordered_undo_internal(public.chat_review_actions) from public, anon, authenticated, service_role;

comment on function public.chat_part_ordered_mode_internal(uuid) is
  'Qué se hace con «ya se pidió» leído en un chat: off, shadow (sin fila; se anota y nadie lo ve) u on (se propone). company_settings.chat_part_ordered_mode.';
comment on function public.chat_part_ordered_read_internal(uuid, uuid, jsonb, uuid[]) is
  'Une lo que el taller dijo que ya pidió al repuesto que le falta a ese trabajo, con su fecha y su proveedor si los nombró. Si no se puede, por qué.';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- ---------------------------------------------------------------------------
-- Lo que guarda la lectura.
select pg_temp.patch_function('public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)', jsonb_build_array(
  jsonb_build_array($a$  v_leaves jsonb;
$a$, $b$  v_leaves jsonb;
  v_ordered jsonb;
$b$),
  jsonb_build_array($a$    v_step := case
      when v_kind = 'task' and v_job_id is not null and v_action->>'tarea_tipo' = 'estado' then
$a$, $b$    v_step := case
      -- También sin trabajo: si no se une a un repuesto se bota, y no queda como una tarea suelta (20261231710000).
      when v_kind = 'task' and v_action->>'paso' = 'ya_se_pidio' then 'part_ordered'
      when v_kind = 'task' and v_job_id is not null and v_action->>'tarea_tipo' = 'estado' then
$b$),
  jsonb_build_array($a$    -- Lo mismo que ya se propuso en otra lectura, y sin un mensaje nuevo detrás: no se repite, ni vuelve lo que
$a$, $b$    -- El taller ya pidió lo que le falta a este trabajo (20261231710000). Lo que no se une a un repuesto que falta no se
    -- guarda: confirmarlo no anotaría nada.
    v_ordered := null;
    if v_step = 'part_ordered' then
      v_ordered := public.chat_part_ordered_read_internal(v_review.tenant_id, v_job_id, v_action, v_evidence);
      if v_ordered ? 'por' then
        v_dropped := v_dropped + 1;
        v_thrown := v_thrown || jsonb_strip_nulls(v_ordered || jsonb_build_object('tipo', v_step,
          'trabajo', nullif(left(btrim(v_action->>'trabajo'), 40), ''), 'cita', left(btrim(v_action->>'cita'), 300)));
        continue;
      end if;
      -- Nombraban los repuestos: no son líneas por agregar.
      v_lines := null;
    end if;

    -- Lo mismo que ya se propuso en otra lectura, y sin un mensaje nuevo detrás: no se repite, ni vuelve lo que
$b$),
  jsonb_build_array($a$        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )),
$a$, $b$        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )) || coalesce(v_ordered, '{}'::jsonb),
$b$),
  jsonb_build_array($a$    v_saved := v_saved + 1;
    if v_step = 'adjust_quote' then
$a$, $b$    v_saved := v_saved + 1;
    -- En sombra queda anotado lo que habría propuesto, y nadie lo ve.
    if v_step = 'part_ordered' and public.chat_part_ordered_mode_internal(v_review.tenant_id) = 'shadow' then
      update public.chat_review_actions action
         set state = 'skipped', dismissed_at = clock_timestamp(),
             result = action.result || jsonb_build_object('skip_reason', 'shadow', 'settled', true)
       where action.id = v_action_id;
      v_done := v_done + 1;
      continue;
    end if;
    if v_step = 'adjust_quote' then
$b$)));

-- ---------------------------------------------------------------------------
-- Cuándo ya no hace falta, qué reemplaza a qué, confirmarla y deshacerla.
select pg_temp.patch_function('public.chat_review_task_done_reason_internal(public.chat_review_actions)', jsonb_build_array(
  jsonb_build_array($a$    -- Mover el trabajo no es ajustar su presupuesto: eso se ve en el presupuesto.
$a$, $b$    -- Mover el trabajo tampoco anota un pedido: eso se ve en el repuesto (20261231710000).
    if p_action.payload->>'paso' = 'part_ordered' then
      return public.chat_part_ordered_done_internal(p_action, v_job);
    end if;
    -- Mover el trabajo no es ajustar su presupuesto: eso se ve en el presupuesto.
$b$)));

select pg_temp.patch_function('public.chat_review_supersedes_internal(public.chat_review_actions, public.chat_review_actions)', jsonb_build_array(
  jsonb_build_array($a$         and (p_fresh.kind <> 'task' or p_fresh.payload->>'paso' is not null) end;$a$,
                    $b$         and (p_fresh.kind <> 'task' or p_fresh.payload->>'paso' is not null)
         -- «Y el piñón también» no borra que ya se pidió la cadena (20261231710000).
         and (p_fresh.payload->>'paso' is distinct from 'part_ordered' or not exists (
               select 1 from jsonb_array_elements(p_old.payload->'repuestos') part
                where not p_fresh.payload->'repuestos' @> jsonb_build_array(jsonb_build_object('need', part.value->'need')))) end;$b$)));

select pg_temp.patch_function('public.chat_review_apply_action_internal(uuid, uuid, boolean)', jsonb_build_array(
  jsonb_build_array($a$    elsif v_action.kind = 'task' then
      -- Mover la tabla o cambiar un precio tiene su botón en «Hoy»: una tarea
$a$, $b$    elsif v_action.kind = 'task' and v_action.payload->>'paso' = 'part_ordered' then
      -- Sólo lo confirma una persona (20261231710000).
      if p_auto then
        return 'proposed';
      end if;
      v_result := public.chat_part_ordered_apply_internal(v_action);

    elsif v_action.kind = 'task' then
      -- Mover la tabla o cambiar un precio tiene su botón en «Hoy»: una tarea
$b$)));

-- Deshacer deja «ya se pidió» como estaba antes de contestarla: por confirmar.
select pg_temp.patch_function('public.chat_review_undo_action_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$  if v_action.state <> 'applied' then
    return v_action.state;
  end if;
$a$, $b$  if v_action.payload->>'paso' = 'part_ordered' then
    return public.chat_part_ordered_undo_internal(v_action);
  end if;
  if v_action.state <> 'applied' then
    return v_action.state;
  end if;
$b$)));

select pg_temp.patch_function('public.job_part_decide_v1(uuid, text, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  return public.job_parts_v1(array[v_need.mechanic_job_id]);
$a$, $b$  perform public.chat_part_ordered_follow_internal(v_tenant, v_need.id, p_action, v_actor);
  return public.job_parts_v1(array[v_need.mechanic_job_id]);
$b$)));

-- ---------------------------------------------------------------------------
-- Dónde se lee: en el repuesto que falta. De ahí lo toman todos.
select pg_temp.patch_function('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array($a$    ), parts as (
      select need.id, need.mechanic_job_id as job_id,$a$, $b$    ), heard as materialized (
      -- El taller le contó al cliente que ya lo pidió y nadie lo ha confirmado (20261231710000).
      select distinct on (named.need) named.need, jsonb_strip_nulls(jsonb_build_object(
               'id', action.id, 'on', action.payload->>'llega', 'when', action.payload->>'llega_dicho',
               'supplier_id', action.payload#>>'{proveedor,id}', 'supplier', action.payload#>>'{proveedor,nombre}',
               'text', left(action.quote, 280), 'at', message.created_at,
               'by', nullif(split_part(btrim(coalesce(public.erp_actor_display_name(message.sender_id, p_tenant_id), '')), ' ', 1), ''),
               'conversation_id', action.conversation_id, 'message_id', message.id)) as item
        from jobs
        join public.chat_review_actions action on action.tenant_id = p_tenant_id and action.job_id = jobs.id
         and action.kind = 'task' and action.state = 'proposed' and action.payload->>'paso' = 'part_ordered'
       cross join lateral (
         select (part.value->>'need')::uuid as need from jsonb_array_elements(action.payload->'repuestos') part) named
        left join public.messages message on message.tenant_id = p_tenant_id
         and message.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)
       where public.chat_part_ordered_mode_internal(p_tenant_id) = 'on'
       order by named.need, action.created_at desc
    ), parts as (
      select need.id, need.mechanic_job_id as job_id,$b$),
  jsonb_build_array($a$and bought.item is null then stopped.item end)) as item
$a$, $b$and bought.item is null then stopped.item end,
               'heard', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then heard.item end)) as item
$b$),
  jsonb_build_array($a$        left join orders on orders.id = parts.order_id
$a$, $b$        left join orders on orders.id = parts.order_id
        left join heard on heard.need = parts.id
$b$)));

-- En «Hoy» va en la fila del repuesto, no en otra.
select pg_temp.patch_function('public.agent_today_work_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized ($a$, $b$     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
       -- Lo que ya se pidió se confirma en la fila del repuesto (20261231710000).
       and action.payload->>'paso' is distinct from 'part_ordered'
  ), visits as materialized ($b$)));

select pg_temp.patch_function('public.agent_today_line_internal(text, jsonb, timestamptz, text)', jsonb_build_array(
  jsonb_build_array($a$      when 'part_buy' then 'Pedir ' || coalesce($a$,
                    $b$      when 'part_buy' then case when p_data#>'{part,heard}' is null then 'Pedir ' else 'Confirmar que ya se pidió ' end || coalesce($b$)));

-- Se cierra con lo que muestra el repuesto: no se le paga a Claude por volver a mirarlo.
select pg_temp.patch_function('public.agent_open_items_internal(uuid)', jsonb_build_array(
  jsonb_build_array($a$and action.kind = 'task' and action.state in ('proposed', 'applied')
$a$, $b$and action.kind = 'task' and action.state in ('proposed', 'applied')
       and action.payload->>'paso' is distinct from 'part_ordered'
$b$)));

-- Quizás ya se pidió: no va solo en el pedido. Lo puede sumar una persona.
select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($a$       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
$a$, $b$       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
       and (part.value -> 'heard' is null
            or exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity > 0))
$b$)));

-- Los demás que dicen «por pedir»: el asistente, el Inicio y el chat del equipo.
select pg_temp.patch_function('public.job_parts_text_internal(jsonb, text)', jsonb_build_array(
  jsonb_build_array($a$              when 'missing' then 'falta pedir, desde el ' || to_char((part->>'since')::timestamptz at time zone p_zone, 'DD-MM')
$a$, $b$              when 'missing' then case when part ? 'heard'
                then concat_ws(', ', 'el taller le dijo al cliente el ' || to_char((part#>>'{heard,at}')::timestamptz at time zone p_zone, 'DD-MM') || ' que ya se pidió',
                       'llega el ' || to_char((part#>>'{heard,on}')::date, 'DD-MM'), 'falta que alguien lo confirme')
                else 'falta pedir, desde el ' || to_char((part->>'since')::timestamptz at time zone p_zone, 'DD-MM') end
$b$)));

select pg_temp.patch_function('public.home_queues_internal(uuid, timestamp with time zone)', jsonb_build_array(
  jsonb_build_array($a$                   'late_days', (part#>>'{order,late_days}')::integer))
                   order by array_position($a$, $b$                   'late_days', (part#>>'{order,late_days}')::integer,
                   'heard', case when part ? 'heard' then true end))
                   order by array_position($b$)));

select pg_temp.patch_function('public.team_needs_internal(uuid, uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$           'on', parts.said #>> '{order,on}', 'by', noted.noted_by,$a$, $b$           'on', parts.said #>> '{order,on}', 'heard', case when parts.said ? 'heard' then true end, 'by', noted.noted_by,$b$)));

commit;
