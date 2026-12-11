-- Mover entradas de un menú del sitio en una sola escritura.
--
-- «Menús» ordenaba pidiendo una fila a la vez (un viaje por hermano, y el
-- primero siempre fallaba porque le faltaban columnas) y «Mover a…» escribía
-- cada entrada por separado: una caída al medio dejaba el menú a medias. Aquí
-- las entradas pasan a su lugar y sus hermanas se renumeran juntas, o nada.

begin;

create or replace function public.move_website_navigation(
  p_tenant_id uuid,
  p_navigation_ids uuid[],
  p_parent_id uuid,
  p_index integer
)
returns integer
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_count integer := coalesce(cardinality(p_navigation_ids), 0);
  v_location text;
  v_locations integer;
  v_found integer;
  v_index integer;
  v_written integer;
begin
  if auth.uid() is null
     or p_tenant_id is null
     or public.user_tenant_id() is distinct from p_tenant_id
     or not coalesce(public.can_edit_tenant_settings(p_tenant_id), false) then
    raise exception 'website_navigation_move_forbidden'
      using errcode = '42501';
  end if;
  if v_count = 0 then
    return 0;
  end if;

  -- El menú entero se queda quieto mientras se reordena.
  perform nav.id
  from public.website_navigation as nav
  where nav.tenant_id = p_tenant_id
  order by nav.id
  for update;

  select count(*), count(distinct nav.menu_location), min(nav.menu_location)
  into v_found, v_locations, v_location
  from public.website_navigation as nav
  where nav.tenant_id = p_tenant_id
    and nav.id = any (p_navigation_ids);
  if v_found <> v_count or v_locations <> 1 then
    raise exception 'website_navigation_not_found'
      using errcode = 'P0002';
  end if;

  if p_parent_id is not null then
    if not exists (
      select 1
      from public.website_navigation as nav
      where nav.tenant_id = p_tenant_id
        and nav.id = p_parent_id
        and nav.menu_location = v_location
    ) then
      raise exception 'website_navigation_parent_not_found'
        using errcode = 'P0002';
    end if;
    -- Ninguna queda dentro de sí misma ni de lo que ella contiene.
    if exists (
      with recursive holder as (
        select nav.id, nav.parent_id, 1 as depth
        from public.website_navigation as nav
        where nav.tenant_id = p_tenant_id
          and nav.id = p_parent_id
        union all
        select nav.id, nav.parent_id, holder.depth + 1
        from public.website_navigation as nav
        join holder on nav.id = holder.parent_id
        where nav.tenant_id = p_tenant_id
          and holder.depth < 20
      )
      select 1 from holder where holder.id = any (p_navigation_ids)
    ) then
      raise exception 'website_navigation_inside_itself'
        using errcode = '22023';
    end if;
  end if;

  select least(greatest(coalesce(p_index, 0), 0), count(*))
  into v_index
  from public.website_navigation as nav
  where nav.tenant_id = p_tenant_id
    and nav.menu_location = v_location
    and nav.parent_id is not distinct from p_parent_id
    and nav.id <> all (p_navigation_ids);

  with staying as (
    select
      nav.id,
      (row_number() over (
        order by nav.order_index, nav.created_at, nav.id
      ) - 1)::integer as place
    from public.website_navigation as nav
    where nav.tenant_id = p_tenant_id
      and nav.menu_location = v_location
      and nav.parent_id is not distinct from p_parent_id
      and nav.id <> all (p_navigation_ids)
  ),
  placed as (
    select
      staying.id,
      case
        when staying.place < v_index then staying.place
        else staying.place + v_count
      end as place
    from staying
    union all
    select moved.id, v_index + moved.at::integer - 1
    from unnest(p_navigation_ids) with ordinality as moved(id, at)
  )
  update public.website_navigation as nav
  set
    parent_id = p_parent_id,
    order_index = placed.place,
    updated_at = now()
  from placed
  where nav.id = placed.id
    and nav.tenant_id = p_tenant_id
    and (
      nav.parent_id is distinct from p_parent_id
      or nav.order_index is distinct from placed.place
    );
  get diagnostics v_written = row_count;
  return v_written;
end;
$$;

comment on function public.move_website_navigation(
  uuid, uuid[], uuid, integer
) is
  'Puts website menu entries under a parent (null: the top level) from an '
  'index, renumbering their siblings, in one write. 42501 without canonical '
  'edit authority; never inside themselves.';

revoke all on function public.move_website_navigation(
  uuid, uuid[], uuid, integer
) from public, anon, authenticated, service_role;
grant execute on function public.move_website_navigation(
  uuid, uuid[], uuid, integer
) to authenticated;

commit;
