-- Lectura de 20261224030000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when not exists (select from public.bike_fact_spec_links where component_label ~ '\m(rotor|driver)\M')
  and exists (select from public.bike_fact_spec_links where component_label = 'disco delantero') then 1 else 0 end) as las_etiquetas;
select 1 / (case when public.bike_fact_requirement_text('freehubType', 'shimano_hg') = 'el núcleo trasero es «Shimano HG»'
  and public.installed_bike_fact_label('frontRotorMount', '"center_lock"') like '% en el anclaje del disco delantero'
  and public.bike_fact_requirement_advice('frontRotorMount') like 'Un disco Center Lock%'
  and public.bike_fact_requirement_advice('freehubType') like '%si es otro, corrígelo en la ficha%'
  and public.bike_fact_pending_text('hub_change') like '%el núcleo lo dice la maza nueva%' then 1 else 0 end) as las_frases;
select 1 / (case when (select count(*) from public.assistant_diagnosis_field_registry_internal_v1() r where to_jsonb(r)::text ~ 'rotor (delantero|trasero)') = 0 then 1 else 0 end) as el_diagnostico;
