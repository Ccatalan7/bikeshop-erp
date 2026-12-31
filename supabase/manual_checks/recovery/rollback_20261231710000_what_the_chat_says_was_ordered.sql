-- Vuelta atrás de 20261231710000: la lectura de los chats vuelve a no decir que un repuesto ya se pidió, y «por pedir» no
-- espera ninguna confirmación. No toca datos: lo que una persona confirmó sigue pedido, y lo que quedó por confirmar se
-- lee como una tarea que propone Claude.
begin;

set local lock_timeout = '3s';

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

select pg_temp.patch_function('public.team_needs_internal(uuid, uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$           'on', parts.said #>> '{order,on}', 'heard', case when parts.said ? 'heard' then true end, 'by', noted.noted_by,$a$, $b$           'on', parts.said #>> '{order,on}', 'by', noted.noted_by,$b$)));

select pg_temp.patch_function('public.home_queues_internal(uuid, timestamp with time zone)', jsonb_build_array(
  jsonb_build_array($a$                   'late_days', (part#>>'{order,late_days}')::integer,
                   'heard', case when part ? 'heard' then true end))
                   order by array_position($a$, $b$                   'late_days', (part#>>'{order,late_days}')::integer))
                   order by array_position($b$)));

select pg_temp.patch_function('public.job_parts_text_internal(jsonb, text)', jsonb_build_array(
  jsonb_build_array($a$              when 'missing' then case when part ? 'heard'
                then concat_ws(', ', 'el taller le dijo al cliente el ' || to_char((part#>>'{heard,at}')::timestamptz at time zone p_zone, 'DD-MM') || ' que ya se pidió',
                       'llega el ' || to_char((part#>>'{heard,on}')::date, 'DD-MM'), 'falta que alguien lo confirme')
                else 'falta pedir, desde el ' || to_char((part->>'since')::timestamptz at time zone p_zone, 'DD-MM') end
$a$, $b$              when 'missing' then 'falta pedir, desde el ' || to_char((part->>'since')::timestamptz at time zone p_zone, 'DD-MM')
$b$)));

select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($a$       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
       and (part.value -> 'heard' is null
            or exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity > 0))
$a$, $b$       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
$b$)));

select pg_temp.patch_function('public.agent_open_items_internal(uuid)', jsonb_build_array(
  jsonb_build_array($a$and action.kind = 'task' and action.state in ('proposed', 'applied')
       and action.payload->>'paso' is distinct from 'part_ordered'
$a$, $b$and action.kind = 'task' and action.state in ('proposed', 'applied')
$b$)));

select pg_temp.patch_function('public.agent_today_line_internal(text, jsonb, timestamptz, text)', jsonb_build_array(
  jsonb_build_array($a$      when 'part_buy' then case when p_data#>'{part,heard}' is null then 'Pedir ' else 'Confirmar que ya se pidió ' end || coalesce($a$, $b$      when 'part_buy' then 'Pedir ' || coalesce($b$)));

select pg_temp.patch_function('public.agent_today_work_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
       -- Lo que ya se pidió se confirma en la fila del repuesto (20261231710000).
       and action.payload->>'paso' is distinct from 'part_ordered'
  ), visits as materialized ($a$, $b$     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized ($b$)));

select pg_temp.patch_function('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array($a$        left join orders on orders.id = parts.order_id
        left join heard on heard.need = parts.id
$a$, $b$        left join orders on orders.id = parts.order_id
$b$),
  jsonb_build_array($a$and bought.item is null then stopped.item end,
               'heard', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then heard.item end)) as item
$a$, $b$and bought.item is null then stopped.item end)) as item
$b$),
  jsonb_build_array($a$    ), heard as materialized (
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
      select need.id, need.mechanic_job_id as job_id,$a$, $b$    ), parts as (
      select need.id, need.mechanic_job_id as job_id,$b$)));

select pg_temp.patch_function('public.job_part_decide_v1(uuid, text, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  perform public.chat_part_ordered_follow_internal(v_tenant, v_need.id, p_action, v_actor);
  return public.job_parts_v1(array[v_need.mechanic_job_id]);
$a$, $b$  return public.job_parts_v1(array[v_need.mechanic_job_id]);
$b$)));

select pg_temp.patch_function('public.chat_review_undo_action_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$  if v_action.payload->>'paso' = 'part_ordered' then
    return public.chat_part_ordered_undo_internal(v_action);
  end if;
  if v_action.state <> 'applied' then
    return v_action.state;
  end if;
$a$, $b$  if v_action.state <> 'applied' then
    return v_action.state;
  end if;
$b$)));

select pg_temp.patch_function('public.chat_review_apply_action_internal(uuid, uuid, boolean)', jsonb_build_array(
  jsonb_build_array($a$    elsif v_action.kind = 'task' and v_action.payload->>'paso' = 'part_ordered' then
      -- Sólo lo confirma una persona (20261231710000).
      if p_auto then
        return 'proposed';
      end if;
      v_result := public.chat_part_ordered_apply_internal(v_action);

    elsif v_action.kind = 'task' then
      -- Mover la tabla o cambiar un precio tiene su botón en «Hoy»: una tarea
$a$, $b$    elsif v_action.kind = 'task' then
      -- Mover la tabla o cambiar un precio tiene su botón en «Hoy»: una tarea
$b$)));

select pg_temp.patch_function('public.chat_review_supersedes_internal(public.chat_review_actions, public.chat_review_actions)', jsonb_build_array(
  jsonb_build_array($a$         and (p_fresh.kind <> 'task' or p_fresh.payload->>'paso' is not null)
         -- «Y el piñón también» no borra que ya se pidió la cadena (20261231710000).
         and (p_fresh.payload->>'paso' is distinct from 'part_ordered' or not exists (
               select 1 from jsonb_array_elements(p_old.payload->'repuestos') part
                where not p_fresh.payload->'repuestos' @> jsonb_build_array(jsonb_build_object('need', part.value->'need')))) end;$a$, $b$         and (p_fresh.kind <> 'task' or p_fresh.payload->>'paso' is not null) end;$b$)));

select pg_temp.patch_function('public.chat_review_task_done_reason_internal(public.chat_review_actions)', jsonb_build_array(
  jsonb_build_array($a$    -- Mover el trabajo tampoco anota un pedido: eso se ve en el repuesto (20261231710000).
    if p_action.payload->>'paso' = 'part_ordered' then
      return public.chat_part_ordered_done_internal(p_action, v_job);
    end if;
    -- Mover el trabajo no es ajustar su presupuesto: eso se ve en el presupuesto.
$a$, $b$    -- Mover el trabajo no es ajustar su presupuesto: eso se ve en el presupuesto.
$b$)));

select pg_temp.patch_function('public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)', jsonb_build_array(
  jsonb_build_array($a$    v_saved := v_saved + 1;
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
$a$, $b$    v_saved := v_saved + 1;
    if v_step = 'adjust_quote' then
$b$),
  jsonb_build_array($a$        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )) || coalesce(v_ordered, '{}'::jsonb),
$a$, $b$        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )),
$b$),
  jsonb_build_array($a$    -- El taller ya pidió lo que le falta a este trabajo (20261231710000). Lo que no se une a un repuesto que falta no se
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
$a$, $b$    -- Lo mismo que ya se propuso en otra lectura, y sin un mensaje nuevo detrás: no se repite, ni vuelve lo que
$b$),
  jsonb_build_array($a$    v_step := case
      -- También sin trabajo: si no se une a un repuesto se bota, y no queda como una tarea suelta (20261231710000).
      when v_kind = 'task' and v_action->>'paso' = 'ya_se_pidio' then 'part_ordered'
      when v_kind = 'task' and v_job_id is not null and v_action->>'tarea_tipo' = 'estado' then
$a$, $b$    v_step := case
      when v_kind = 'task' and v_job_id is not null and v_action->>'tarea_tipo' = 'estado' then
$b$),
  jsonb_build_array($a$  v_leaves jsonb;
  v_ordered jsonb;
$a$, $b$  v_leaves jsonb;
$b$)));

drop function public.chat_part_ordered_apply_internal(public.chat_review_actions);
drop function public.chat_part_ordered_undo_internal(public.chat_review_actions);
drop function public.chat_part_ordered_follow_internal(uuid, uuid, text, uuid);
drop function public.chat_part_ordered_done_internal(public.chat_review_actions, public.mechanic_jobs);
drop function public.chat_part_ordered_read_internal(uuid, uuid, jsonb, uuid[]);
drop function public.chat_part_ordered_supplier_internal(uuid, text, uuid[]);
drop function public.chat_part_ordered_open_internal(uuid, jsonb);
drop function public.chat_part_ordered_mode_internal(uuid);

commit;
