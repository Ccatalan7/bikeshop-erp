-- Fails before deployment and if the projection ever bypasses its sources' RLS.
select 1 / ((
  exists (select 1 from pg_class
          where oid = 'public.bike_model_reference_images'::regclass
            and relkind = 'v' and 'security_invoker=true' = any(reloptions))
  and has_table_privilege('authenticated','public.bike_model_reference_images','select')
  and not has_table_privilege('anon','public.bike_model_reference_images','select')
  and not has_table_privilege('authenticated','public.bike_model_reference_images','insert,update,delete')
  and has_schema_privilege('authenticated','storage','usage')
  and (select count(*) = 3 from pg_class
       where oid in ('public.bike_models'::regclass, 'public.bike_brands'::regclass,
                     'storage.objects'::regclass) and relrowsecurity
         and has_table_privilege('authenticated',oid,'select'))
  and exists (select 1 from storage.buckets where id = 'bike-images' and public)
  and exists (
    select 1 from pg_views where schemaname = 'public'
      and viewname = 'bike_model_reference_images'
      and definition like '%storage.objects%'
      and definition like '%bike-images%'
      and definition like '%/models/%'
      and definition like '%DISTINCT ON%'
      and definition like '%created_at DESC NULLS LAST%'
  )
  and (select array_agg(attname::text order by attnum)
       from pg_attribute where attrelid='public.bike_model_reference_images'::regclass
         and attnum > 0 and not attisdropped)
    = array['tenant_id','model_id','brand_id','brand','model','unique_name','color_key','object_path']
)::int) as bike_model_reference_access;
