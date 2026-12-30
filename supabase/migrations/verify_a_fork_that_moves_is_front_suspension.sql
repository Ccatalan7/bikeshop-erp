select 1/(case when not exists (
  select from public.bike_profiles profile
    join public.bike_photo_sets taken on taken.tenant_id = profile.tenant_id and taken.bike_id = profile.bike_id
   where profile.technical_profile #>> '{values,suspensionLayout}' = 'rigid'
     and profile.technical_profile #>> '{sources,suspensionLayout}' = 'bike_type'
     and coalesce(profile.technical_profile #>> '{confirmed,suspensionLayout}', 'false') <> 'true'
     and taken.reading #>> '{facts,fork_travel_mm,value}' ~ '^[1-9][0-9]*([.,][0-9]+)?$') then 1 else 0 end) as ninguna_contradice_su_foto;
