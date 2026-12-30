-- «Después» espera a que pase algo, y no sólo un día.
--
-- Una fila de «Hoy» se podía dejar para otro día y nada más. Pero casi nada de lo que se deja espera un día: espera que alguien conteste, que
-- llegue la pieza, que aparezca en el banco. Mientras tanto la fila seguía a la vista, o volvía sin que nada hubiera cambiado.
--
--   · Cada fila trae qué puede esperar (`ways`), lo más probable primero, y siempre con un tope: pasado ese día vuelve igual y dice que todavía
--     no. Nada se pierde.
--   · Lo que espera queda en su marca de siempre (`agent_today_marks`, decisión `later`), con qué espera en `waits_for`. Sin eso es un día, como
--     lo dejan las versiones instaladas.
--   · Se mira al leer la lista: no hay reloj nuevo ni se escribe nada cuando se cumple. Al volver trae qué pasó (`returned`).
--   · Las que esperan van aparte (`returns`), para verlas y traerlas de vuelta.
--
-- Los topes salen de lo medido en 90 días: después del último mensaje del taller, tres de cada cuatro clientes contestan en un día y pasados dos
-- casi nadie más; de los proveedores, nueve de cada diez en una hora. Una cartola llega dos o tres veces al mes.
--
-- Interruptor: `company_settings.today_return_mode` = `on`. Sin esa fila todo sigue como hoy; la app de prueba de quien administra lo ve igual.
-- Contrato: docs/architecture/hoy-cada-fila.md. Prueba: supabase/tests/today_comes_back_when_it_happens.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231211000_today_comes_back_when_it_happens.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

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

create function public.today_return_mode_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from public.company_settings setting
                  where setting.tenant_id = p_tenant_id and setting.key = 'today_return_mode' and lower(btrim(setting.value)) = 'on')
      or public.trying_new_things_internal(p_tenant_id)
$$;

alter table public.agent_today_marks
  add column waits_for jsonb check (waits_for is null or (jsonb_typeof(waits_for) = 'object' and waits_for->>'for' in ('reply', 'part', 'bank', 'visit', 'day')));
comment on column public.agent_today_marks.waits_for is
  'Qué se espera para que la fila vuelva: que conteste un chat, que llegue una pieza, la cartola, una visita o un día. `until` es el tope. Nulo: sólo el día.';

-- 1. Si ya pasó lo que se esperaba -----------------------------------------------------------------------------------------------------------------

-- Nulo mientras se espera. `what` dice qué pasó: lo que se esperaba, `gone` si ya no hace falta, o `late` si se llegó al tope.
create function public.agent_today_wait_over_internal(p_tenant_id uuid, p_now timestamptz, p_wait jsonb, p_since timestamptz, p_until timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_what text := p_wait->>'for';
  v_at timestamptz;
begin
  if v_what = 'reply' then
    select min(message.created_at) into v_at
      from public.messages message
     where message.conversation_id = (p_wait->>'conversation')::uuid and message.tenant_id = p_tenant_id
       and message.message_direction = 'inbound' and message.created_at > p_since;
  elsif v_what = 'part' then
    -- Llegó la caja, aunque todavía no se ingrese; o ya está aquí, o puesta.
    select max(coalesce((part.item#>>'{order,arrived_at}')::timestamptz, need.updated_at)),
           case when bool_or(part.item is not null or need.supply_state in ('received', 'covered') or need.usage_state in ('installed', 'reconciled')) then 'part' else 'gone' end
      into v_at, v_what
      from public.supply_needs need
      left join lateral (
        select one.value as item
          from jsonb_array_elements(case when need.supply_state in ('received', 'covered', 'cancelled') or need.usage_state <> 'pending' then '[]'::jsonb
                 else public.job_parts_read_internal(p_tenant_id, array[need.mechanic_job_id], p_now) end) job
          cross join lateral jsonb_array_elements(job.value->'parts') one
         where one.value->>'id' = need.id::text and one.value->>'step' = 'arrived' limit 1) part on true
     where need.tenant_id = p_tenant_id and need.id in (select value::uuid from jsonb_array_elements_text(p_wait->'needs'))
    having bool_and(part.item is not null or need.supply_state in ('received', 'covered', 'cancelled') or need.usage_state <> 'pending');
  elsif v_what = 'bank' then
    -- Una transferencia puede cargarse hasta tres días después. Si la cartola ya pasó por ahí y la fila sigue, es que no estaba.
    select seen.read_on::timestamp at time zone zone.name into v_at
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
      cross join lateral public.bank_statement_through_internal(p_tenant_id, p_now) seen
     where seen.through >= (p_since at time zone zone.name)::date + 3;
  end if;
  return case when v_at is not null then jsonb_build_object('what', v_what, 'at', v_at)
              when p_until <= p_now then jsonb_build_object('what', 'late', 'at', p_until) end;
end;
$$;

-- 2. Qué puede esperar cada fila -------------------------------------------------------------------------------------------------------------------

create function public.agent_today_ways_internal(p_tenant_id uuid, p_now timestamptz, p_rows jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_today date;
  v_parts jsonb := '[]'::jsonb;
  v_rows jsonb;
begin
  if not public.today_return_mode_internal(p_tenant_id) then
    return p_rows;
  end if;
  v_today := (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
  if public.job_parts_wait_mode(p_tenant_id) <> 'off' then
    v_parts := public.job_parts_read_internal(p_tenant_id, array(
      select distinct (r.value#>>'{data,job,id}')::uuid from jsonb_array_elements(p_rows) r where r.value#>>'{data,job,id}' is not null), p_now);
  end if;
  with opens as materialized (
    select period.open_day as day, min(period.opens_at) as at
      from public.workshop_open_periods_internal(p_tenant_id, v_today + 1, v_today + 28) period group by 1
  ), rows as materialized (
    select r.item, r.n, r.item->>'kind' as kind, r.item#>>'{data,job,id}' as job_id, r.item#>>'{data,conversation_id}' as chat_id,
           -- El último mensaje es nuestro: falta que conteste.
           r.item#>>'{data,chat,from_customer}' = 'false' as asked,
           nullif(split_part(btrim(coalesce(r.item#>>'{data,customer,name}', '')), ' ', 1), '') as who,
           r.item#>>'{data,order,supplier}' as supplier
      from jsonb_array_elements(p_rows) with ordinality r(item, n)
     where r.item->>'kind' not in ('source_down', 'questions') and r.item->>'kind' not like 'bank\_%'
  ), silent as materialized (
    -- Los proveedores que todavía no contestan lo último que se les escribió.
    select chat.id, supplier.name, last.at
      from public.conversations chat
      join public.whatsapp_conversation_bindings binding on binding.conversation_id = chat.id and binding.tenant_id = p_tenant_id
      join public.supplier_contacts contact on contact.id = binding.supplier_contact_id and contact.tenant_id = p_tenant_id
      join public.suppliers supplier on supplier.id = contact.supplier_id and supplier.tenant_id = p_tenant_id
      cross join lateral (select message.message_direction as way, message.created_at as at from public.messages message
                           where message.conversation_id = chat.id order by message.created_at desc limit 1) last
     where chat.tenant_id = p_tenant_id and chat.counterparty_type = 'supplier' and chat.last_message_at > p_now - interval '3 days'
       and last.way = 'outbound' and last.at > p_now - interval '3 days'
     order by last.at desc limit 2
  ), coming as materialized (
    select job.value->>'job_id' as job_id, jsonb_agg(part.value->>'id' order by part.value->>'id') as needs,
           case when count(*) = 1 then max(part.value->>'spoken') end as what,
           max((part.value#>>'{order,on}')::date) as due, max((part.value#>>'{order,latest}')::date) as latest
      from jsonb_array_elements(v_parts) job
      cross join lateral jsonb_array_elements(job.value->'parts') part
     where part.value->>'step' in ('ordered', 'coming') group by 1
  ), ways as (
    select rows.n, 1 as rank, coming.latest as said, jsonb_build_object('for', 'part', 'needs', coming.needs, 'what', coming.what, 'on', coming.due,
             'until', (select min(opens.at) from opens where opens.day > coalesce(coming.latest, coming.due, v_today + 7))) as way
      from rows join coming on coming.job_id = rows.job_id
     where rows.kind like 'job\_%' or rows.kind = 'ask'
    union all
    -- Quien viene a buscarla: el sábado es cuando más gente puede.
    select rows.n, 2, null, jsonb_build_object('for', 'visit', 'who', rows.who, 'until', coalesce(
             (select min(opens.at) from opens where opens.day between v_today + 2 and v_today + 7 and extract(isodow from opens.day) = 6),
             (select min(opens.at) from opens where opens.day >= v_today + 2)))
      from rows where rows.kind in ('job_pickup', 'job_unclaimed', 'web_pickup', 'visit')
    union all
    select rows.n, 3, null, jsonb_build_object('for', 'reply', 'conversation', rows.chat_id, 'who', rows.who,
             'until', (select min(opens.at) from opens where opens.day >= v_today + 2))
      from rows where rows.asked and rows.chat_id is not null and rows.who is not null
    union all
    select rows.n, 3, null, jsonb_build_object('for', 'reply', 'conversation', rows.chat_id, 'who', rows.supplier, 'supplier', true,
             'until', (select min(opens.at) from opens))
      from rows where rows.asked and rows.chat_id is not null and rows.supplier is not null
    union all
    -- Lo que se le preguntó a un proveedor para contestarle a un cliente, o para comprar.
    select rows.n, case when rows.kind in ('web_quote', 'chat_reply', 'job_reply', 'stock_buy', 'stock_short', 'part_buy', 'part_which') then 2 else 4 end, null,
           jsonb_build_object('for', 'reply', 'conversation', silent.id, 'who', silent.name, 'supplier', true, 'until', (select min(opens.at) from opens))
      from rows cross join silent
     where rows.kind in ('web_quote', 'chat_reply', 'job_reply', 'stock_buy', 'stock_short', 'part_buy', 'part_which',
                         'job_quote', 'job_diagnose', 'job_workshop', 'job_paused', 'job_lines', 'ask')
    union all
    select rows.n, 1, null, jsonb_build_object('for', 'bank', 'until', (select min(opens.at) from opens where opens.day >= v_today + 20))
      from rows where rows.kind in ('bill_due', 'bill_unclear', 'order_pay', 'freight_pay')
    union all
    select rows.n, 9, null, jsonb_build_object('for', 'day', 'until', (select min(opens.at) from opens)) from rows
  ), picked as (
    select ways.n, jsonb_strip_nulls(ways.way) as way, row_number() over (partition by ways.n order by ways.rank, ways.way->>'who') as place,
           ways.way->>'for' = 'day' as is_day
      from ways where ways.way->>'until' is not null
  )
  select coalesce(jsonb_agg(case when mine.ways is null then r.item
           else r.item || jsonb_build_object('data', coalesce(r.item->'data', '{}'::jsonb) || jsonb_build_object('ways', mine.ways)) end order by r.n), '[]'::jsonb)
    into v_rows
    from jsonb_array_elements(p_rows) with ordinality r(item, n)
    -- Tres hechos a lo más, y el próximo día.
    left join lateral (select jsonb_agg(picked.way order by picked.place) as ways from picked
                        where picked.n = r.n and (picked.is_day or picked.place <= 3)) mine on true;
  return v_rows;
exception when others then
  -- Sin esto la lista sale igual.
  raise warning 'agent_today_ways: % %', sqlstate, sqlerrm;
  return p_rows;
end;
$$;

-- 3. Dejarla esperando -----------------------------------------------------------------------------------------------------------------------------

create function public.agent_today_wait_v1(p_items jsonb, p_wait jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_until timestamptz;
  v_needs uuid[];
  v_wait jsonb;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  if not public.today_return_mode_internal(v_tenant) then
    raise exception 'today_return_off' using errcode = '55000';
  end if;
  v_until := (p_wait->>'until')::timestamptz;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 20
     or exists (select 1 from jsonb_array_elements(p_items) item where nullif(item.value->>'key', '') is null or nullif(item.value->>'kind', '') is null)
     or coalesce(p_wait->>'for', '') not in ('reply', 'part', 'bank', 'visit', 'day')
     or v_until is null or v_until <= clock_timestamp() or v_until > clock_timestamp() + interval '60 days' then
    raise exception 'today_return_invalid' using errcode = '22023';
  end if;
  v_wait := jsonb_build_object('for', p_wait->>'for');
  if p_wait->>'for' = 'reply' then
    if not exists (select 1 from public.conversations chat where chat.id = (p_wait->>'conversation')::uuid and chat.tenant_id = v_tenant) then
      raise exception 'today_return_invalid' using errcode = '22023';
    end if;
    v_wait := v_wait || jsonb_build_object('conversation', p_wait->>'conversation', 'supplier', case when (p_wait->>'supplier')::boolean then true end);
  elsif p_wait->>'for' = 'part' then
    select array_agg(value::uuid) into v_needs from jsonb_array_elements_text(p_wait->'needs');
    if coalesce(cardinality(v_needs), 0) not between 1 and 20
       or (select count(*) from public.supply_needs need where need.tenant_id = v_tenant and need.id = any (v_needs)) <> cardinality(v_needs) then
      raise exception 'today_return_invalid' using errcode = '22023';
    end if;
    v_wait := v_wait || jsonb_build_object('needs', to_jsonb(v_needs), 'on', (p_wait->>'on')::date);
  end if;
  -- Con qué palabras se dice: sólo para mostrarlo.
  v_wait := jsonb_strip_nulls(v_wait || jsonb_build_object('who', left(nullif(btrim(p_wait->>'who'), ''), 60), 'what', left(nullif(btrim(p_wait->>'what'), ''), 80)));
  insert into public.agent_today_marks (tenant_id, item_key, kind, decision, until, actor, waits_for)
  select distinct on (item.value->>'key') v_tenant, item.value->>'key', item.value->>'kind', 'later', v_until, auth.uid(), v_wait from jsonb_array_elements(p_items) item;
  return jsonb_build_object('until', v_until, 'wait', v_wait);
end;
$$;

-- 4. La lista ----------------------------------------------------------------------------------------------------------------------------------------

select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)$a$,
$b$    select l.item || jsonb_build_object('later_until', case when held.over is null and mark.decision = 'later' then mark.until end)
             -- Qué espera, o qué pasó para que volviera (20261231211000).
             || case when held.shown is null then '{}'::jsonb else jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || held.shown) end$b$),
  jsonb_build_array($a$             || case when busy.who ? (l.item->>'item_key') then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb)$a$,
$b$             || case when busy.who ? (l.item->>'item_key') then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || coalesce(held.shown, '{}'::jsonb)$b$),
  jsonb_build_array($a$         order by m.created_at desc limit 1) mark on true
$a$, $b$         order by m.created_at desc limit 1) mark on true
      left join lateral (
        -- Lo último que se dijo, aunque la fila tenga algo más nuevo: puede ser justo lo que se esperaba.
        select last.over, case when last.over is not null then jsonb_build_object('returned', (last.waits_for - 'needs' - 'conversation') || jsonb_build_object('came', last.over->'what', 'at', last.over->'at', 'since', last.created_at))
                               when last.is_waiting then jsonb_build_object('wait', (last.waits_for - 'needs') || jsonb_build_object('until', last.until, 'since', last.created_at)) end as shown
          from (select m.*, m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity') as is_waiting,
                       public.agent_today_wait_over_internal(p_tenant_id, p_now, m.waits_for, m.created_at, m.until) as over
                  from (select said.decision, said.until, said.waits_for, said.created_at from public.agent_today_marks said
                         where said.tenant_id = p_tenant_id and said.item_key = l.item->>'item_key' and said.decision not in ('acted', 'opened')
                         order by said.created_at desc limit 1) m
                 where m.decision = 'later' and m.waits_for is not null) last) held on true
$b$),
  jsonb_build_array($a$  select public.agent_today_held_internal(p_tenant_id, p_now, coalesce(jsonb_agg($a$, $b$  select public.agent_today_ways_internal(p_tenant_id, p_now, public.agent_today_held_internal(p_tenant_id, p_now, coalesce(jsonb_agg($b$),
  jsonb_build_array($a$             else listed.item end), '[]'::jsonb))$a$, $b$             else listed.item end), '[]'::jsonb)))$b$)
));

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($a$    'done', coalesce((
      with seen as ($a$, $b$    -- Las que vuelven solas, con lo que espera cada una (20261231211000).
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
      with seen as ($b$)
));

revoke all on function public.today_return_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_wait_over_internal(uuid, timestamptz, jsonb, timestamptz, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_ways_internal(uuid, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_wait_v1(jsonb, jsonb) from public, anon, service_role;
grant execute on function public.agent_today_wait_v1(jsonb, jsonb) to authenticated;

comment on function public.agent_today_wait_v1(jsonb, jsonb) is
  'Deja unas filas de «Hoy» esperando que pase algo, siempre con un tope. Vuelven solas al leer la lista (20261231211000).';

commit;
