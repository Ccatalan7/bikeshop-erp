-- Deshace 20261217140000_the_reason_is_what_was_marked: el motivo vuelve a decir el
-- porcentaje que guarda el formulario (20261217110000).

begin;

set local lock_timeout = '5s';

create or replace function public.job_sheet_piece_reason_internal(p_piece text, p_seen jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  with seen as (
    select case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end as pads,
           case when p_seen->>'rotor_thickness_mm' ~ '^[0-9.]+$' then (p_seen->>'rotor_thickness_mm')::numeric end as rotor,
           case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric end as chain,
           case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]'::jsonb end as signs,
           coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition') as bearing
  )
  select case p_piece
    when 'pads' then case
      when p_seen->>'pad_contamination_status' = 'replace' then 'Para cambiar'
      when seen.pads >= 60 then 'Gastadas al ' || round(seen.pads) || ' %'
      when p_seen->>'pad_contamination_status' = 'contaminated' then 'Contaminadas' end
    when 'rotor' then case
      when p_seen->>'rotor_trueness_status' = 'replace' then 'Para cambiar'
      when seen.rotor between 0.5 and 1.55 then 'Delgado, ' || replace(seen.rotor::text, '.', ',') || ' mm'
      when p_seen->>'rotor_trueness_status' = 'attention' then 'Doblado'
      when p_seen->>'rotor_contamination_status' = 'contaminated' then 'Contaminado' end
    when 'brake' then case
      when seen.signs ? 'low_power' then 'Frena poco'
      when seen.signs ? 'spongy_lever' then 'Manilla esponjosa'
      when seen.signs ? 'rubbing' then 'Roza'
      when seen.signs ? 'vibration' then 'Vibra'
      when seen.signs ? 'noise' then 'Suena' end
    when 'bearing' then case seen.bearing
      when 'replace' then 'Para cambiar'
      when 'play' then 'Con juego'
      when 'rough' then 'Gira áspero'
      when 'service' then 'Pide mantención' end
    when 'wheel' then case
      when p_seen->>'rim_condition' = 'bent' then 'Llanta doblada'
      when p_seen->>'spoke_condition' = 'loose' then 'Rayos sueltos'
      when p_seen->>'spoke_condition' = 'uneven' then 'Descentrada' end
    when 'tire' then case p_seen->>'tire_condition' when 'damaged' then 'Dañado' when 'worn' then 'Gastado' end
    -- Menos de 2 es la elongación medida, no el desgaste.
    when 'chain' then case when seen.chain between 50 and 100 then 'Gastada al ' || round(seen.chain) || ' %' end
    when 'sprockets' then case p_seen->>'cassette_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'chainrings' then case p_seen->>'chainring_condition' when 'replace' then 'Para cambiar' end
    when 'derailleur' then case p_seen->>'rear_derailleur_condition' when 'bent' then 'Doblado' end
    when 'front_derailleur' then case p_seen->>'front_derailleur_condition' when 'bent' then 'Doblado' end
    when 'shifter' then case p_seen->>'shifter_condition' when 'replace' then 'Para cambiar' when 'sticky' then 'Pegado' end
    when 'cables' then case
      when p_seen->>'cable_condition' = 'frayed' then 'Piola deshilachada'
      when p_seen->>'cable_condition' = 'housing_damaged' then 'Funda dañada'
      when p_seen->>'cable_condition' = 'corroded' then 'Piola oxidada'
      when p_seen->>'rear_derailleur_condition' = 'bent' then 'Desviador doblado'
      when p_seen->>'cable_condition' = 'high_friction' then 'Cable duro' end
    when 'dirt' then case p_seen->>'chain_lubrication_status'
      when 'contaminated' then 'Transmisión sucia' when 'dirty' then 'Transmisión sucia' when 'dry' then 'Transmisión seca' end
    when 'fork' then case p_seen->>'fork_condition'
      when 'play' then 'Con juego' when 'sticky' then 'Pegada' when 'rough' then 'Áspera' when 'service' then 'Pide mantención' end
  end
  from seen
$$;

commit;
