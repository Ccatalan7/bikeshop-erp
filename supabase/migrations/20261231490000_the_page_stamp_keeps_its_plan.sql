-- La huella de las páginas de la tienda se planifica una vez y no en cada llamada (R-53).
--
-- Antes de entregar una página guardada, el servidor de la tienda pregunta «¿cambió algo?» con
-- get_public_storefront_change_stamp_v1. Era SQL con SET, y Postgres 17 la planifica de nuevo cada vez: 55.156
-- llamadas a 3,75 ms (pg_stat_statements, 2026-12-30). Es la misma raíz de R-40 y R-46, y el mismo arreglo de
-- 20261209235117: plpgsql guarda su plan entre llamadas, y el plan no depende del taller.
--
-- La fórmula es la misma letra por letra, así que la huella no cambia y ninguna página guardada se rehace: la
-- migración compara la de cada taller antes y después, en la misma foto, y si una difiere no se aplica.
--
-- Prueba: supabase/tests/public_storefront_change_stamp.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231490000_the_page_stamp_keeps_its_plan.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '30s';
-- Los contadores de escritura se leen una sola vez en toda la transacción.
set local stats_fetch_consistency = 'snapshot';

create temporary table page_stamp_before on commit drop as
select shop.id, public.get_public_storefront_change_stamp_v1(shop.id) as stamp from public.tenants shop;

create or replace function public.get_public_storefront_change_stamp_v1(p_tenant_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
begin
  return pg_catalog.md5(
    coalesce((
      select pg_catalog.string_agg(b.id::text || ':' || b.xmin::text
                                   || ':' || b.ctid::text, ','
                                   order by b.id)
        from public.website_blocks b
       where b.tenant_id = p_tenant_id
    ), '')
    || '|' ||
    coalesce((
      select pg_catalog.string_agg(p.id::text || ':' || p.xmin::text
                                   || ':' || p.ctid::text, ','
                                   order by p.id)
        from public.website_pages p
       where p.tenant_id = p_tenant_id
    ), '')
    || '|' ||
    coalesce((
      select pg_catalog.string_agg(s.key || ':' || s.xmin::text
                                   || ':' || s.ctid::text, ','
                                   order by s.key)
        from public.website_settings s
       where s.tenant_id = p_tenant_id
    ), '')
    || '|' ||
    coalesce((
      select pg_catalog.string_agg(n.id::text || ':' || n.xmin::text
                                   || ':' || n.ctid::text, ','
                                   order by n.id)
        from public.website_navigation n
       where n.tenant_id = p_tenant_id
    ), '')
    || '|' ||
    coalesce((
      select pg_catalog.string_agg(
               watched.name || ':' || (
                 pg_catalog.pg_stat_get_tuples_inserted(c.oid)
                 + pg_catalog.pg_stat_get_tuples_updated(c.oid)
                 + pg_catalog.pg_stat_get_tuples_deleted(c.oid)
               )::text,
               ',' order by watched.name)
        from pg_catalog.unnest(
               private.public_storefront_watched_tables_v1()
             ) as watched(name)
        join pg_catalog.pg_class c
          on c.relname = watched.name
         and c.relnamespace = 'public'::pg_catalog.regnamespace
    ), '')
  );
end
$$;

do $$
begin
  if exists (select from page_stamp_before before
              where before.stamp is distinct from public.get_public_storefront_change_stamp_v1(before.id)) then
    raise exception 'La huella de una tienda cambió: la fórmula nueva no es la misma';
  end if;
end
$$;

commit;
