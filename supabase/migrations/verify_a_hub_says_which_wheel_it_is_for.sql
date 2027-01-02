-- De la rueda de atrás no se sabe y la de adelante mide 100: una maza trasera de 135 queda por medir, no descartada.
select 1 / (case when (c ->> 'says') = 'missing' and (c ->> 'who') = 'bike' then 1 else 0 end) as sin_lado
  from jsonb_array_elements(public.fit_by_union_internal(jsonb_build_object('family', 'hub', 'side', null, 'unions',
         (select jsonb_agg(to_jsonb(u)) from public.fit_unions u where u.key = 'maza-ancho'),
         'part', '{"hub_old_mm":{"v":135,"c":"declared"}}'::jsonb, 'bike', '{"frontHubSpacingMm":[{"v":100,"c":"declared"}]}'::jsonb)) -> 'checks') c;
-- La pieza dice que es trasera: se compara sólo con la de atrás.
select 1 / (case when (c ->> 'says') = 'yes' then 1 else 0 end) as dice_su_lado
  from jsonb_array_elements(public.fit_by_union_internal(jsonb_build_object('family', 'hub', 'side', null, 'unions',
         (select jsonb_agg(to_jsonb(u)) from public.fit_unions u where u.key = 'maza-ancho'),
         'part', '{"hub_old_mm":{"v":135,"c":"declared"},"hub_package_position":{"v":"Trasera","c":"declared"}}'::jsonb,
         'bike', '{"frontHubSpacingMm":[{"v":100,"c":"declared"}],"rearHubSpacingMm":[{"v":135,"c":"declared"}]}'::jsonb)) -> 'checks') c;
select 1 / (case when (select not is_active from public.bike_norms where id = 'patin-herradura') then 1 else 0 end) as herradura;
