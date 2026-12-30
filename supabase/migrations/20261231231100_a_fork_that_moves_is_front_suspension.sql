-- La horquilla con recorrido que se vio en la foto manda sobre lo que se supuso por el tipo de bici.
--
-- El formulario supone «sin suspensión» para una híbrida, y la foto de una dijo que su horquilla tiene 63 mm de recorrido:
-- las dos cosas quedaron en su ficha. La app ya no lo supone para las híbridas y las de paseo, y una horquilla con recorrido
-- lo corrige (2026-12-29). Aquí, las que ya quedaron así: sólo las que nadie confirmó y cuya foto lo dice.

begin;

set local lock_timeout = '3s';

update public.bike_profiles profile
   set technical_profile = jsonb_set(jsonb_set(jsonb_set(profile.technical_profile,
         '{values,suspensionLayout}', '"front_suspension"'), '{sources,suspensionLayout}', '"photo"'), '{confirmed,suspensionLayout}', 'false'),
       updated_at = now()
 where profile.technical_profile #>> '{values,suspensionLayout}' = 'rigid'
   and profile.technical_profile #>> '{sources,suspensionLayout}' = 'bike_type'
   and coalesce(profile.technical_profile #>> '{confirmed,suspensionLayout}', 'false') <> 'true'
   and exists (select from public.bike_photo_sets taken
                where taken.tenant_id = profile.tenant_id and taken.bike_id = profile.bike_id
                  and taken.reading #>> '{facts,fork_travel_mm,value}' ~ '^[1-9][0-9]*([.,][0-9]+)?$');

commit;
