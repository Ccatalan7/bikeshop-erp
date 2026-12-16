-- Vuelta atrás de 20261216201500: la compra vuelve a «Con calma», con llave de
-- la semana, y la piola rutera a la de cerro.
begin;
set local lock_timeout = '5s';
do $rutera$
declare
  v_function regprocedure := 'public.stock_need_internal(text,text,jsonb)'::regprocedure;
begin
  execute replace(pg_get_functiondef(v_function), 'ruta|ruter|pera', 'ruta|pera');
end;
$rutera$;

create or replace function public.agent_today_stock_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with needs as materialized (
    select * from public.stock_needs_now_internal(p_tenant_id)
  ), week as (
    select to_char(p_now at time zone public.workshop_time_zone_internal(p_tenant_id), 'IYYY-"W"IW') as w
  ), eye as (
    select n.* from needs n
     where n.by_eye and n.rhythm = 'always' and coalesce(n.seen_at, '-infinity') < p_now - interval '7 days'
  ), short as (
    select n.* from needs n where not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
  ), wanted as (
    select n.*, n.suggest * coalesce((n.buy->>'cost')::numeric, 0) as net from needs n where n.suggest > 0
  )
  select 'stock:check:' || week.w, 'stock_check', 'calm', 'shop', 42::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', (select count(*) from eye),
           'needs', (select jsonb_agg(jsonb_build_object('key', e.need_key, 'label', e.label) order by e.used_year desc, e.label) from eye e))
    from week where exists (select 1 from eye)
  union all
  select 'stock:short:' || week.w, 'stock_short', 'calm', 'shop', 44, null, null,
         jsonb_build_object('count', (select count(*) from short),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', s.need_key, 'label', s.label, 'state', s.state,
                              'have', s.have, 'coming', nullif(s.coming + s.on_site, 0), 'per_month', s.per_month))
                              order by s.state = 'low', s.per_month desc) from short s))
    from week where exists (select 1 from short)
  union all
  select 'stock:buy:' || week.w, 'stock_buy', 'calm', 'owner', 4, null, null,
         jsonb_build_object('count', (select count(*) from wanted), 'net', (select sum(w.net) from wanted w),
           'suppliers', (select count(distinct w.buy->>'supplier_id') from wanted w),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', w.need_key, 'label', w.label, 'suggest', w.suggest,
                              'state', w.state, 'supplier', w.buy->>'supplier')) order by w.per_month desc) from wanted w))
    from week where exists (select 1 from wanted)
$function$;

revoke all on function public.agent_today_stock_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
select public.refresh_stock_needs_internal(t.id) from public.tenants t where t.is_active;
commit;
