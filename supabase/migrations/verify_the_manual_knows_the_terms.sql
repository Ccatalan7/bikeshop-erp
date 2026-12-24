-- Sólo lectura: cae antes de 20261224040000 y pasa después.
select 1 / (case when (
  -- Cada taller con manual tiene las dos fichas, y dicen lo mismo que sus ajustes.
  select bool_and(told.fichas = 2)
    from public.tenants tenant
    cross join lateral (
      select count(*) as fichas
        from public.shop_manual_entries entry
       where entry.tenant_id = tenant.id
         and entry.fact_key in ('garantia', 'condiciones_recepcion')
         and entry.retired_at is null
         and entry.source_kind = 'records') told
   where tenant.is_active and exists (select 1 from public.shop_manual_entries entry where entry.tenant_id = tenant.id and entry.fact_key is not null)
) and exists (
  select 1 from pg_trigger
   where tgrelid = 'public.company_settings'::regclass and tgname = 'shop_manual_follows_terms' and tgenabled = 'O'
) and not exists (
  select 1
    from unnest(array['anon', 'authenticated', 'service_role']) who
    cross join (select oid from pg_proc where pronamespace = 'public'::regnamespace
                 and proname in ('shop_manual_terms_internal', 'refresh_shop_manual_terms_internal', 'shop_manual_follows_terms_internal')) fn
   where has_function_privilege(who, fn.oid, 'execute')
) then 1 else 0 end) as el_manual_sabe_los_plazos;
