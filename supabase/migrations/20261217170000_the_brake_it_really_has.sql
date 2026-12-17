-- Lo que se vio al revisar «El diagnóstico pide» en la pantalla real (2026-12-17).
--
--   - El taller puso patines atrás y anotó «disco» en el diagnóstico: adelante puede llevar
--     cualquiera de los dos. Cuando lo que se puso y lo que se anotó no calzan, la fila dice
--     «Pastillas o patines» en vez de elegir uno.
--   - La primera opción tenía una unidad y hacían falta dos: va primero lo que alcanza.
--   - En la ficha, un freno con «cambio urgente» quedaba detrás de «Ver 3 más», porque el
--     orden era por monto y eso no tiene precio: va primero lo que tiene un motivo anotado.
--   - Un trabajo con una tarea que apura más que él salía dos veces en el mismo grupo: sube
--     a la altura de su tarea y la trae adentro, en una sola tarjeta.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217170000_the_brake_it_really_has.sql

begin;

set local lock_timeout = '5s';

-- Si la bici frena con patines: lo dice lo que el taller le puso y, si no, lo que anotó en
-- el diagnóstico o su ficha. Nulo si no se sabe, si lleva de los dos o si se contradicen.
create or replace function public.job_bike_has_rim_brakes_internal(p_tenant_id uuid, p_bike_id uuid, p_lines jsonb, p_sheet jsonb)
returns boolean
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  with said as (
    select (select string_agg(line.name, ' | ') from jsonb_to_recordset(p_lines) as line(name text, gone boolean) where not line.gone) as lines,
           translate(lower(concat_ws(' ', p_sheet#>>'{front_brake,notes}', p_sheet#>>'{rear_brake,notes}')), 'áéíóúüñ', 'aeiouun') as notes
  ), known as (
    select coalesce(said.lines ~ '\m(patin|patines|herradura|herraduras|v-?brake)\M', false) as rim,
           coalesce(said.lines ~ '(\mpastillas?\M|\mdisco|\mrotor|hidraulic|\mpurgado|\msangrado|\mcaliper)', false) as disc,
           case
             when said.notes ~ 'tipo de freno: (v-?brake|cantilever|herradura|caliper|tiro)' then true
             when said.notes ~ 'tipo de freno: (disco|hidraulic|mecanic)' then false
             else (select case profile.technical_profile->'values'->>'brakeType'
                            when 'rim' then true when 'hydraulic_disc' then false when 'mechanical_disc' then false end
                     from public.bike_profiles profile
                    where profile.tenant_id = p_tenant_id and profile.bike_id = p_bike_id
                    limit 1) end as noted
      from said
  )
  select case
    when known.rim and known.disc then null
    when known.rim or known.disc then case when coalesce(known.noted, known.rim) = known.rim then known.rim end
    else known.noted end
    from known
$$;

-- Con qué se resuelve: lo que el taller tiene y más usa para esa pieza. Un repuesto, de su
-- categoría: lo que calza, primero lo que alcanza para las piezas que faltan, después lo que
-- hay, y sin lo que dice otra medida. Un servicio, de su parte y sin las mantenciones
-- completas. `p_search` es el de la fila: dice si la bici frena con patines o con pastillas.
drop function public.job_diagnosis_gap_options_v1(text, text, uuid, text);
create function public.job_diagnosis_gap_options_v1(p_key text, p_search text default null, p_bike_id uuid default null,
  p_side text default 'none', p_quantity numeric default 1)
returns table (product_id uuid, name text, price numeric, stock integer, used integer, service boolean, fits boolean)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with tenant as (
    select public.user_tenant_id() as id
  ), ask as (
    select ask.part, ask.service, ask.covers
      from public.job_sheet_asks_internal('{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
     where ask.key = p_key
     limit 1
  ), bike as (
    select jsonb_build_object(
             'speeds', coalesce((regexp_match(sheet.data->>'drivetrainConfig', 'x(\d{1,2})$'))[1]::integer,
                         case when sheet.data->>'drivetrainConfig' = 'singlespeed' then 1
                              when sheet.data->>'drivetrainSpeeds' ~ '^([1-9]|1[0-3])$' then (sheet.data->>'drivetrainSpeeds')::integer end),
             'rotor', case when sheet.data->>(case p_side when 'front' then 'frontRotorSizeMm' else 'rearRotorSizeMm' end) ~ '^\d{3}$'
                        then (sheet.data->>(case p_side when 'front' then 'frontRotorSizeMm' else 'rearRotorSizeMm' end))::integer end,
             'road', case when sheet.data->>'rimBrakeFamily' like 'road%' then true when sheet.data->>'rimBrakeFamily' is not null then false end,
             'wheel', (regexp_match(replace(bike.wheel_size, ',', '.'), '(12|16|18|20|24|26|27\.5|28|29|650|700)'))[1]) as said
      from tenant
      join public.bikes bike on bike.id = p_bike_id and bike.tenant_id = tenant.id
      left join public.bike_profiles profile on profile.bike_id = bike.id and profile.tenant_id = tenant.id
      cross join lateral (select case when jsonb_typeof(profile.technical_profile->'values') = 'object' then profile.technical_profile->'values' else '{}'::jsonb end as data) sheet
  ), found as (
    select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')) as name, product.price, false as service,
           greatest(coalesce(product.inventory_qty, 0), 0) as stock
      from tenant
      join ask on not ask.service
      join public.product_categories category on category.tenant_id = tenant.id
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') ~ ask.covers
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') !~ '(/ calipers|/ herraduras|/ frenos hidraulicos|/ kits|/ biela izquierda|/ catalina)'
      join public.products product on product.category_id = category.id and product.tenant_id = tenant.id
     where product.is_active and product.price > 0 and not coalesce(product.is_service, false)
       and case p_key
             when 'pads:brakes' then product.name !~* 'el[eé]ctrico' and case
               when p_search like 'patin%' then product.name ~* '(pat[ií]n|zapata|goma)'
               when p_search like 'pastilla%' then product.name ~* 'pastilla' else true end
             when 'shifter:shifting' then product.name ~* '(cambio|shifter|vel|speed)' else true end
    union all
    select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')), product.price, true, null
      from tenant
      join ask on ask.service
      join public.products product on product.tenant_id = tenant.id and product.is_service
      cross join lateral public.job_line_kind_internal(tenant.id, product.id, 'service', null, product.name) kind
     where product.is_active and product.price > 0 and kind.part = ask.part and not kind.whole
  ), counted as (
    select found.*, (select count(distinct item.job_id)::integer from public.mechanic_job_items item
                      where item.tenant_id = (select tenant.id from tenant)
                        and (item.product_id = found.id or item.service_product_id = found.id)
                        and item.created_at > now() - interval '1 year') as used,
           case when not found.service then public.job_option_fits_internal(p_key, found.name, (select bike.said from bike)) end as fits
      from found
  )
  select counted.id, counted.name, counted.price, counted.stock, counted.used, counted.service, counted.fits
    from counted
   where coalesce(counted.fits, true)
   order by counted.fits desc nulls last, coalesce(counted.stock >= greatest(p_quantity, 1), true) desc,
            coalesce(counted.stock > 0, true) desc, counted.used desc, counted.price, counted.name
   limit 5
$$;

revoke all on function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric) from public, anon, service_role;
grant execute on function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric) to authenticated;

-- Lo que le falta a una bici, en el mismo orden que la tarjeta de «Hoy»: lo que pidió el
-- diagnóstico, lo que tiene un motivo anotado y recién después por monto.
do $patch$
declare
  v_def text := pg_get_functiondef('public.bike_pending_work_internal(uuid,uuid[],uuid)'::regprocedure);
  v_was constant text := $a$   order by listed.same_job desc, listed.left_at desc, listed.total desc nulls last, listed.name$a$;
begin
  if position(v_was in v_def) = 0 then
    raise exception 'bike_pending_work_internal no tiene el orden que se revisó';
  end if;
  execute replace(v_def, v_was, $b$   order by listed.same_job desc, max(listed.left_at) over (partition by listed.job_id) desc, listed.job_id,
            (listed.basis = 'sheet') desc, (listed.reason is not null) desc, listed.total desc nulls last, listed.name$b$);
end;
$patch$;

-- La lista entera. Una tarea de un trabajo que ya está en ella va justo antes que él, y la
-- fila del trabajo la trae en `tasks`: son pasos de lo mismo. Nunca baja una que apura más
-- que su trabajo: si están en el mismo grupo, el que sube es el trabajo. Lo demás que
-- Claude leyó de ese trabajo va en `asks`; un reclamo no se esconde dentro de una fila de
-- más abajo.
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
  ), active as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), jobs as (
    -- En su grupo, el trabajo va a la altura de lo que más apura de él.
    select active.n, active.item, active.job_id, active.part,
           coalesce(first.rank, active.rank) as rank, case when first.rank is null then active.sort_at else first.sort_at end as sort_at,
           first.rank is not null as raised
      from active
      left join lateral (
        select task.rank, task.sort_at
          from rows task
         where task.job_id = active.job_id and task.item->>'kind' = 'task' and task.part = active.part and task.rank < active.rank
         order by task.rank, task.sort_at
         limit 1
      ) first on true
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when up.raised then jsonb_build_object('rank', up.rank, 'sort_at', up.sort_at) else '{}'::jsonb end
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join jobs up on up.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

notify pgrst, 'reload schema';

commit;
