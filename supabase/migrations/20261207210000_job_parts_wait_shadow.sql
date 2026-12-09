-- B6.4 del ciclo del trabajo, en sombra: la pausa y la vuelta por repuesto
-- (docs/architecture/ciclo-del-trabajo-por-etapas.md).
--
-- El lienzo aprobado («Falta un repuesto»): al apartar, el sistema ve que un
-- repuesto no está en stock y el trabajo se pausa solo, con motivo
-- «repuesto»; cuando la compra llega y el stock alcanza, vuelve a la fila.
-- Una regla nueva parte en sombra (CLAUDE.md, «Riguroso, nunca rígido»):
-- aquí sólo se anota cuándo se pausaría y cuándo volvería, con lo que faltaba
-- y el estado que el trabajo tenía. Ningún estado se mueve.
--
--   - Un trabajo aparta sus repuestos con la regla de B3.4, que pasa a un
--     solo dueño: `mechanic_job_holds_parts`, la misma que usa
--     `mechanic_job_line_stock_v1`. Qué cuenta como repuesto con stock,
--     también: `product_counts_job_stock`.
--   - Falta un repuesto cuando lo que pide el trabajo, sumado por producto,
--     supera el stock físico menos lo reservado por pedidos web. Lo que
--     piden otros trabajos no cuenta aquí: la sombra mide si la pieza está
--     en el taller, no a quién le toca.
--   - Se mira al cambiar las líneas, una aprobación, el estado, la factura o
--     el borrado del trabajo, y el stock de un producto. Una fila vieja
--     (más de 5 minutos) y la restauración de un respaldo no se miran.
--   - `mechanic_job_parts_waits` guarda una espera abierta por trabajo:
--     quién la abrió (líneas, aprobación, estado o stock), lo que faltaba y,
--     al cerrarse, por qué (llegó el stock, cambiaron las líneas o el
--     trabajo dejó de apartar).
--   - El interruptor `company_settings.job_parts_wait_mode` (off, shadow u
--     on; sin fila, shadow). `on` todavía no mueve nada: la revisión de la
--     semana en sombra decide qué hace.
--   - Nada de esto puede frenar un guardado: cada mirada atrapa su error.

create or replace function public.product_counts_job_stock(
  p_track_stock boolean,
  p_is_service boolean,
  p_is_set boolean,
  p_product_type text
)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Un repuesto con stock propio: ni servicio, ni set, ni sin seguimiento.
  select coalesce(p_track_stock, true)
     and not coalesce(p_is_service, false)
     and not coalesce(p_is_set, false)
     and coalesce(p_product_type, 'product') <> 'service'
$$;

create or replace function public.mechanic_job_holds_parts(
  p_deleted_at timestamptz,
  p_invoice_id uuid,
  p_stage text,
  p_workflow_kind text,
  p_quotation_status text,
  p_has_approval boolean
)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Un trabajo aparta sus repuestos si sigue adelante (B3.4): abierto, sin
  -- factura, y un servicio, o un presupuesto en el taller o para retirar, o
  -- uno con el sí. Un presupuesto rechazado o vencido no aparta.
  select p_deleted_at is null
     and p_invoice_id is null
     and coalesce(p_stage, 'taller') <> 'cerrado'
     and not (
       p_workflow_kind = 'quotation'
       and coalesce(p_quotation_status, 'pending') in ('rejected', 'expired')
     )
     and (
       p_workflow_kind <> 'quotation'
       or coalesce(p_stage, 'taller') in ('taller', 'para_retirar')
       or p_quotation_status = 'approved'
       or p_has_approval
     )
$$;

CREATE OR REPLACE FUNCTION public.mechanic_job_line_stock_v1(p_job_id uuid)
 RETURNS TABLE(item_id uuid, product_id uuid, quantity numeric, on_hand numeric, other_jobs_quantity numeric, other_job_numbers text[], online_reserved numeric, available numeric, job_holds boolean)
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
  lines as (
    select i.id, i.product_id, i.quantity, p.stock_quantity
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id and job.id = i.job_id
    join public.products p
      on p.id = i.product_id
     and p.tenant_id = i.tenant_id
    where i.item_type = 'product'
      and public.product_counts_job_stock(p.track_stock, p.is_service, p.is_set, p.product_type)
  ),
  products_in_job as (
    select distinct lines.product_id from lines
  ),
  -- Los trabajos abiertos que apartan sus repuestos: el que se mira y los
  -- que piden alguno de sus repuestos.
  holding_jobs as (
    select candidate.id, candidate.job_number
    from public.mechanic_jobs candidate
    join job on job.tenant_id = candidate.tenant_id
    left join public.job_statuses status
      on status.id = candidate.status_id
     and status.tenant_id = candidate.tenant_id
    where public.mechanic_job_holds_parts(
        candidate.deleted_at,
        candidate.invoice_id,
        status.stage,
        candidate.workflow_kind,
        candidate.quotation_status,
        exists (
          select 1
          from public.mechanic_job_approvals approval
          where approval.tenant_id = candidate.tenant_id
            and approval.job_id = candidate.id
            and approval.undone_at is null
        )
      )
      and (
        candidate.id = job.id
        or exists (
          select 1
          from public.mechanic_job_items wanted
          where wanted.tenant_id = candidate.tenant_id
            and wanted.job_id = candidate.id
            and wanted.item_type = 'product'
            and wanted.product_id in (select products_in_job.product_id from products_in_job)
        )
      )
  ),
  other_demand as (
    select
      i.product_id,
      sum(i.quantity) as quantity,
      array_agg(distinct holding.job_number order by holding.job_number) as job_numbers
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id
    join holding_jobs holding on holding.id = i.job_id
    where i.product_id in (select products_in_job.product_id from products_in_job)
      and i.item_type = 'product'
      and holding.id <> job.id
    group by i.product_id
  ),
  online as (
    select reservation.product_id, sum(reservation.quantity) as quantity
    from public.online_order_inventory_reservations reservation
    join job on job.tenant_id = reservation.tenant_id
    where reservation.product_id in (select products_in_job.product_id from products_in_job)
      and reservation.state = 'active'
      and reservation.expires_at > clock_timestamp()
    group by reservation.product_id
  )
  select
    lines.id,
    lines.product_id,
    lines.quantity,
    coalesce(lines.stock_quantity, 0)::numeric,
    coalesce(other_demand.quantity, 0),
    coalesce(other_demand.job_numbers, array[]::text[]),
    coalesce(online.quantity, 0)::numeric,
    coalesce(lines.stock_quantity, 0)
      - coalesce(other_demand.quantity, 0)
      - coalesce(online.quantity, 0),
    exists (select 1 from holding_jobs, job where holding_jobs.id = job.id)
  from lines
  left join other_demand on other_demand.product_id = lines.product_id
  left join online on online.product_id = lines.product_id
$function$;

create or replace function public.job_parts_wait_mode(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case
    when setting.value in ('off', 'shadow', 'on') then setting.value
    else 'shadow'
  end
  from (select 1) as one
  left join public.company_settings setting
    on setting.tenant_id = p_tenant_id
   and setting.key = 'job_parts_wait_mode'
  limit 1
$$;

comment on function public.job_parts_wait_mode(uuid) is
  'Interruptor de la pausa por repuesto (B6.4): off, shadow u on, desde company_settings.job_parts_wait_mode. Sin fila: shadow.';

revoke all on function public.job_parts_wait_mode(uuid)
  from public, anon, authenticated;

create or replace function public.job_parts_wait_mode_v1()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.job_parts_wait_mode(public.user_tenant_id())
  where public.user_tenant_id() is not null
$$;

revoke all on function public.job_parts_wait_mode_v1() from public, anon;
grant execute on function public.job_parts_wait_mode_v1() to authenticated;

create or replace function public.job_parts_wait_set_mode_v1(p_mode text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'job_parts_wait_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'on') then
    raise exception 'job_parts_wait_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (v_tenant_id, 'job_parts_wait_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value,
         updated_at = excluded.updated_at;
  return p_mode;
end;
$$;

revoke all on function public.job_parts_wait_set_mode_v1(text) from public, anon;
grant execute on function public.job_parts_wait_set_mode_v1(text) to authenticated;

create table if not exists public.mechanic_job_parts_waits (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  -- Sin llave a mechanic_jobs: una restauración borra y repone los trabajos,
  -- y este registro no viaja en el respaldo.
  job_id uuid not null,
  opened_at timestamptz not null default clock_timestamp(),
  opened_by text not null,
  status_at_open text,
  missing jsonb not null default '[]'::jsonb,
  closed_at timestamptz,
  closed_by text,
  status_at_close text,
  mode text not null,
  constraint mechanic_job_parts_waits_opened_by
    check (opened_by in ('lines', 'approval', 'status', 'job', 'stock')),
  constraint mechanic_job_parts_waits_closed_by
    check (closed_by is null or closed_by in ('stock', 'lines', 'not_holding')),
  constraint mechanic_job_parts_waits_closed_shape
    check ((closed_at is null) = (closed_by is null)),
  constraint mechanic_job_parts_waits_mode
    check (mode in ('shadow', 'on')),
  constraint mechanic_job_parts_waits_missing_shape
    check (jsonb_typeof(missing) = 'array')
);

comment on table public.mechanic_job_parts_waits is
  'B6.4 en sombra: cuándo un trabajo se pausaría por un repuesto sin stock y cuándo volvería a la fila. Sólo anota; ningún estado se mueve.';

create unique index if not exists mechanic_job_parts_waits_one_open
  on public.mechanic_job_parts_waits (tenant_id, job_id)
  where closed_at is null;
create index if not exists mechanic_job_parts_waits_job
  on public.mechanic_job_parts_waits (tenant_id, job_id, opened_at desc);

alter table public.mechanic_job_parts_waits enable row level security;
drop policy if exists mechanic_job_parts_waits_read on public.mechanic_job_parts_waits;
create policy mechanic_job_parts_waits_read
  on public.mechanic_job_parts_waits
  for select
  to authenticated
  using (tenant_id = public.user_tenant_id());
revoke all on public.mechanic_job_parts_waits from anon;
revoke insert, update, delete, truncate on public.mechanic_job_parts_waits from authenticated;
grant select on public.mechanic_job_parts_waits to authenticated;

-- La restauración de un respaldo repone filas con los disparadores vivos
-- dentro de esta ventana (restore_backup_internal): no se mira.
create or replace function public.job_parts_wait_skip_internal()
returns boolean
language sql
stable
set search_path = pg_catalog
as $$
  select coalesce(current_setting('app.skip_stock_adjustment_trigger', true), '') = 'true'
      or coalesce(current_setting('app.supplier_foundation_restore_tenant', true), '') <> ''
$$;

revoke all on function public.job_parts_wait_skip_internal() from public, anon, authenticated;

create or replace function public.mechanic_job_parts_wait_evaluate_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_cause text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_mode text;
  v_status text;
  v_stage text;
  v_holds boolean := false;
  v_missing jsonb := '[]'::jsonb;
  v_open public.mechanic_job_parts_waits%rowtype;
begin
  if p_tenant_id is null or p_job_id is null or public.job_parts_wait_skip_internal() then
    return;
  end if;
  v_mode := public.job_parts_wait_mode(p_tenant_id);
  if v_mode = 'off' then
    return;
  end if;

  select job.status,
         status.stage,
         coalesce(public.mechanic_job_holds_parts(
           job.deleted_at,
           job.invoice_id,
           status.stage,
           job.workflow_kind,
           job.quotation_status,
           exists (
             select 1
               from public.mechanic_job_approvals approval
              where approval.tenant_id = job.tenant_id
                and approval.job_id = job.id
                and approval.undone_at is null
           )
         ), false)
    into v_status, v_stage, v_holds
    from public.mechanic_jobs job
    left join public.job_statuses status
      on status.id = job.status_id
     and status.tenant_id = job.tenant_id
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id;

  if v_holds then
    with wanted as (
      select item.product_id, sum(item.quantity) as quantity
        from public.mechanic_job_items item
        join public.products product
          on product.id = item.product_id
         and product.tenant_id = item.tenant_id
       where item.tenant_id = p_tenant_id
         and item.job_id = p_job_id
         and item.item_type = 'product'
         and public.product_counts_job_stock(
               product.track_stock, product.is_service, product.is_set, product.product_type)
       group by item.product_id
    ),
    stock as (
      select wanted.product_id,
             wanted.quantity,
             coalesce(product.stock_quantity, 0)
               - coalesce((
                   select sum(reservation.quantity)
                     from public.online_order_inventory_reservations reservation
                    where reservation.tenant_id = p_tenant_id
                      and reservation.product_id = wanted.product_id
                      and reservation.state = 'active'
                      and reservation.expires_at > clock_timestamp()
                 ), 0) as on_hand
        from wanted
        join public.products product
          on product.id = wanted.product_id
         and product.tenant_id = p_tenant_id
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'product_id', stock.product_id,
             'quantity', stock.quantity,
             'on_hand', stock.on_hand
           ) order by stock.product_id), '[]'::jsonb)
      into v_missing
      from stock
     where stock.quantity > greatest(stock.on_hand, 0);
  end if;

  select * into v_open
    from public.mechanic_job_parts_waits wait
   where wait.tenant_id = p_tenant_id
     and wait.job_id = p_job_id
     and wait.closed_at is null
   for update;

  if jsonb_array_length(v_missing) > 0 then
    if v_open.id is null then
      insert into public.mechanic_job_parts_waits (
        tenant_id, job_id, opened_by, status_at_open, missing, mode
      ) values (
        p_tenant_id, p_job_id, p_cause, v_status, v_missing, v_mode
      )
      on conflict (tenant_id, job_id) where closed_at is null do nothing;
    elsif v_open.missing is distinct from v_missing then
      update public.mechanic_job_parts_waits
         set missing = v_missing
       where id = v_open.id;
    end if;
  elsif v_open.id is not null then
    update public.mechanic_job_parts_waits
       set closed_at = clock_timestamp(),
           closed_by = case
             when not v_holds then 'not_holding'
             when p_cause = 'lines' then 'lines'
             else 'stock'
           end,
           status_at_close = v_status
     where id = v_open.id;
  end if;
exception when others then
  -- La sombra nunca frena el guardado que la despertó.
  raise warning 'mechanic_job_parts_wait_evaluate_internal(%): %', p_job_id, sqlerrm;
end;
$$;

revoke all on function public.mechanic_job_parts_wait_evaluate_internal(uuid, uuid, text)
  from public, anon, authenticated;

-- Las líneas de un trabajo cambiaron: una mirada por trabajo y sentencia.
create or replace function public.mechanic_job_items_parts_wait_shadow()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job record;
begin
  if public.job_parts_wait_skip_internal() then
    return null;
  end if;
  if tg_op = 'DELETE' then
    for v_job in
      select distinct old_items.tenant_id, old_items.job_id
        from old_items
       where old_items.tenant_id is not null and old_items.job_id is not null
    loop
      perform public.mechanic_job_parts_wait_evaluate_internal(v_job.tenant_id, v_job.job_id, 'lines');
    end loop;
  else
    for v_job in
      select distinct new_items.tenant_id, new_items.job_id
        from new_items
       where new_items.tenant_id is not null
         and new_items.job_id is not null
         and (tg_op = 'UPDATE' or new_items.created_at > clock_timestamp() - interval '5 minutes')
    loop
      perform public.mechanic_job_parts_wait_evaluate_internal(v_job.tenant_id, v_job.job_id, 'lines');
    end loop;
  end if;
  return null;
exception when others then
  raise warning 'mechanic_job_items_parts_wait_shadow: %', sqlerrm;
  return null;
end;
$$;

revoke all on function public.mechanic_job_items_parts_wait_shadow() from public, anon, authenticated;

drop trigger if exists zz_mechanic_job_items_parts_wait_insert on public.mechanic_job_items;
create trigger zz_mechanic_job_items_parts_wait_insert
  after insert on public.mechanic_job_items
  referencing new table as new_items
  for each statement
  -- Off while recovering a job from a backup (R-31).
  when (not public.workshop_restore_effect_suppressed(
    'public.mechanic_job_items'::regclass, 'zz_mechanic_job_items_parts_wait_insert'::name))
  execute function public.mechanic_job_items_parts_wait_shadow();
drop trigger if exists zz_mechanic_job_items_parts_wait_update on public.mechanic_job_items;
create trigger zz_mechanic_job_items_parts_wait_update
  after update on public.mechanic_job_items
  referencing new table as new_items
  for each statement execute function public.mechanic_job_items_parts_wait_shadow();
drop trigger if exists zz_mechanic_job_items_parts_wait_delete on public.mechanic_job_items;
create trigger zz_mechanic_job_items_parts_wait_delete
  after delete on public.mechanic_job_items
  referencing old table as old_items
  for each statement execute function public.mechanic_job_items_parts_wait_shadow();

-- Una aprobación nueva o deshecha.
create or replace function public.mechanic_job_approvals_parts_wait_shadow()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' and new.created_at < clock_timestamp() - interval '5 minutes' then
    return null;
  end if;
  perform public.mechanic_job_parts_wait_evaluate_internal(new.tenant_id, new.job_id, 'approval');
  return null;
exception when others then
  raise warning 'mechanic_job_approvals_parts_wait_shadow: %', sqlerrm;
  return null;
end;
$$;

revoke all on function public.mechanic_job_approvals_parts_wait_shadow() from public, anon, authenticated;

drop trigger if exists zz_mechanic_job_approvals_parts_wait on public.mechanic_job_approvals;
create trigger zz_mechanic_job_approvals_parts_wait
  after insert or update of undone_at on public.mechanic_job_approvals
  for each row
  when (not public.workshop_restore_effect_suppressed(
    'public.mechanic_job_approvals'::regclass, 'zz_mechanic_job_approvals_parts_wait'::name))
  execute function public.mechanic_job_approvals_parts_wait_shadow();

-- Un cambio de estado de ahora (no uno repuesto con su hora original).
create or replace function public.mechanic_job_status_transitions_parts_wait_shadow()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.occurred_at < clock_timestamp() - interval '5 minutes' then
    return null;
  end if;
  perform public.mechanic_job_parts_wait_evaluate_internal(new.tenant_id, new.job_id, 'status');
  return null;
exception when others then
  raise warning 'mechanic_job_status_transitions_parts_wait_shadow: %', sqlerrm;
  return null;
end;
$$;

revoke all on function public.mechanic_job_status_transitions_parts_wait_shadow() from public, anon, authenticated;

drop trigger if exists zz_mechanic_job_status_transitions_parts_wait on public.mechanic_job_status_transitions;
create trigger zz_mechanic_job_status_transitions_parts_wait
  after insert on public.mechanic_job_status_transitions
  for each row
  when (not public.workshop_restore_effect_suppressed(
    'public.mechanic_job_status_transitions'::regclass, 'zz_mechanic_job_status_transitions_parts_wait'::name))
  execute function public.mechanic_job_status_transitions_parts_wait_shadow();

-- La factura o el borrado del trabajo: sólo cierra lo que estaba abierto.
create or replace function public.mechanic_jobs_parts_wait_shadow()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if exists (
    select 1 from public.mechanic_job_parts_waits wait
     where wait.tenant_id = new.tenant_id
       and wait.job_id = new.id
       and wait.closed_at is null
  ) then
    perform public.mechanic_job_parts_wait_evaluate_internal(new.tenant_id, new.id, 'job');
  end if;
  return null;
exception when others then
  raise warning 'mechanic_jobs_parts_wait_shadow: %', sqlerrm;
  return null;
end;
$$;

revoke all on function public.mechanic_jobs_parts_wait_shadow() from public, anon, authenticated;

drop trigger if exists zz_mechanic_jobs_parts_wait on public.mechanic_jobs;
create trigger zz_mechanic_jobs_parts_wait
  after update of invoice_id, deleted_at on public.mechanic_jobs
  for each row
  when (old.invoice_id is distinct from new.invoice_id or old.deleted_at is distinct from new.deleted_at)
  execute function public.mechanic_jobs_parts_wait_shadow();

-- El stock de un producto cambió: los trabajos abiertos que lo piden.
create or replace function public.products_parts_wait_shadow()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job record;
begin
  if public.job_parts_wait_skip_internal() then
    return null;
  end if;
  for v_job in
    select distinct item.job_id
      from public.mechanic_job_items item
      join public.mechanic_jobs job
        on job.id = item.job_id
       and job.tenant_id = item.tenant_id
      left join public.job_statuses status
        on status.id = job.status_id
       and status.tenant_id = job.tenant_id
     where item.tenant_id = new.tenant_id
       and item.product_id = new.id
       and item.item_type = 'product'
       and job.deleted_at is null
       and job.invoice_id is null
       and coalesce(status.stage, 'taller') <> 'cerrado'
  loop
    perform public.mechanic_job_parts_wait_evaluate_internal(new.tenant_id, v_job.job_id, 'stock');
  end loop;
  return null;
exception when others then
  raise warning 'products_parts_wait_shadow: %', sqlerrm;
  return null;
end;
$$;

revoke all on function public.products_parts_wait_shadow() from public, anon, authenticated;

drop trigger if exists zz_products_parts_wait on public.products;
create trigger zz_products_parts_wait
  after update of stock_quantity on public.products
  for each row
  when (old.stock_quantity is distinct from new.stock_quantity)
  execute function public.products_parts_wait_shadow();
