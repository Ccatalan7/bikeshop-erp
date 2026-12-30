-- Lee lo que dejó 20261231361000, sin tocar nada.
select 1/(case when not exists (
    select 1 from public.service_profile_questions question
     where question.tenant_id is null
       and question.label ~* 'pedalier|shell|bore|rotor|driver|freehub|derailleur|pinon|cinta de aro|\mfluido|reemplazar')
   and not exists (
    select 1 from public.service_profile_questions question
     cross join lateral jsonb_array_elements(case when jsonb_typeof(question.options_json) = 'array' then question.options_json else '[]'::jsonb end) option
     where question.tenant_id is null
       and option->>'label' ~* 'rotor|friccion|danad|danio|corrosion|pinon|quick release|thru axle|bolt-on|cartridge|one-piece|maneta|short reach|long reach')
  then 1 else 0 end) as sin_palabras_de_catalogo;
-- Mismas preguntas, mismos valores: 83 preguntas, y ninguna opción sin nombre.
select 1/(case when (select count(*) from public.service_profile_questions where tenant_id is null) >= 83
                and not exists (
    select 1 from public.service_profile_questions question
     cross join lateral jsonb_array_elements(case when jsonb_typeof(question.options_json) = 'array' then question.options_json else '[]'::jsonb end) option
     where question.tenant_id is null and (coalesce(option->>'value', '') = '' or coalesce(option->>'label', '') = ''))
  then 1 else 0 end) as mismas_preguntas;
select 1/(case when not exists (
    select 1 from public.service_profiles where tenant_id is null and (name || ' ' || coalesce(description, '')) ~* 'pedalier|rotor|headset|radios|caliper')
  then 1 else 0 end) as nombres;
