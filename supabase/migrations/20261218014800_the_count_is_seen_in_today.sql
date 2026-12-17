-- Contar la bodega se ve al abrir «Hoy» (2026-12-17).
--
-- «Con calma» muestra tres filas y guarda el resto detrás de «Ver más». Con el
-- orden 43 el conteo quedaba al final, después de las tareas viejas: nadie lo iba a
-- encontrar. Es una sola fila por día, así que va después de la caja y antes de lo
-- demás sin apuro.

begin;
set local lock_timeout = '5s';

create or replace function public.agent_today_counts_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with day as (
    select public.tenant_business_date(p_tenant_id, p_now) as d
  )
  select 'stock:count:' || day.d, 'stock_count', 'calm', 'shop', 8::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', due.products, 'shelf', jsonb_build_object('key', due.group_key, 'label', due.label))
    from day
    cross join lateral (select * from public.stock_count_groups_internal(p_tenant_id, p_now) g order by g.place limit 1) due
   where not exists (select 1 from public.company_settings s
                      where s.tenant_id = p_tenant_id and s.key = 'stock_count_daily' and lower(btrim(s.value)) = 'off')
     and not exists (select 1 from public.stock_counts c
                      where c.tenant_id = p_tenant_id and c.counted_at > p_now - interval '2 days'
                        and public.tenant_business_date(p_tenant_id, c.counted_at) = day.d)
$function$;

revoke all on function public.agent_today_counts_internal(uuid, uuid, timestamptz) from public, anon, authenticated;

commit;
