-- Vuelve a lo de antes de 20261217110000: lo que sale de un trabajo no se guarda, salvo
-- lo que alguien marca «No aceptó». Lo que se alcanzó a guardar queda en una tabla
-- aparte, para no perderlo. Antes hay que deshacer 20261217120000, que lo lee.
begin;

set local lock_timeout = '5s';

drop trigger if exists zz_mechanic_job_items_keep_what_left on public.mechanic_job_items;
drop function if exists public.mechanic_job_items_keep_what_left();
drop function if exists public.bike_pending_work_v1(uuid[], uuid);
drop function if exists public.dismiss_bike_pending_work_v1(uuid, uuid, boolean);
drop function if exists public.bike_pending_work_internal(uuid, uuid[], uuid);

create table if not exists public.mechanic_job_left_items_20261217 as
  select * from public.mechanic_job_declined_items where origin <> 'declined' or dismissed_at is not null;
revoke all on public.mechanic_job_left_items_20261217 from public, anon, authenticated;
alter table public.mechanic_job_left_items_20261217 enable row level security;
delete from public.mechanic_job_declined_items where origin <> 'declined';

CREATE OR REPLACE FUNCTION public.mechanic_job_line_approvals_v1(p_job_id uuid)
 RETURNS TABLE(item_id uuid, state text, product_name text, quantity numeric, unit_price numeric, total_price numeric, approved_quantity numeric, approved_unit_price numeric, approved_total_price numeric, approved_product_id uuid, approval_id uuid, basis text, declined_id uuid, declined_at timestamp with time zone, note text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_declined_items_bike_memory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item jsonb;
  v_system text;
  v_location text;
  v_job_number text;
begin
  if tg_op = 'INSERT' then
    if new.bike_id is null or new.restored_at is not null then
      return null;
    end if;
    v_item := coalesce(new.item, '{}'::jsonb);
    v_system := nullif(btrim(coalesce(v_item ->> 'system_key', '')), '');
    v_location := coalesce(nullif(btrim(coalesce(v_item ->> 'location_key', '')), ''), 'none');
    if v_location not in ('none', 'front', 'rear', 'left', 'right', 'center') then
      v_location := 'none';
    end if;
    select job.job_number into v_job_number
      from public.mechanic_jobs job
     where job.id = new.job_id
       and job.tenant_id = new.tenant_id;

    insert into public.bike_observations (
      tenant_id, bike_id, job_id, job_bike_id, product_id,
      system_key, component_slot_key, location_key,
      observation_kind, observation_key, title, summary, severity,
      observed_at, source, payload, created_by
    ) values (
      new.tenant_id, new.bike_id, new.job_id, new.job_bike_id, new.product_id,
      coalesce(v_system, 'general'),
      nullif(btrim(coalesce(v_item ->> 'component_slot_key', '')), ''),
      v_location,
      'condition_assessment', 'declined_item', 'Recomendado, no aceptó',
      'No aceptó: ' || coalesce(nullif(btrim(new.product_name), ''), 'una línea')
        || coalesce(' · ' || v_job_number, ''),
      'warning',
      coalesce(new.declined_at, clock_timestamp()),
      'job_declined_item',
      jsonb_build_object(
        'declined_item_id', new.id,
        'job_number', v_job_number,
        'total_price', new.total_price,
        'channel', new.channel
      ),
      new.declined_by
    );
  elsif tg_op = 'UPDATE' and old.restored_at is null and new.restored_at is not null then
    delete from public.bike_observations observation
     where observation.tenant_id = new.tenant_id
       and observation.source = 'job_declined_item'
       and observation.payload ->> 'declined_item_id' = new.id::text;
  end if;
  return null;
exception when others then
  raise warning 'mechanic_job_declined_items_bike_memory(%): %', coalesce(new.id, old.id), sqlerrm;
  return null;
end;
$function$;

drop function if exists public.job_line_same_work_internal(uuid, boolean, text, text, text, uuid, boolean, text, text, text, boolean);
drop function if exists public.job_line_kind_internal(uuid, uuid, text, text, text);
drop function if exists public.job_line_short_name_internal(boolean, text, text);
drop function if exists public.job_line_sheet_reason_internal(text, text, boolean, text, jsonb);
drop function if exists public.job_sheet_piece_reason_internal(text, jsonb);
drop function if exists public.job_line_part_internal(text, text, text, text);

alter table public.mechanic_job_declined_items
  drop constraint if exists mechanic_job_declined_items_origin_check,
  drop constraint if exists mechanic_job_declined_items_dismiss_check,
  drop column if exists origin,
  drop column if exists job_stage,
  drop column if exists dismissed_at,
  drop column if exists dismissed_by;
comment on table public.mechanic_job_declined_items is
  'Lo que el cliente no aceptó: la línea entera, fuera del trabajo y con su bici, como recomendación. Se deshace volviéndola al trabajo.';

notify pgrst, 'reload schema';

commit;
