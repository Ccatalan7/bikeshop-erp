-- «Hoy» deja de decir qué fotos faltan y «Contar la bodega» de mirar lo que no apareció (20261231610000). Las dos
-- funciones son las de antes, copiadas de producción el 2026-12-31. Las fotos puestas se quedan en sus productos.
begin;
set local lock_timeout = '3s';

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
  v_weights jsonb;
  v_weight_of jsonb := '{}'::jsonb;
  v_arranged jsonb;
  v_result jsonb;
  v_team jsonb;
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
             'said', n.data#>>'{said,step}', 'thing', n.data->'thing', 'conversation_id', n.data->>'conversation_id',
             'asked_at', case when n.kind in ('chat_reply', 'job_reply') then n.data#>>'{chat,at}' end))
      from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, data jsonb)
     where n.kind not in ('bank_closed','bank_question','bank_unread','bank_commission') and n.grp <> 'coming' and n.kind not in ('source_down', 'questions')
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
               when i.kind in ('bill_due', 'bill_unclear') and exists (
                      select 1 from public.agent_today_bills_all_internal(v_tenant, v_now) bill where bill.item_key = i.item_key and bill.waits) then 'moved'
               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
               when i.kind = 'transfer_in' and not exists (select 1 from public.bank_notice_payments notice
                      where notice.tenant_id = v_tenant and 'transfer_in:' || notice.id = i.item_key and (notice.answer is not null or notice.payment_id is not null)) then 'moved'
               when (i.snapshot->>'asked_at')::timestamptz < v_now - interval '6 days' then 'moved'
               when i.kind in ('job_pickup', 'job_workshop', 'job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')
                    and exists (select 1 from jsonb_to_recordset(v_rows) n(kind text, data jsonb)
                                 where n.data#>>'{job,id}' = i.snapshot->>'job_id'
                                   and n.kind in ('job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')) then 'moved'
               when i.kind = 'stock_buy' and i.item_key ~ '^stock:buy:[0-9a-f-]{36}:'
                    and not public.stock_order_placed_internal(v_tenant, split_part(i.item_key, ':', 3)::uuid, i.first_seen_at) then 'moved'
               else 'done' end
       where i.tenant_id = v_tenant and i.day = v_day and i.gone_at is null
         and not exists (select 1 from jsonb_to_recordset(v_rows) n(item_key text) where n.item_key = i.item_key)
         -- Una tarea depende de quién mira: no se da por hecha porque otra
         -- persona no la vea.
         and not (i.kind = 'transfer_in' and exists (select 1 from public.bank_notice_payments notice
                    where notice.tenant_id = v_tenant and 'transfer_in:' || notice.id = i.item_key and notice.state = 'asked'))
         and (i.kind not in ('task', 'tasks_old')
              or exists (select 1 from public.agent_today_marks m
                          where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision in ('done', 'dismissed'))
              or (i.kind = 'task' and not exists (
                    select 1 from public.smart_tasks t
                     where t.tenant_id = v_tenant and 'task:' || t.id = i.item_key and t.status not in ('completed', 'cancelled'))));
    end if;
    -- Lo repartido que avanzó, o cuyo turno terminó (20261231080000).
    begin
      perform public.agent_today_settle_held_internal(v_tenant, v_now, v_rows);
    exception when others then
      raise warning 'agent_today_settle_held: % %', sqlstate, sqlerrm;
    end;
  end if;
  -- Quién está, hasta qué hora y a quién le toca lo que deje. Si falla, la lista sale igual.
  if public.today_handoff_mode_internal(v_tenant) = 'on' then
    begin
      v_team := public.agent_today_team_internal(v_tenant, v_actor, v_now);
    exception when others then
      raise warning 'agent_today_team: % %', sqlstate, sqlerrm;
    end;
  end if;

  -- Cuánto pesa cada cosa y por qué (20261231000000). Si algo falla aquí, la lista sale igual.
  if public.agent_today_weight_mode_internal(v_tenant) <> 'off' then
    begin
      v_weights := public.agent_today_weights_internal(v_tenant, v_actor, v_now, v_rows);
      select coalesce(jsonb_object_agg(r.value->>'key', r.value->'weight'), '{}'::jsonb) into v_weight_of
        from jsonb_array_elements(v_weights->'rows') r;
      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
      -- Ordenada por lo que pesa (20261231002000), para quien ya la ve así.
      if public.agent_today_weight_rules_internal(v_tenant, v_actor) then
        v_arranged := public.agent_today_arranged_internal(v_rows, v_weights);
      end if;
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;
      v_arranged := null;
    end;
  end if;

  select jsonb_build_object(
    'day', v_day,
    'now', v_now,
    'is_owner', v_owner is not null and v_owner = v_actor,
    'hours', (select jsonb_build_object('opens_at', p.opens_at, 'closes_at', p.closes_at)
                from public.workshop_open_periods_internal(v_tenant, v_day, v_day) p order by p.opens_at limit 1),
    'rhythm', public.agent_today_rhythm_internal(v_tenant, v_now),
    -- La app respeta el orden y el grupo que le llegan, sin reglas suyas encima.
    'by_weight', v_arranged is not null,
    'items', coalesce(v_arranged, (
      select jsonb_agg(jsonb_build_object('key', n.item_key, 'kind', n.kind, 'group', n.grp, 'audience', n.audience)
                       || n.data
                       || case when v_weight_of ? n.item_key then jsonb_build_object('weight', v_weight_of->n.item_key) else '{}'::jsonb end order by
               case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
               n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key)
        from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, rank numeric,
                                          sort_at timestamptz, data jsonb, later_until timestamptz)
       where (n.later_until is null or n.later_until <= v_now)
         and (n.audience = 'shop' or v_owner = v_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = v_actor::text)
              and (select public.can_manage_tenant_accounting(v_tenant))))
         and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)), '[]'::jsonb),
    -- Lo que va a contestar la cartola, para quien ve los pagos (20261231020000).
    'waiting', case when (v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))
                      and public.agent_today_kind_reaches_me_internal(v_tenant, 'bill_due') and public.agent_today_statement_mode_internal(v_tenant)
                    then public.agent_today_waiting_internal(v_tenant, v_now) end,
    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
               where n.later_until > v_now and n.audience = 'shop'),
    -- Las que vuelven solas, con lo que espera cada una (20261231211000).
    'returns', case when public.today_return_mode_internal(v_tenant) then coalesce((
      select jsonb_agg(jsonb_build_object('key', n.item_key, 'kind', n.kind, 'group', n.grp, 'audience', n.audience)
                       || n.data || case when n.data ? 'wait' then '{}'::jsonb else jsonb_build_object('wait', jsonb_build_object('for', 'day', 'until', n.later_until)) end
                       order by n.later_until, n.item_key)
        from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, data jsonb, later_until timestamptz)
       where n.later_until > v_now
         and (n.audience = 'shop' or v_owner = v_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = v_actor::text)
              and (select public.can_manage_tenant_accounting(v_tenant))))
         and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)), '[]'::jsonb) end,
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
                           'reopen_id', seen.id, 'actor', '{"kind": "claude", "source": "review"}'::jsonb)) as item, seen.applied_at as at
                    from seen
                    left join public.agent_today_items i on i.tenant_id = v_tenant and i.day = v_day and i.item_key = seen.key
                  union all
                  select jsonb_strip_nulls(jsonb_build_object('key', i.item_key, 'kind', i.kind, 'title', i.snapshot->>'title',
                           'group', i.snapshot->>'group', 'job_id', i.snapshot->>'job_id',
                           'job_number', i.snapshot->>'job_number', 'at', i.gone_at,
                           'actor', public.change_actor_shown_internal(i.done_by, (select public.change_viewer_internal(v_tenant))))), i.gone_at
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
        select did.item, did.at from public.claude_did_internal(v_tenant, v_now - interval '24 hours') did
         limit 40) c), '[]'::jsonb))
    into v_result;
  -- Las claves de cierre son otra lectura de las mismas filas. No se
  -- recortan los items de los clientes anteriores ni se calcula Hoy dos veces.
  return v_result || case when v_team is null then '{}'::jsonb else jsonb_build_object('team', v_team) end
      || public.online_transfer_schedule_internal(v_tenant,v_now)
      -- Lo que se le pasó a Claude, y si se le puede pasar (20261231218000).
      || public.today_claude_internal(v_tenant, v_now)
      || public.agent_today_closing_internal(v_tenant, v_day, v_now, v_rows);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.stock_count_groups_internal(p_tenant_id uuid, p_now timestamp with time zone)
 RETURNS TABLE(place integer, group_key text, label text, products integer, doubtful integer, last_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with items as materialized (
    select i.*, i.stock < 0 or (i.stock > 0 and i.off_web and coalesce(i.counted_at, '-infinity') < p_now - interval '180 days')
           -- El paquete decía «4 pares» y entró uno: nadie lo ha contado desde esa compra.
           or exists (select from public.purchase_invoice_lines line
                        join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
                       where line.tenant_id = p_tenant_id and line.product_id = i.product_id and invoice.status in ('received', 'paid')
                         and (line.source_item->>'raw_pack_count')::numeric > (line.source_item->>'catalog_units_per_purchase')::numeric
                         and line.created_at > coalesce(i.counted_at, '-infinity')) as doubtful
      from public.stock_count_items_internal(p_tenant_id) i where not i.idle
  ), grouped as (
    select i.group_key, min(i.label) as label, count(*)::integer as products, (count(*) filter (where i.doubtful))::integer as doubtful,
           bool_or(i.always) as always, max(i.per_month) as per_month,
           sum(i.cost * abs(i.stock)) filter (where i.doubtful) as at_stake, sum(i.cost * greatest(i.stock, 0)) as value,
           min(coalesce(i.counted_at, '-infinity')) as last_at
      from items i group by i.group_key
  ), due as (
    select g.*, case when g.doubtful > 0 and g.always then 1
                     when g.doubtful > 0 then 2
                     when g.always and g.last_at < p_now - interval '60 days' then 3
                     when g.value >= 10000 and g.last_at < p_now - interval '365 days' then 4 end as turn
      from grouped g
  )
  select (row_number() over (order by d.turn, case when d.turn in (1, 3) then d.per_month else 0 end desc,
                                      coalesce(d.at_stake, d.value) desc, d.label))::integer,
         d.group_key, d.label, d.products, d.doubtful, nullif(d.last_at, '-infinity')
    from due d where d.turn is not null
$function$
;

do $policy$
declare
  v_source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(v_source, '''product_images'', ''store_photo_takes'',', '''product_images'',');
end;
$policy$;

drop function if exists public.store_photos_v1(boolean);
drop function if exists public.store_photo_save_v1(uuid, text, text, jsonb, text);
drop function if exists public.store_photo_missing_v1(uuid, boolean);
drop function if exists public.store_photos_today_internal(uuid, uuid, timestamptz);
drop function if exists public.store_photos_waiting_internal(uuid, timestamptz);
drop function if exists public.store_photos_since_internal(uuid, timestamptz);
drop function if exists public.store_photos_daily_internal(uuid);
drop table if exists public.store_photo_takes;
delete from public.company_settings where key = 'store_photos_daily';

commit;
