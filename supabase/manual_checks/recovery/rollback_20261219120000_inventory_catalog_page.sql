-- La app vuelve a filtrar localmente sin esta lectura. El aviso de products
-- y las funciones search_text de la versión anterior permanecen intactos.
begin;
set local lock_timeout = '5s';

-- No sustituir otra versión de la lectura ni un aviso de otro dueño.
do $guard$
begin
  if exists (select from pg_proc where oid=to_regprocedure('public.inventory_catalog_page_v1(jsonb)')
             and (md5(prosrc)<>'42ed8e2d267eac3a53c739a9312adba9' or prosecdef or provolatile<>'s')) then
    raise exception 'La lectura de catálogo cambió. Revisar la migración antes de continuar.';
  end if;
  if exists (
    select from pg_trigger
     where tgrelid in ('public.product_set_components'::regclass,'public.product_categories'::regclass,
                       'public.product_brands'::regclass,'public.service_product_profile_mappings'::regclass)
       and tgname in ('table_changes_broadcast_insert','table_changes_broadcast_update','table_changes_broadcast_delete')
       and (tgfoid <> 'public.broadcast_table_changes()'::regprocedure or tgnargs<>0 or tgisinternal)
  ) then
    raise exception 'Hay un aviso de catálogo con otra configuración.';
  end if;
end
$guard$;

drop trigger if exists table_changes_broadcast_insert on public.product_set_components;
drop trigger if exists table_changes_broadcast_update on public.product_set_components;
drop trigger if exists table_changes_broadcast_delete on public.product_set_components;
drop trigger if exists table_changes_broadcast_insert on public.product_categories;
drop trigger if exists table_changes_broadcast_update on public.product_categories;
drop trigger if exists table_changes_broadcast_delete on public.product_categories;
drop trigger if exists table_changes_broadcast_insert on public.product_brands;
drop trigger if exists table_changes_broadcast_update on public.product_brands;
drop trigger if exists table_changes_broadcast_delete on public.product_brands;
drop trigger if exists table_changes_broadcast_insert on public.service_product_profile_mappings;
drop trigger if exists table_changes_broadcast_update on public.service_product_profile_mappings;
drop trigger if exists table_changes_broadcast_delete on public.service_product_profile_mappings;
drop function if exists public.inventory_catalog_page_v1(jsonb);
commit;
