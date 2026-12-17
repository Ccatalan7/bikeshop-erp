-- El motivo dice lo que marcó el taller, no un porcentaje (2026-12-17).
--
-- «Cadena (Gastada al 60 %)» era un número que nadie midió: en el servicio guiado se
-- elige «Desgastada», y el formulario guarda 60 para poder moverlo en una barra (25,
-- 60 y 90 en las pastillas; 10, 60 y 85 en la cadena). Dicho a un cliente parece una
-- medición. Ahora se dice en palabras, con los mismos cortes que usa el formulario.
--
-- De paso, los estados de la hoja que no decían nada: un rayo cortado, una llanta
-- trizada, una horquilla con fuga, unas piolas para cambiar, un desviador para cambiar.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217140000_the_reason_is_what_was_marked.sql

begin;

set local lock_timeout = '5s';

create or replace function public.job_sheet_piece_reason_internal(p_piece text, p_seen jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  with read as (
    select case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end as pads,
           case when p_seen->>'rotor_thickness_mm' ~ '^[0-9.]+$' then (p_seen->>'rotor_thickness_mm')::numeric end as rotor,
           case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric end as chain,
           case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]'::jsonb end as signs,
           coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition') as bearing,
           coalesce(p_seen->>'headset_noise_status', p_seen->>'noise_status') as noise
  ), seen as (
    -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
    select case when read.pads <= 1 then read.pads * 100 else read.pads end as pads,
           read.rotor,
           case when read.chain <= 1 then read.chain * 100 else read.chain end as chain,
           read.signs, read.bearing, read.noise
      from read
  )
  select case p_piece
    when 'pads' then case
      when seen.pads >= 75 then 'Cambio urgente'
      when p_seen->>'pad_contamination_status' = 'replace' then 'Para cambiar'
      when seen.pads >= 60 then 'Gastadas'
      when p_seen->>'pad_contamination_status' = 'contaminated' then 'Contaminadas' end
    when 'rotor' then case
      when p_seen->>'rotor_trueness_status' = 'replace' or p_seen->>'rotor_contamination_status' = 'replace' then 'Para cambiar'
      -- El espesor sí se mide.
      when seen.rotor between 0.5 and 1.55 then 'Delgado, ' || replace(seen.rotor::text, '.', ',') || ' mm'
      when p_seen->>'rotor_trueness_status' in ('attention', 'misaligned') then 'Desviado'
      when p_seen->>'rotor_contamination_status' = 'contaminated' then 'Contaminado' end
    when 'brake' then case
      when seen.signs ? 'low_power' then 'Frena poco'
      when seen.signs ? 'spongy_lever' then 'Manilla esponjosa'
      when seen.signs ? 'intermittent' then 'Frena a ratos'
      when seen.signs ? 'rubbing' then 'Roza'
      when seen.signs ? 'vibration' then 'Vibra'
      when seen.signs ? 'noise' then 'Suena' end
    when 'bearing' then case
      when seen.bearing = 'replace' then 'Para cambiar'
      when seen.bearing = 'play' then 'Con juego'
      when seen.bearing = 'rough' then 'Gira áspero'
      when seen.bearing = 'service' then 'Pide mantención'
      when seen.noise in ('creaking', 'clicking', 'knocking', 'service') then 'Suena' end
    when 'wheel' then case
      when p_seen->>'rim_condition' = 'cracked' then 'Llanta trizada'
      when p_seen->>'rim_condition' = 'replace' then 'Llanta para cambiar'
      when p_seen->>'rim_condition' = 'bent' then 'Llanta doblada'
      when p_seen->>'spoke_condition' = 'broken' then 'Rayo cortado'
      when p_seen->>'spoke_condition' = 'loose' then 'Rayos sueltos'
      when p_seen->>'spoke_condition' = 'uneven' then 'Descentrada' end
    when 'tire' then case p_seen->>'tire_condition'
      when 'replace' then 'Para cambiar' when 'damaged' then 'Dañado' when 'worn' then 'Gastado' end
    when 'chain' then case when seen.chain >= 75 then 'Muy gastada' when seen.chain >= 50 then 'Gastada' end
    when 'sprockets' then case p_seen->>'cassette_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'chainrings' then case p_seen->>'chainring_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'derailleur' then case p_seen->>'rear_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end
    when 'front_derailleur' then case p_seen->>'front_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end
    when 'shifter' then case p_seen->>'shifter_condition' when 'replace' then 'Para cambiar' when 'sticky' then 'Pegado' end
    when 'cables' then case
      when p_seen->>'cable_condition' = 'frayed' then 'Piola deshilachada'
      when p_seen->>'cable_condition' = 'replace' then 'Piolas para cambiar'
      when p_seen->>'cable_condition' = 'housing_damaged' then 'Funda dañada'
      when p_seen->>'cable_condition' = 'corroded' then 'Piola oxidada'
      when p_seen->>'rear_derailleur_condition' = 'bent' then 'Desviador doblado'
      when p_seen->>'cable_condition' = 'high_friction' then 'Cable duro' end
    when 'dirt' then case p_seen->>'chain_lubrication_status'
      when 'contaminated' then 'Transmisión sucia' when 'dirty' then 'Transmisión sucia' when 'dry' then 'Transmisión seca' end
    when 'fork' then case p_seen->>'fork_condition'
      when 'replace' then 'Para cambiar' when 'leaking' then 'Con fuga' when 'play' then 'Con juego'
      when 'sticky' then 'Pegada' when 'rough' then 'Áspera' when 'service' then 'Pide mantención' end
  end
  from seen
$$;

commit;
