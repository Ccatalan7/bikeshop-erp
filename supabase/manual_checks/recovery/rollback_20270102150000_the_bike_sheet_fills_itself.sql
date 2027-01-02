-- Deshace 20270102150000: quita lo que llenó y deja lo demás como estaba.
begin;
select cron.unschedule('vinabike_bike_sheets');
update public.bike_profiles p set technical_profile = (
  select jsonb_build_object('values', coalesce(p.technical_profile -> 'values', '{}') - k.keys, 'sources', coalesce(p.technical_profile -> 'sources', '{}') - k.keys,
                            'confirmed', coalesce(p.technical_profile -> 'confirmed', '{}') - k.keys)
    from (select coalesce(array_agg(r.fact_key), '{}') as keys from public.bike_fact_reasons r
           where r.bike_id = p.bike_id and p.technical_profile #>> array['sources', r.fact_key] in ('history', 'record', 'catalog')
             and coalesce(p.technical_profile #>> array['confirmed', r.fact_key], 'false') <> 'true') k) || (p.technical_profile - array['values', 'sources', 'confirmed'])
 where exists (select from public.bike_fact_reasons r where r.bike_id = p.bike_id);
update public.bikes b set rear_hub_spacing_mm = null where exists (select from public.bike_fact_reasons r where r.bike_id = b.id and r.fact_key = 'rearHubSpacingMm' and r.value = to_jsonb(b.rear_hub_spacing_mm));
update public.bikes b set front_hub_spacing_mm = null where exists (select from public.bike_fact_reasons r where r.bike_id = b.id and r.fact_key = 'frontHubSpacingMm' and r.value = to_jsonb(b.front_hub_spacing_mm));
drop function if exists public.fill_bike_sheets_every_night_internal(), public.fill_bike_sheets_internal(uuid, uuid[]), public.bike_known_internal(uuid, uuid[]),
  public.bike_signs_internal(uuid, uuid[]), public.bike_fact_valid_internal(text, jsonb);
drop table if exists public.bike_fact_reasons, public.bike_model_sheets;
commit;
