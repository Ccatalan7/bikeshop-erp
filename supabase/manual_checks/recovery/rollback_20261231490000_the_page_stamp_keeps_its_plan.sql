-- Vuelta atrás de 20261231490000: la huella vuelve a ser SQL, con la misma fórmula.
begin;
set local lock_timeout = '3s';
create or replace function public.get_public_storefront_change_stamp_v1(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$

  select pg_catalog.md5(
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
$$;
alter function public.get_public_storefront_change_stamp_v1(uuid) reset plan_cache_mode;
commit;
