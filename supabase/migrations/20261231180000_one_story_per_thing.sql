-- La historia de una cosa se lee en un solo lugar: qué cambió, de qué a qué, cuándo y quién.
--
-- Lo que se sabe de un trabajo está en nueve tablas y ninguna pantalla las juntaba. Dos lecturas:
-- - `change_history_v1(tipo, id)`: la historia de una cosa, lo último primero.
-- - `change_marks_v1(tipo, ids[], datos[])`: lo último de cada dato, y lo último de todo (`last`), para una pantalla o una
--   lista entera en una consulta. Una lista pide sólo `last`.
-- Tipos: job (trabajo), invoice (factura de venta), order (pedido a un proveedor), task (tarea), product (producto; todavía
-- sin pantalla, lo lee el asistente), setting (ajuste del taller; el id es su clave).
-- El asistente las encuentra solo, por su nombre y su descripción (20261219054000): lo que dice ahí es lo que sabe de ellas.
--
-- Cada cambio: {id, at, aspect, what, before, after, amount, label, note, count, quote, chat, then[], undo_id, actor}. La
-- marca de un pago trae además `times`: cuántos hay. El último no dice de quién es el total.
-- La base manda códigos, cifras y nombres propios; las palabras las pone la app (`change_mark_copy.dart`).
--
-- `actor`: {kind, source, name, user_id, there, mine, cause}. Vacío: no se sabe quién fue.
-- - `mine`: lo hizo la misma persona que mira. La pantalla no lo marca (dueño, 2026-12-29: a la vista sólo lo que tiene
--   que estar); en la historia sí sale.
-- - Lo que se movió solo lo firma `system`, con quien lo causó en `cause`. En la historia va dentro de lo que lo causó
--   (`then`): una operación, una historia.
-- - `there`: la cuenta es de alguien que no estaba en el taller. No se afirma quién fue. Los nombres de quienes estaban
--   los ven su dueño y quien lleva la asistencia; los demás reciben la lista vacía.
-- - `also`: sí estaba, con otros que también usan el computador. Lo ven los mismos que ven los nombres.
-- - Un teléfono es de su dueño: ahí no hay duda.
--
-- Interruptor: `change_marks_mode` en `off` (company_settings) deja las pantallas sin marcas.
--
-- `undo_change_v1(undo_id)`: deshace lo que Claude aplicó o lo que se movió solo, si sigue siendo lo último de ese dato.
--
-- Contrato: docs/architecture/quien-hizo-cada-cambio.md. Prueba: supabase/tests/one_story_per_thing.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231180000_one_story_per_thing.sql

begin;

set local lock_timeout = '3s';

-- 1. Quién fue: la firma, más lo que dicen las marcas de entrada. Completo; para mostrarlo pasa por la función que sigue.
create or replace function public.change_actor_read_internal(
  p_tenant_id uuid, p_raw jsonb, p_user_id uuid, p_at timestamptz, p_auto boolean, p_viewer uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_user uuid := coalesce(nullif(p_raw->>'user_id', '')::uuid, p_user_id);
  v_phone boolean := coalesce(p_raw->>'on', '') in ('android', 'ios', 'web_phone');
  v_actor jsonb;
  v_name text;
  v_shop jsonb;
begin
  if p_raw->>'kind' is null or p_raw->>'source' = 'function' then
    -- De antes, o por una puerta que todavía no está en la lista: lo que diga el usuario de la fila, o nadie.
    if v_user is not null then
      v_actor := '{"kind": "person", "source": "app"}'::jsonb;
    end if;
  else
    v_actor := jsonb_build_object('kind', p_raw->>'kind', 'source', p_raw->>'source');
  end if;

  if v_actor->>'kind' = 'person' then
    v_name := coalesce(p_raw->>'name', public.erp_actor_display_name(v_user, p_tenant_id));
    if v_name is null then
      v_actor := null;
    else
      v_actor := v_actor || jsonb_build_object('user_id', v_user, 'name', v_name);
      -- Un teléfono es de su dueño: sólo se pregunta si es el de quien mira.
      if not v_phone or v_user = p_viewer then
        v_shop := public.shop_person_at_internal(p_tenant_id, v_user, p_at, v_phone);
        v_actor := v_actor || jsonb_build_object('person', coalesce(v_shop#>>'{person,employee_id}', v_shop#>>'{person,user_id}'));
        if not v_phone and (v_shop->>'away')::boolean then
          v_actor := v_actor || jsonb_build_object('there',
            (select jsonb_agg(split_part(h.value->>'name', ' ', 1) order by h.ordinality)
               from jsonb_array_elements(v_shop->'here') with ordinality h));
        elsif not v_phone and not (v_shop->>'sure')::boolean then
          -- Estaba, y no solo: el computador es de todos.
          v_actor := v_actor || jsonb_build_object('also',
            (select jsonb_agg(split_part(h.value->>'name', ' ', 1) order by h.ordinality)
               from jsonb_array_elements(v_shop->'here') with ordinality h
              where (h.value->>'uses_erp')::boolean and h.value->>'employee_id' is distinct from v_shop#>>'{account,employee_id}'));
        end if;
      end if;
    end if;
  end if;

  if p_auto or coalesce((p_raw->>'auto')::boolean, false) then
    return jsonb_strip_nulls(jsonb_build_object('kind', 'system', 'source', 'rule', 'cause', v_actor));
  end if;
  return jsonb_strip_nulls(v_actor);
end;
$$;

-- Quién mira: su cuenta, quién está frente a ese equipo ahora, y si puede leer los nombres de la asistencia.
create or replace function public.change_viewer_internal(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_device text;
  v_here jsonb;
begin
  v_device := public.change_device_internal(nullif(current_setting('request.headers', true), '')::jsonb);
  v_here := public.shop_person_at_internal(p_tenant_id, auth.uid(), clock_timestamp(),
                                           coalesce(v_device in ('android', 'ios', 'web_phone'), false));
  return jsonb_build_object('user_id', auth.uid(), 'names', public.can_manage_tenant_hr(p_tenant_id),
    'person', coalesce(v_here#>>'{person,employee_id}', v_here#>>'{person,user_id}'));
exception when others then
  -- «Hoy» también pregunta: sin saberlo, todo sale con su marca y sin nombres.
  return jsonb_build_object('user_id', auth.uid(), 'names', false);
end;
$$;

-- Lo mismo, para quien mira. `mine`: lo hizo esa misma persona, y la pantalla no lo marca. No basta la cuenta: el
-- computador del taller queda con la de uno y lo usan todos. Los nombres de quiénes estaban los ven el dueño de la
-- cuenta y quien lleva la asistencia.
create or replace function public.change_actor_shown_internal(p_actor jsonb, p_viewer jsonb)
returns jsonb
language plpgsql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if p_actor is null then
    return null;
  end if;
  return p_actor - 'person'
    - case when coalesce((p_viewer->>'names')::boolean, false) or p_actor->>'user_id' = p_viewer->>'user_id' then '' else 'also' end
    || case when p_actor->>'kind' = 'person' and p_actor->>'user_id' = p_viewer->>'user_id'
                 and p_actor->>'person' is not distinct from p_viewer->>'person'
            then '{"mine": true}'::jsonb else '{}'::jsonb end
    || case when p_actor ? 'there' and not coalesce((p_viewer->>'names')::boolean, false)
                 and p_actor->>'user_id' is distinct from p_viewer->>'user_id'
            then '{"there": []}'::jsonb else '{}'::jsonb end
    || case when p_actor ? 'cause'
            then jsonb_build_object('cause', public.change_actor_shown_internal(p_actor->'cause', p_viewer) - 'mine') else '{}'::jsonb end;
end;
$$;

-- 2. Lo que pasó con un trabajo.
create or replace function public.change_events_job_internal(p_tenant_id uuid, p_ids uuid[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with jobs as materialized (
    select j.id, j.created_at, j.created_by, j.invoice_id
      from public.mechanic_jobs j
     where j.tenant_id = p_tenant_id and j.id = any (p_ids)
  )
  select j.id::text, 'job:' || j.id, j.created_at, 'created', null, null, null, null::numeric, null, null, null::integer,
         (select t.change_actor from public.mechanic_job_timeline t
           where t.job_id = j.id and t.event_type = 'created' order by t.created_at limit 1),
         j.created_by, false, false
    from jobs j
  union all
  -- Los cambios de estado que cuentan: ni uno deshecho ni su deshacer.
  select j.id::text, 'status:' || t.id, t.occurred_at, 'status', t.step,
         coalesce((select s.name from public.job_statuses s where s.id = t.from_status_id), t.from_status),
         coalesce((select s.name from public.job_statuses s where s.id = t.to_status_id), t.to_status),
         null, null, nullif(btrim(t.reason_note), ''), null,
         t.change_actor, t.actor_user_id, coalesce(t.step_source = 'accion', false), false
    from jobs j
    join public.mechanic_job_status_transitions t on t.tenant_id = p_tenant_id and t.job_id = j.id
   where t.from_status is not null and t.undoes_transition_id is null
     and not exists (select 1 from public.mechanic_job_status_transitions undo where undo.undoes_transition_id = t.id)
  union all
  select j.id::text, 'quote:' || v.id, v.first_sent_at, 'quote', 'sent', null, null, v.total, null, null, v.version,
         case when v.source = 'envio' then v.change_actor end, v.sent_by, false, false
    from jobs j
    join public.mechanic_job_quote_versions v on v.tenant_id = p_tenant_id and v.job_id = j.id
   where v.first_sent_at is not null
  union all
  -- Una aprobación es de cuando quedó anotada; las que se rescataron de antes, de cuando dijo que sí.
  select j.id::text, 'approval:' || a.id, case when a.operation_key like 'backfill:%' then a.approved_at else a.created_at end,
         'approval', a.scope, null, null, a.approved_total, null, a.channel, null,
         coalesce(a.change_actor, case when a.channel = 'whatsapp_button' and a.actor_id is null
                                       then '{"kind": "customer", "source": "whatsapp"}'::jsonb end),
         a.actor_id, false, false
    from jobs j
    join public.mechanic_job_approvals a on a.tenant_id = p_tenant_id and a.job_id = j.id
  union all
  select j.id::text, 'approval_undone:' || a.id, a.undone_at, 'approval', 'undone', null, null, a.approved_total, null,
         nullif(btrim(a.undo_reason), ''), null, null, a.undone_by, false, false
    from jobs j
    join public.mechanic_job_approvals a on a.tenant_id = p_tenant_id and a.job_id = j.id
   where a.undone_at is not null
  union all
  -- Las líneas que entraron juntas son una sola cosa; las de la recepción ya son parte de ella.
  select j.id::text, 'lines:' || j.id || ':' || extract(epoch from t.created_at)::text, t.created_at, 'line', 'added',
         null, null, null, left(string_agg(t.new_value, ' · ' order by t.new_value), 240), null, count(*)::integer,
         (array_agg(t.change_actor))[1], null, false, false
    from jobs j
    join public.mechanic_job_timeline t on t.job_id = j.id and t.event_type = 'parts_added'
   where t.created_at > j.created_at + interval '10 seconds'
   group by j.id, t.created_at
  union all
  select j.id::text, 'gone:' || d.id, d.declined_at, 'line', case d.origin when 'declined' then 'declined' else 'removed' end,
         null, null, d.total_price, d.product_name, null, null, d.change_actor, d.declined_by, false, false
    from jobs j
    join public.mechanic_job_declined_items d on d.tenant_id = p_tenant_id and d.job_id = j.id
   where d.origin in ('declined', 'left') and not (d.item ? 'quantity_before')
  union all
  select j.id::text, 'change:' || c.id, c.at,
         case c.field when 'customer_id' then 'customer' when 'bike_id' then 'bike' when 'discount_amount' then 'discount'
                      when 'client_request' then 'request' when 'work_performed' then 'work' else c.field end,
         null,
         case c.field when 'customer_id' then (select x.name from public.customers x where x.id::text = c.before and x.tenant_id = p_tenant_id)
                      when 'bike_id' then (select nullif(btrim(concat_ws(' ', x.brand, x.model)), '') from public.bikes x where x.id::text = c.before and x.tenant_id = p_tenant_id)
                      else c.before end,
         case c.field when 'customer_id' then (select x.name from public.customers x where x.id::text = c.after and x.tenant_id = p_tenant_id)
                      when 'bike_id' then (select nullif(btrim(concat_ws(' ', x.brand, x.model)), '') from public.bikes x where x.id::text = c.after and x.tenant_id = p_tenant_id)
                      else c.after end,
         null, null, null, null, c.change_actor, null, false, false
    from jobs j
    join public.record_changes c on c.tenant_id = p_tenant_id and c.record_kind = 'job' and c.record_id = j.id::text
  union all
  select j.id::text, 'change:' || c.id, c.at, 'line', case c.field when 'unit_price' then 'price' else c.field end,
         c.before, c.after, null, c.label, null, null, c.change_actor, null, false, false
    from jobs j
    join public.record_changes c on c.tenant_id = p_tenant_id and c.record_kind = 'line' and c.parent_id = j.id
  union all
  select j.id::text, 'payment:' || p.id, p.created_at, 'payment', 'paid', null, null, p.amount,
         (select m.name from public.payment_methods m where m.id = p.payment_method_id), null, null,
         o.change_actor, o.actor_id, false, false
    from jobs j
    join public.sales_payments p on p.invoice_id = j.invoice_id and p.tenant_id = p_tenant_id and p.deleted_at is null
    left join lateral (
      select op.change_actor, op.actor_id from public.inventory_accounting_operations op
       where op.tenant_id = p_tenant_id and op.document_type = 'sales_payment' and op.document_id = p.id and op.action = 'insert'
       order by op.created_at limit 1) o on true
  union all
  select j.id::text, 'reception:' || r.id, r.accepted_at, 'reception', r.method, null, null, null, null, null, null,
         jsonb_build_object('kind', 'customer', 'source', r.method), null, false, false
    from jobs j
    join public.mechanic_job_reception_acceptances r on r.tenant_id = p_tenant_id and r.job_id = j.id
  union all
  -- Lo que rodea al trabajo sin cambiarlo: está en la historia y no en la marca.
  select j.id::text, 'notice:' || n.id, n.sent_at, 'notice', n.kind, null, null, null, null, n.channel, null,
         '{"kind": "system", "source": "rule"}'::jsonb, null, false, true
    from jobs j
    join public.workshop_customer_notices n on n.tenant_id = p_tenant_id and n.job_id = j.id
   where n.state = 'sent' and n.sent_at is not null
  union all
  select j.id::text, 'task:' || e.id, e.created_at, 'task', e.event_type, null, null, null, left(t.title, 160), null, null,
         e.change_actor, e.actor_user_id, false, true
    from jobs j
    join public.smart_tasks t on t.linked_job_id = j.id and t.tenant_id = p_tenant_id and t.visibility is distinct from 'private'
    join public.smart_task_events e on e.task_id = t.id and e.tenant_id = p_tenant_id
   where e.event_type in ('created', 'completed', 'cancelled')
$$;

-- 3. Lo que pasó con una factura de venta: en qué quedó, su total y cada pago.
create or replace function public.change_events_invoice_internal(p_tenant_id uuid, p_ids uuid[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with ops as materialized (
    select o.* from public.inventory_accounting_operations o
     where o.tenant_id = p_tenant_id and o.document_type = 'sales_invoice' and o.document_id = any (p_ids)
       and o.outcome = 'completed'
  )
  select o.document_id::text, 'invoice:' || o.id, o.started_at, 'created', null, null, o.new_status,
         (o.after_snapshot->>'total')::numeric, null, o.source_channel, null::integer, o.change_actor, o.actor_id, false, false
    from ops o where o.action = 'insert'
  union all
  select o.document_id::text, 'invoice:' || o.id, o.started_at, 'status', null, o.old_status, o.new_status,
         null, null, o.source_channel, null, o.change_actor, o.actor_id, false, false
    from ops o where o.action = 'update' and o.old_status is distinct from o.new_status
  union all
  select o.document_id::text, 'total:' || o.id, o.started_at, 'total', null,
         trim_scale((o.before_snapshot->>'total')::numeric)::text, trim_scale((o.after_snapshot->>'total')::numeric)::text,
         null, null, null, null, o.change_actor, o.actor_id, false, false
    from ops o
   where o.action = 'update' and (o.before_snapshot->>'total')::numeric is distinct from (o.after_snapshot->>'total')::numeric
     and (o.before_snapshot->>'total')::numeric <> 0
  union all
  select p.invoice_id::text, 'payment:' || p.id, p.created_at, 'payment', 'paid', null, null, p.amount,
         (select m.name from public.payment_methods m where m.id = p.payment_method_id), null, null,
         o.change_actor, o.actor_id, false, false
    from public.sales_payments p
    left join lateral (
      select op.change_actor, op.actor_id from public.inventory_accounting_operations op
       where op.tenant_id = p_tenant_id and op.document_type = 'sales_payment' and op.document_id = p.id and op.action = 'insert'
       order by op.created_at limit 1) o on true
   where p.tenant_id = p_tenant_id and p.invoice_id = any (p_ids) and p.deleted_at is null
  union all
  select p.invoice_id::text, 'payment_gone:' || p.id, p.deleted_at, 'payment', 'removed', null, null, p.amount,
         (select m.name from public.payment_methods m where m.id = p.payment_method_id), null, null, null, p.deleted_by, false, false
    from public.sales_payments p
   where p.tenant_id = p_tenant_id and p.invoice_id = any (p_ids) and p.deleted_at is not null
$$;

-- 4. Lo que pasó con un pedido. Lo que dicen el correo y el portal lo dijo el proveedor, lo lea quien lo lea.
create or replace function public.change_events_order_internal(p_tenant_id uuid, p_ids uuid[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select e.order_id::text, 'order:' || e.id, e.occurred_at,
         case when e.kind in ('received', 'registered') then 'received' when e.kind in ('ordered', 'invoiced') then e.kind
              else 'shipment' end,
         e.kind, null, null, null::numeric, null, null, null::integer,
         case when e.source_type in ('mail', 'portal') then jsonb_build_object('kind', 'supplier', 'source', e.source_type)
              else e.change_actor end,
         case when e.source_type in ('purchase_invoice', 'purchase_receipt') then
           (select o.actor_id from public.inventory_accounting_operations o
             where o.tenant_id = p_tenant_id and o.document_type = e.source_type and o.document_id::text = e.source_id
               and o.actor_id is not null order by o.created_at limit 1) end,
         false, false
    from public.supplier_order_events e
   where e.tenant_id = p_tenant_id and e.order_id = any (p_ids)
$$;

-- Lo que pasó con una tarea.
create or replace function public.change_events_task_internal(p_tenant_id uuid, p_ids uuid[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select e.task_id::text, 'task:' || e.id, e.created_at, 'task', e.event_type, null, null, null::numeric, null, null,
         null::integer, e.change_actor, e.actor_user_id, false, false
    from public.smart_task_events e
   where e.tenant_id = p_tenant_id and e.task_id = any (p_ids)
$$;

-- Lo que pasó con un producto: su precio, su nombre, su proveedor y lo suyo en la web.
create or replace function public.change_events_product_internal(p_tenant_id uuid, p_ids uuid[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select c.product_id::text, 'price:' || c.id, c.changed_at, 'price', null, trim_scale(c.old_price)::text, trim_scale(c.new_price)::text,
         null::numeric, null, null, null::integer, c.change_actor, c.actor, false, false
    from public.product_price_changes c
   where c.tenant_id = p_tenant_id and c.product_id = any (p_ids)
  union all
  select c.record_id, 'change:' || c.id, c.at,
         case c.field when 'supplier_id' then 'supplier' when 'show_on_website' then 'on_website' else c.field end, null,
         case when c.field = 'supplier_id' then (select x.name from public.suppliers x where x.id::text = c.before and x.tenant_id = p_tenant_id)
              else c.before end,
         case when c.field = 'supplier_id' then (select x.name from public.suppliers x where x.id::text = c.after and x.tenant_id = p_tenant_id)
              else c.after end,
         null, null, null, null, c.change_actor, null, false, false
    from public.record_changes c
   where c.tenant_id = p_tenant_id and c.record_kind = 'product' and c.record_id = any (p_ids::text[])
$$;

create or replace function public.change_events_internal(p_tenant_id uuid, p_kind text, p_ids text[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_ids uuid[];
begin
  if p_kind = 'setting' then
    return query
      select c.record_id, 'change:' || c.id, c.at, 'value'::text, null::text, c.before, c.after, null::numeric, null::text,
             null::text, null::integer, c.change_actor, null::uuid, false, false
        from public.record_changes c
       where c.tenant_id = p_tenant_id and c.record_kind = 'setting' and c.record_id = any (p_ids);
    return;
  end if;
  select array_agg(x::uuid) into v_ids from unnest(p_ids) x
   where x ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  if p_kind = 'job' then
    return query select * from public.change_events_job_internal(p_tenant_id, v_ids);
  elsif p_kind = 'invoice' then
    return query select * from public.change_events_invoice_internal(p_tenant_id, v_ids);
  elsif p_kind = 'order' then
    return query select * from public.change_events_order_internal(p_tenant_id, v_ids);
  elsif p_kind = 'task' then
    return query select * from public.change_events_task_internal(p_tenant_id, v_ids);
  elsif p_kind = 'product' then
    return query select * from public.change_events_product_internal(p_tenant_id, v_ids);
  else
    raise exception 'change_kind_unknown' using errcode = '22023';
  end if;
end;
$$;

-- 5. Un cambio, dicho para una pantalla. `p_last`: es lo último de ese dato.
create or replace function public.change_row_internal(
  p_tenant_id uuid, p_kind text, p_event jsonb, p_viewer jsonb, p_last boolean)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_raw jsonb := nullif(p_event->'raw_actor', 'null'::jsonb);
  v_at timestamptz := (p_event->>'at')::timestamptz;
  v_aspect text := p_event->>'aspect';
  v_action uuid;
  v_quote text;
  v_chat uuid;
  v_state text;
begin
  -- Lo que salió de un chat trae la frase, el chat y cómo se deshace.
  if p_kind = 'job' and v_raw->>'source' in ('chat', 'proposal') and v_aspect in ('deadline', 'approval', 'status', 'task') then
    select a.id, a.quote, a.conversation_id, a.state into v_action, v_quote, v_chat, v_state
      from public.chat_review_actions a
     where a.tenant_id = p_tenant_id and a.job_id = (p_event->>'record_id')::uuid
       and a.applied_at between v_at - interval '5 seconds' and v_at + interval '5 seconds'
       and a.kind = case v_aspect when 'deadline' then 'deadline' when 'task' then 'task'
                                  when 'approval' then 'quote_approval' else a.kind end
     order by abs(extract(epoch from (a.applied_at - v_at))), a.id
     limit 1;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'id', p_event->>'event_id', 'at', v_at, 'aspect', v_aspect, 'what', p_event->>'what',
    'before', p_event->>'before', 'after', p_event->>'after', 'amount', trim_scale((p_event->>'amount')::numeric),
    'label', p_event->>'label', 'note', p_event->>'note', 'count', p_event->'count',
    'quote', left(v_quote, 240), 'chat', v_chat,
    'undo_id', case when p_last and v_state = 'applied' and v_aspect <> 'task' then 'chat_action:' || v_action end))
    || jsonb_build_object('actor', public.change_actor_shown_internal(
         public.change_actor_read_internal(p_tenant_id, v_raw, nullif(p_event->>'user_id', '')::uuid, v_at,
           coalesce((p_event->>'auto')::boolean, false), (p_viewer->>'user_id')::uuid), p_viewer));
end;
$$;

-- 6. La historia de una cosa.
create or replace function public.change_history_v1(
  p_kind text, p_id text, p_before timestamptz default null, p_limit integer default 60)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_limit integer := least(greatest(coalesce(p_limit, 60), 1), 200);
  v_viewer jsonb;
  v_rows jsonb;
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  v_viewer := public.change_viewer_internal(v_tenant);
  with events as materialized (
    select e.*, coalesce(e.auto or (e.raw_actor->>'auto')::boolean, false) as alone,
           row_number() over (partition by e.aspect order by e.at desc, e.event_id desc) as rank
      from public.change_events_internal(v_tenant, p_kind, array[p_id]) e
     where e.at is not null
  ), folded as (
    select e.*, case when e.alone then (
             select c.event_id from events c
              where not c.alone and not c.minor and c.aspect <> 'created'
                and (c.raw_actor->>'tx' = e.raw_actor->>'tx' or c.at between e.at - interval '3 seconds' and e.at + interval '3 seconds')
              order by abs(extract(epoch from (c.at - e.at))), c.event_id limit 1) end as cause_id
      from events e
  ), page as (
    select f.* from folded f
     -- Con «=»: dos cosas de un mismo guardado tienen la misma hora, y la página puede cortar entre ellas. Quien pide la
     -- siguiente ya sabe cuáles tiene.
     where f.cause_id is null and (p_before is null or f.at <= p_before)
     order by f.at desc, f.event_id desc
     limit v_limit + 1
  )
  select jsonb_agg(
           public.change_row_internal(v_tenant, p_kind, to_jsonb(p), v_viewer, p.rank = 1)
           || coalesce((select jsonb_build_object('then', jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                          'aspect', f.aspect, 'what', f.what, 'before', f.before, 'after', f.after)) order by f.at))
                          from folded f where f.cause_id = p.event_id having count(*) > 0), '{}'::jsonb)
           order by p.at desc, p.event_id desc)
    into v_rows
    from page p;
  v_rows := coalesce(v_rows, '[]'::jsonb);
  return jsonb_build_object('kind', p_kind, 'id', p_id,
    'changes', case when jsonb_array_length(v_rows) > v_limit then v_rows - v_limit else v_rows end,
    'more', jsonb_array_length(v_rows) > v_limit);
end;
$$;

-- 7. Lo último de cada dato, para una pantalla o una lista.
create or replace function public.change_marks_v1(p_kind text, p_ids text[], p_slots text[] default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_viewer jsonb;
  v_marks jsonb;
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_ids), 0) > 400 then
    raise exception 'change_marks_too_many' using errcode = '22023';
  end if;
  -- Sin marcas, la pantalla se ve como antes.
  if exists (select 1 from public.company_settings s
              where s.tenant_id = v_tenant and s.key = 'change_marks_mode' and s.value = 'off') then
    return '{}'::jsonb;
  end if;
  v_viewer := public.change_viewer_internal(v_tenant);
  with events as materialized (
    select e.*, coalesce(e.auto or (e.raw_actor->>'auto')::boolean, false) as alone,
           count(*) filter (where e.aspect = 'payment' and e.what <> 'removed') over (partition by e.record_id, e.aspect) as times
      from public.change_events_internal(v_tenant, p_kind, p_ids) e
     where not e.minor and e.at is not null
  ), latest as (
    (select distinct on (e.record_id, e.aspect) e.record_id, e.aspect as slot, e.event_id
       from events e where p_slots is null or e.aspect = any (p_slots)
      order by e.record_id, e.aspect, e.at desc, e.event_id desc)
    union all
    -- Lo que se movió solo cede su lugar a lo que lo causó.
    (select distinct on (e.record_id) e.record_id, 'last', e.event_id
       from events e where p_slots is null or 'last' = any (p_slots)
      order by e.record_id, case when e.alone then e.at - interval '3 seconds' else e.at end desc, e.event_id desc)
  ), chosen as materialized (
    select e.record_id, e.event_id,
           public.change_row_internal(v_tenant, p_kind,
             -- Lo que se movió solo y no dice por quién toma el autor de lo que lo causó.
             to_jsonb(e) || coalesce((
               select jsonb_build_object('raw_actor', c.raw_actor, 'user_id', c.user_id) from events c
                where e.alone and e.raw_actor is null and e.user_id is null
                  and c.record_id = e.record_id and not c.alone and c.aspect <> 'created'
                  and c.at between e.at - interval '3 seconds' and e.at + interval '3 seconds'
                order by abs(extract(epoch from (c.at - e.at))), c.event_id limit 1), '{}'::jsonb), v_viewer,
             exists (select 1 from latest l where l.event_id = e.event_id and l.record_id = e.record_id and l.slot = e.aspect))
             || case when e.aspect = 'payment' then jsonb_build_object('times', e.times) else '{}'::jsonb end as mark
      from events e
     where (e.record_id, e.event_id) in (select l.record_id, l.event_id from latest l)
  )
  select jsonb_object_agg(x.record_id, x.marks) into v_marks
    from (select l.record_id, jsonb_object_agg(l.slot, c.mark) as marks
            from latest l join chosen c on c.record_id = l.record_id and c.event_id = l.event_id
           group by l.record_id) x;
  return coalesce(v_marks, '{}'::jsonb);
end;
$$;

-- 8. Deshacer, si sigue siendo lo último de ese dato.
create or replace function public.undo_change_v1(p_undo_id text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_kind text := split_part(coalesce(p_undo_id, ''), ':', 1);
  v_id uuid;
  v_action public.chat_review_actions%rowtype;
  v_move public.mechanic_job_status_transitions%rowtype;
  v_note text;
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  begin
    v_id := split_part(p_undo_id, ':', 2)::uuid;
  exception when others then
    raise exception 'undo_unknown' using errcode = '22023';
  end;

  if v_kind = 'chat_action' then
    select * into v_action from public.chat_review_actions a where a.id = v_id and a.tenant_id = v_tenant;
    if not found then
      raise exception 'undo_not_found' using errcode = 'P0002';
    end if;
    if v_action.state <> 'applied' then
      return jsonb_build_object('undone', false, 'why', 'already');
    end if;
    -- Alguien lo cambió después, aunque haya quedado igual: esa decisión ya no es de Claude.
    if v_action.kind = 'deadline' and exists (
         select 1 from public.record_changes c
          where c.tenant_id = v_tenant and c.record_kind = 'job' and c.record_id = v_action.job_id::text and c.field = 'deadline'
            and c.at > v_action.applied_at + interval '5 seconds') then
      return jsonb_build_object('undone', false, 'why', 'changed_later');
    end if;
    perform public.chat_review_action_command_v1(v_tenant, v_id, 'undo');
    select a.result->>'undo_note' into v_note from public.chat_review_actions a where a.id = v_id;
    return jsonb_strip_nulls(jsonb_build_object('undone', v_note is null, 'why', case when v_note is not null then 'changed_later' end));
  elsif v_kind = 'status' then
    select * into v_move from public.mechanic_job_status_transitions t where t.id = v_id and t.tenant_id = v_tenant;
    if not found then
      raise exception 'undo_not_found' using errcode = 'P0002';
    end if;
    if exists (select 1 from public.mechanic_job_status_transitions u where u.undoes_transition_id = v_id) then
      return jsonb_build_object('undone', false, 'why', 'already');
    end if;
    v_note := public.claude_unmove_job_internal(v_tenant, v_move.job_id, v_id, 'change-undo:' || v_id::text);
    return jsonb_strip_nulls(jsonb_build_object('undone', v_note is null, 'why', case when v_note is not null then 'changed_later' end));
  end if;
  raise exception 'undo_unknown' using errcode = '22023';
end;
$$;

revoke all on function public.change_actor_read_internal(uuid, jsonb, uuid, timestamptz, boolean, uuid) from public, anon, authenticated, service_role;
revoke all on function public.change_actor_shown_internal(jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.change_viewer_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.change_events_job_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.change_events_invoice_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.change_events_order_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.change_events_task_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.change_events_product_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.change_events_internal(uuid, text, text[]) from public, anon, authenticated, service_role;
revoke all on function public.change_row_internal(uuid, text, jsonb, jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.change_history_v1(text, text, timestamptz, integer) from public, anon, authenticated, service_role;
revoke all on function public.change_marks_v1(text, text[], text[]) from public, anon, authenticated, service_role;
revoke all on function public.undo_change_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.change_history_v1(text, text, timestamptz, integer) to authenticated;
grant execute on function public.change_marks_v1(text, text[], text[]) to authenticated;
grant execute on function public.undo_change_v1(text) to authenticated;

comment on function public.change_history_v1(text, text, timestamptz, integer) is
  'Quién cambió qué y cuándo: la historia de un trabajo (job), factura de venta (invoice), pedido a proveedor (order), tarea (task), '
  'producto (product) o ajuste (setting; el id es su clave). Cada cambio trae antes, después, hora y autor: person, claude (la IA), '
  'customer (el cliente), supplier o system (se movió solo; cause dice por quién). Con there, la cuenta es de alguien que no estaba en el '
  'taller: no se sabe quién fue y no se acusa a nadie. Sin actor, no quedó anotado. Se anota desde el 29-12-2026.';
comment on function public.change_marks_v1(text, text[], text[]) is
  'Lo último que cambió en cada dato de varias cosas a la vez, y quién lo hizo. Mismos tipos y autores que change_history_v1; el '
  'dato last es lo último de todo.';
comment on function public.undo_change_v1(text) is
  'Deshace lo que Claude aplicó o lo que se movió solo, con el undo_id que trae la historia, si sigue siendo lo último de ese dato.';

commit;
