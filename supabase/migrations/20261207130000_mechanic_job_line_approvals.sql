-- B3.1 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- el estado de aprobación de cada línea y lo que el cliente no aceptó.
--
-- Una línea está aprobada si está en la foto de la aprobación vigente más
-- nueva (mechanic_job_approvals.snapshot, B1.1) con la misma cantidad, precio
-- y producto; cambió si está con otros; y está por aprobar si no está. Lo
-- aprobado que ya no está en el trabajo sale como quitado. Las aprobaciones
-- rellenadas desde el historial no tienen foto: ahí manda la hora (la línea
-- creada antes del sí, aprobada), y se dice que la base es la hora.
--
-- «No aceptó» saca la línea del trabajo (no se cobra, no se descuenta) y la
-- guarda entera en mechanic_job_declined_items, con su bici, para que quede
-- como recomendada. Se deshace volviéndola al trabajo con su mismo id. Borrar
-- e insertar la línea pasa por los mismos disparadores que el guardado del
-- formulario: totales, factura, tareas, ficha de la bici, y el candado de la
-- factura pagada, que sigue siendo el único.

create table if not exists public.mechanic_job_declined_items (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  item_id uuid not null,
  job_bike_id uuid,
  bike_id uuid,
  product_id uuid,
  product_name text not null,
  product_sku text,
  item_type text not null,
  quantity numeric not null,
  unit_price numeric not null,
  total_price numeric not null,
  item jsonb not null,
  approval_id uuid references public.mechanic_job_approvals(id) on delete set null,
  channel text not null default 'erp'
    check (channel in (
      'erp', 'whatsapp_button', 'whatsapp_text', 'in_person', 'phone',
      'customer_link'
    )),
  note text,
  declined_by uuid,
  declined_at timestamptz not null default clock_timestamp(),
  operation_key text not null,
  restored_at timestamptz,
  restored_by uuid,
  restored_item_id uuid,
  restore_operation_key text,
  created_at timestamptz not null default clock_timestamp(),
  constraint mechanic_job_declined_items_operation_key_key
    unique (tenant_id, operation_key),
  constraint mechanic_job_declined_items_restore_key_key
    unique (tenant_id, restore_operation_key),
  constraint mechanic_job_declined_items_restore_check
    check (
      restored_at is not null
      or (restored_by is null and restored_item_id is null
          and restore_operation_key is null)
    )
);

comment on table public.mechanic_job_declined_items is
  'Lo que el cliente no aceptó: la línea entera, fuera del trabajo y con su bici, como recomendación. Se deshace volviéndola al trabajo.';

create index if not exists mechanic_job_declined_items_job_idx
  on public.mechanic_job_declined_items (tenant_id, job_id, declined_at desc);
create index if not exists mechanic_job_declined_items_bike_idx
  on public.mechanic_job_declined_items (tenant_id, bike_id, declined_at desc)
  where bike_id is not null;

alter table public.mechanic_job_declined_items enable row level security;

drop policy if exists mechanic_job_declined_items_select
  on public.mechanic_job_declined_items;
create policy mechanic_job_declined_items_select
  on public.mechanic_job_declined_items
  for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));

revoke all on public.mechanic_job_declined_items from anon;
revoke insert, update, delete, truncate
  on public.mechanic_job_declined_items from authenticated;
grant select on public.mechanic_job_declined_items to authenticated;

-- El historial dice cuándo salió una línea por «No aceptó» y cuándo volvió.
alter table public.mechanic_job_timeline
  drop constraint if exists mechanic_job_timeline_event_type_check;
alter table public.mechanic_job_timeline
  add constraint mechanic_job_timeline_event_type_check
  check (event_type = any (array[
    'created', 'status_changed', 'assigned', 'diagnosis_added', 'parts_added',
    'labor_added', 'photo_added', 'note_added', 'approved', 'invoiced', 'paid',
    'completed', 'delivered', 'approval_undone', 'line_declined',
    'line_restored'
  ]));

-- La lectura: una fila por línea del trabajo, más lo aprobado que se quitó y
-- lo que no aceptó. Los montos aprobados vienen en cada línea que está en la
-- foto, así la app compara contra lo que la persona está escribiendo.
create or replace function public.mechanic_job_line_approvals_v1(p_job_id uuid)
returns table (
  item_id uuid,
  state text,
  product_name text,
  quantity numeric,
  unit_price numeric,
  total_price numeric,
  approved_quantity numeric,
  approved_unit_price numeric,
  approved_total_price numeric,
  approved_product_id uuid,
  approval_id uuid,
  basis text,
  declined_id uuid,
  declined_at timestamptz,
  note text
)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with job as (
    select j.id, j.tenant_id
    from public.mechanic_jobs j
    where j.id = p_job_id
      and j.tenant_id = public.user_tenant_id()
      and j.deleted_at is null
  ),
  approval as (
    select a.id, a.approved_at, a.snapshot
    from public.mechanic_job_approvals a
    join job on job.tenant_id = a.tenant_id and job.id = a.job_id
    where a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ),
  basis as (
    select
      approval.id as approval_id,
      approval.approved_at,
      case
        when jsonb_typeof(approval.snapshot->'items') = 'array' then 'snapshot'
        else 'time'
      end as kind
    from approval
  ),
  approved_items as (
    select (elem->>'id')::uuid as id, elem
    from approval
    cross join lateral jsonb_array_elements(
      case
        when jsonb_typeof(approval.snapshot->'items') = 'array'
          then approval.snapshot->'items'
        else '[]'::jsonb
      end
    ) elem
    where elem->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  current_items as (
    select i.*
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id and job.id = i.job_id
  ),
  declined as (
    select d.*
    from public.mechanic_job_declined_items d
    join job on job.tenant_id = d.tenant_id and job.id = d.job_id
    where d.restored_at is null
  )
  select
    i.id,
    case
      when basis.approval_id is null then 'none'
      when basis.kind = 'time' then
        case when i.created_at <= basis.approved_at then 'approved' else 'pending' end
      when ai.id is null then 'pending'
      when (ai.elem->>'quantity')::numeric is distinct from i.quantity
        or (ai.elem->>'unit_price')::numeric is distinct from i.unit_price
        or nullif(ai.elem->>'product_id', '')::uuid is distinct from i.product_id
        or nullif(ai.elem->>'service_product_id', '')::uuid
             is distinct from i.service_product_id
        then 'changed'
      else 'approved'
    end,
    i.product_name,
    i.quantity,
    i.unit_price,
    i.total_price,
    (ai.elem->>'quantity')::numeric,
    (ai.elem->>'unit_price')::numeric,
    (ai.elem->>'total_price')::numeric,
    coalesce(nullif(ai.elem->>'product_id', '')::uuid,
             nullif(ai.elem->>'service_product_id', '')::uuid),
    basis.approval_id,
    basis.kind,
    null::uuid,
    null::timestamptz,
    null::text
  from current_items i
  left join basis on true
  left join approved_items ai on ai.id = i.id
  union all
  select
    ai.id,
    'removed',
    ai.elem->>'product_name',
    null::numeric,
    null::numeric,
    null::numeric,
    (ai.elem->>'quantity')::numeric,
    (ai.elem->>'unit_price')::numeric,
    (ai.elem->>'total_price')::numeric,
    coalesce(nullif(ai.elem->>'product_id', '')::uuid,
             nullif(ai.elem->>'service_product_id', '')::uuid),
    basis.approval_id,
    basis.kind,
    null::uuid,
    null::timestamptz,
    null::text
  from approved_items ai
  cross join basis
  where not exists (select 1 from current_items i where i.id = ai.id)
    and not exists (select 1 from declined d where d.item_id = ai.id)
  union all
  select
    d.item_id,
    'declined',
    d.product_name,
    d.quantity,
    d.unit_price,
    d.total_price,
    null::numeric,
    null::numeric,
    null::numeric,
    null::uuid,
    d.approval_id,
    null::text,
    d.id,
    d.declined_at,
    d.note
  from declined d
$$;

revoke all on function public.mechanic_job_line_approvals_v1(uuid) from public, anon;
grant execute on function public.mechanic_job_line_approvals_v1(uuid) to authenticated;

-- El hecho por dentro: el ERP hoy; el botón «No, gracias» de WhatsApp después
-- (B3.3) con su canal. La misma llave no saca dos veces.
create or replace function public.decline_mechanic_job_line_internal(
  p_item_id uuid,
  p_seen_version text,
  p_note text,
  p_channel text,
  p_actor_id uuid,
  p_operation_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_item public.mechanic_job_items%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_row public.mechanic_job_declined_items%rowtype;
  v_key text := nullif(btrim(coalesce(p_operation_key, '')), '');
  v_channel text := lower(btrim(coalesce(p_channel, 'erp')));
  v_tenant uuid;
  v_bike_id uuid;
  v_approval_id uuid;
  v_total numeric;
begin
  if v_key is null then
    raise exception 'Falta la llave de la operación.' using errcode = '22023';
  end if;

  select tenant_id into v_tenant
  from public.mechanic_job_items
  where id = p_item_id;

  if v_tenant is null then
    -- La línea ya no está: puede ser este mismo «No aceptó», que volvió.
    select * into v_row
    from public.mechanic_job_declined_items
    where item_id = p_item_id
      and operation_key = v_key;
    if found then
      return jsonb_build_object(
        'declined_id', v_row.id,
        'item_id', v_row.item_id,
        'job_id', v_row.job_id,
        'declined_at', v_row.declined_at,
        'job_total', (select total_cost from public.mechanic_jobs where id = v_row.job_id),
        'duplicate', true
      );
    end if;
    raise exception 'La línea ya no está en el trabajo.' using errcode = 'P0002';
  end if;

  select * into v_job
  from public.mechanic_jobs
  where id = (select job_id from public.mechanic_job_items where id = p_item_id)
    and tenant_id = v_tenant
    and deleted_at is null
  for update;
  if not found then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;

  select * into v_row
  from public.mechanic_job_declined_items
  where tenant_id = v_job.tenant_id
    and operation_key = v_key;
  if found then
    if v_row.item_id <> p_item_id then
      raise exception 'La clave de operación ya pertenece a otra línea.'
        using errcode = '23505';
    end if;
    return jsonb_build_object(
      'declined_id', v_row.id,
      'item_id', v_row.item_id,
      'job_id', v_row.job_id,
      'declined_at', v_row.declined_at,
      'job_total', v_job.total_cost,
      'duplicate', true
    );
  end if;

  select * into v_item
  from public.mechanic_job_items
  where id = p_item_id
    and tenant_id = v_job.tenant_id
    and job_id = v_job.id
  for update;
  if not found then
    raise exception 'La línea ya no está en el trabajo.' using errcode = 'P0002';
  end if;

  if nullif(btrim(coalesce(p_seen_version, '')), '') is not null
     and p_seen_version::timestamptz is distinct from v_item.updated_at then
    raise exception 'Otra persona cambió esta línea. Recarga el trabajo.'
      using errcode = '40001';
  end if;

  if v_channel not in (
    'erp', 'whatsapp_button', 'whatsapp_text', 'in_person', 'phone',
    'customer_link'
  ) then
    raise exception 'Canal inválido: %', p_channel using errcode = '22023';
  end if;

  select jb.bike_id into v_bike_id
  from public.mechanic_job_bikes jb
  where jb.id = v_item.job_bike_id
    and jb.tenant_id = v_job.tenant_id;
  v_bike_id := coalesce(v_bike_id, v_job.bike_id);

  select a.id into v_approval_id
  from public.mechanic_job_approvals a
  where a.tenant_id = v_job.tenant_id
    and a.job_id = v_job.id
    and a.undone_at is null
  order by a.approved_at desc, a.created_at desc
  limit 1;

  insert into public.mechanic_job_declined_items (
    tenant_id, job_id, item_id, job_bike_id, bike_id, product_id,
    product_name, product_sku, item_type, quantity, unit_price, total_price,
    item, approval_id, channel, note, declined_by, operation_key
  ) values (
    v_job.tenant_id, v_job.id, v_item.id, v_item.job_bike_id, v_bike_id,
    coalesce(v_item.product_id, v_item.service_product_id),
    v_item.product_name, v_item.product_sku, v_item.item_type,
    v_item.quantity, v_item.unit_price, v_item.total_price,
    to_jsonb(v_item), v_approval_id, v_channel,
    nullif(btrim(coalesce(p_note, '')), ''), p_actor_id, v_key
  )
  returning * into v_row;

  delete from public.mechanic_job_items
  where id = v_item.id
    and tenant_id = v_job.tenant_id;

  insert into public.mechanic_job_timeline (
    job_id, tenant_id, event_type, old_value, new_value, description,
    created_by, created_at
  ) values (
    v_job.id,
    v_job.tenant_id,
    'line_declined',
    v_item.id::text,
    v_row.id::text,
    left(
      'No aceptó · ' || v_item.product_name
        || ' · $' || replace(to_char(v_item.total_price, 'FM999,999,999,990'), ',', '.')
        || coalesce(' · ' || v_row.note, ''),
      500),
    p_actor_id,
    v_row.declined_at
  );

  select total_cost into v_total
  from public.mechanic_jobs
  where id = v_job.id;

  return jsonb_build_object(
    'declined_id', v_row.id,
    'item_id', v_row.item_id,
    'job_id', v_row.job_id,
    'declined_at', v_row.declined_at,
    'job_total', v_total,
    'duplicate', false
  );
end;
$$;

revoke all on function public.decline_mechanic_job_line_internal(
  uuid, text, text, text, uuid, text
) from public, anon, authenticated;

create or replace function public.decline_mechanic_job_line_v1(
  p_item_id uuid,
  p_seen_version text default null,
  p_note text default null,
  p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
begin
  if auth.uid() is null then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  select tenant_id into v_tenant
  from public.mechanic_job_items
  where id = p_item_id;
  if v_tenant is null then
    select tenant_id into v_tenant
    from public.mechanic_job_declined_items
    where item_id = p_item_id
      and tenant_id = public.user_tenant_id()
    limit 1;
  end if;
  if v_tenant is null then
    raise exception 'La línea ya no está en el trabajo.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  return public.decline_mechanic_job_line_internal(
    p_item_id, p_seen_version, p_note, 'erp', auth.uid(), p_operation_key
  );
end;
$$;

revoke all on function public.decline_mechanic_job_line_v1(uuid, text, text, text)
  from public, anon;
grant execute on function public.decline_mechanic_job_line_v1(uuid, text, text, text)
  to authenticated;

-- Deshacer «No aceptó»: la línea vuelve al trabajo con su mismo id, en su
-- bici si la bici sigue en el trabajo, o en General si ya no está.
create or replace function public.restore_mechanic_job_declined_line_v1(
  p_declined_id uuid,
  p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_row public.mechanic_job_declined_items%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_item public.mechanic_job_items%rowtype;
  v_json jsonb;
  v_key text := nullif(btrim(coalesce(p_operation_key, '')), '');
  v_job_bike_id uuid;
  v_new_id uuid;
  v_restored_at timestamptz := clock_timestamp();
begin
  if auth.uid() is null then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  if v_key is null then
    raise exception 'Falta la llave de la operación.' using errcode = '22023';
  end if;

  select * into v_row
  from public.mechanic_job_declined_items
  where id = p_declined_id;
  if not found then
    raise exception 'No se encontró lo que no aceptó.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_row.tenant_id);

  select * into v_job
  from public.mechanic_jobs
  where id = v_row.job_id
    and tenant_id = v_row.tenant_id
    and deleted_at is null
  for update;
  if not found then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;

  select * into v_row
  from public.mechanic_job_declined_items
  where id = p_declined_id
  for update;

  if v_row.restored_at is not null then
    if v_row.restore_operation_key = v_key then
      select * into v_item
      from public.mechanic_job_items
      where id = v_row.restored_item_id;
      return jsonb_build_object(
        'declined_id', v_row.id,
        'item_id', v_row.restored_item_id,
        'updated_at', v_item.updated_at,
        'job_total', v_job.total_cost,
        'duplicate', true
      );
    end if;
    raise exception 'Esa línea ya volvió al trabajo.' using errcode = 'P0001';
  end if;

  v_json := v_row.item;

  select jb.id into v_job_bike_id
  from public.mechanic_job_bikes jb
  where jb.id = v_row.job_bike_id
    and jb.tenant_id = v_job.tenant_id
    and jb.job_id = v_job.id;

  v_new_id := case
    when exists (select 1 from public.mechanic_job_items where id = v_row.item_id)
      then gen_random_uuid()
    else v_row.item_id
  end;

  insert into public.mechanic_job_items (
    id, job_id, tenant_id, job_bike_id, product_id, product_name, product_sku,
    quantity, unit_price, total_price, notes, item_type, service_product_id,
    description, system_key, component_slot_key, location_key,
    intervention_type, creates_lifecycle, service_configuration_data
  ) values (
    v_new_id,
    v_job.id,
    v_job.tenant_id,
    v_job_bike_id,
    nullif(v_json->>'product_id', '')::uuid,
    coalesce(v_json->>'product_name', v_row.product_name),
    v_json->>'product_sku',
    coalesce((v_json->>'quantity')::numeric, v_row.quantity),
    coalesce((v_json->>'unit_price')::numeric, v_row.unit_price),
    coalesce((v_json->>'total_price')::numeric, v_row.total_price),
    v_json->>'notes',
    coalesce(v_json->>'item_type', v_row.item_type),
    nullif(v_json->>'service_product_id', '')::uuid,
    v_json->>'description',
    v_json->>'system_key',
    v_json->>'component_slot_key',
    coalesce(nullif(v_json->>'location_key', ''), 'none'),
    v_json->>'intervention_type',
    coalesce((v_json->>'creates_lifecycle')::boolean, false),
    nullif(v_json->'service_configuration_data', 'null'::jsonb)
  )
  returning * into v_item;

  update public.mechanic_job_declined_items
  set restored_at = v_restored_at,
      restored_by = auth.uid(),
      restored_item_id = v_item.id,
      restore_operation_key = v_key
  where id = v_row.id;

  insert into public.mechanic_job_timeline (
    job_id, tenant_id, event_type, old_value, new_value, description,
    created_by, created_at
  ) values (
    v_job.id,
    v_job.tenant_id,
    'line_restored',
    v_row.id::text,
    v_item.id::text,
    left(
      'Volvió al trabajo · ' || v_item.product_name
        || ' · $' || replace(to_char(v_item.total_price, 'FM999,999,999,990'), ',', '.'),
      500),
    auth.uid(),
    v_restored_at
  );

  return jsonb_build_object(
    'declined_id', v_row.id,
    'item_id', v_item.id,
    'updated_at', v_item.updated_at,
    'job_total', (select total_cost from public.mechanic_jobs where id = v_job.id),
    'duplicate', false
  );
end;
$$;

revoke all on function public.restore_mechanic_job_declined_line_v1(uuid, text)
  from public, anon;
grant execute on function public.restore_mechanic_job_declined_line_v1(uuid, text)
  to authenticated;
