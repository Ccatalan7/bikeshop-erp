-- Un repuesto que quedó pendiente no está puesto en la bici (R-169, 2026-12-22).
-- «Sigue» deja terminar un trabajo aunque falte una pieza. La ficha técnica ya no la
-- anotaba, pero la memoria de la bici arma su historia con todas las líneas del trabajo
-- y la daba por instalada. La pregunta queda en un solo lugar y la hacen las dos.
--
-- Ver supabase/tests/a_pending_part_is_not_on_the_bike.sql.
begin;
set local lock_timeout = '5s';

create function public.job_part_left_pending_v1(
  p_tenant_id uuid, p_job_id uuid, p_job_bike_id uuid, p_product_id uuid)
returns boolean language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select exists (
    select from public.supply_needs n
     where n.tenant_id = p_tenant_id and n.mechanic_job_id = p_job_id
       and n.origin_kind = 'mechanic_job' and n.job_move_left_open is true
       and n.product_id = p_product_id and (n.job_bike_id is null or n.job_bike_id = p_job_bike_id)
       and n.usage_state = 'pending' and n.supply_state in ('open', 'committed', 'in_purchase'))
$$;
comment on function public.job_part_left_pending_v1(uuid, uuid, uuid, uuid) is
  'Si esa línea del trabajo es un repuesto que «Sigue» dejó pendiente. Lee con los permisos de quien pregunta.';
revoke all on function public.job_part_left_pending_v1(uuid, uuid, uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function public.job_part_left_pending_v1(uuid, uuid, uuid, uuid) to authenticated, service_role;

do $pending$
declare
  memory constant text := pg_get_functiondef('public.apply_job_bike_memory_v1(uuid,jsonb,boolean)'::regprocedure);
  facts constant text := pg_get_functiondef('public.apply_job_installed_bike_facts_internal(uuid,uuid,boolean)'::regprocedure);
  memory_at constant text := $m$    for v_item in select value from jsonb_array_elements(coalesce(v_bike -> 'items', '[]'::jsonb))
    loop
$m$;
  facts_at constant text := $f$       and not exists (
         select 1 from public.supply_needs n
          where n.tenant_id = p_tenant_id and n.mechanic_job_id = p_job_id
            and n.origin_kind = 'mechanic_job' and n.job_move_left_open is true
            and n.product_id = i.product_id and (n.job_bike_id is null or n.job_bike_id = i.job_bike_id)
            and n.usage_state = 'pending' and n.supply_state in ('open','committed','in_purchase')
            and public.job_move_enabled_internal_v1(p_tenant_id)
       )$f$;
begin
  if cardinality(string_to_array(memory, memory_at)) is distinct from 2
     or cardinality(string_to_array(facts, facts_at)) is distinct from 2 then
    raise exception 'Revisar dónde se decide qué quedó instalado en la bici';
  end if;
  execute replace(memory, memory_at, memory_at || $m$      continue when public.job_part_left_pending_v1(
        v_tenant, p_job_id, v_job_bike_id, nullif(v_item ->> 'product_id', '')::uuid);
$m$);
  execute replace(facts, facts_at,
    '       and not public.job_part_left_pending_v1(p_tenant_id, p_job_id, i.job_bike_id, i.product_id)');
end
$pending$;

commit;
