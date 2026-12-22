-- Qué arregla cada problema, corregido mirando los 44 trabajos entregados con algo abierto (2026-12-22, R-173).
--
-- Quedaban como malas cosas que el taller sí había arreglado:
--   - Una «Mantención Full» guardada con lado «delantero» no contaba para la rueda ni el freno de atrás.
--   - Las piolas duras seguían duras después de una mantención de cambios, que las limpia y lubrica.
--     Deshilachadas, oxidadas o con la funda dañada siguen pidiendo cambiarlas.
--   - Una llanta doblada seguía doblada después de enrayar y centrar la rueda.
--   - Una mantención del sistema de transmisión no ajustaba los cambios.
--
-- Ver supabase/tests/the_bike_remembers_its_parts.sql.
begin;
set local lock_timeout = '5s';

create or replace function public.bike_findings_internal(p_sheet jsonb, p_rim boolean)
returns table(ord integer, q text, system_key text, side text, piece text, label text, says text, detail text, level integer,
  slots text[], work text, tuned boolean, passes boolean, quiet boolean)
language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  with problem(ord, q, place, piece, label, field, value, says, level, slots, work, tuned, passes) as (values
    (1, 'pads_wear', 'brakes', 'pads', 'Pastillas', 'pad_wear_percent', 'used', 'Con desgaste', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (1, 'pads_wear', 'brakes', 'pads', 'Pastillas', 'pad_wear_percent', 'worn', 'Gastadas', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (1, 'pads_wear', 'brakes', 'pads', 'Pastillas', 'pad_wear_percent', 'replace', 'Cambio urgente', 2, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (2, 'pads_dirt', 'brakes', 'pads', 'Pastillas', 'pad_contamination_status', 'dirty', 'Sucias', 1, '{brake_pad}', '^brakes: ', true, true),
    (2, 'pads_dirt', 'brakes', 'pads', 'Pastillas', 'pad_contamination_status', 'contaminated', 'Contaminadas', 2, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (2, 'pads_dirt', 'brakes', 'pads', 'Pastillas', 'pad_contamination_status', 'replace', 'Para cambiar', 2, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (3, 'rotor_thin', 'brakes', 'rotor', 'Disco', 'rotor_thickness_mm', 'used', 'Con desgaste', 1, '{rotor}', null, false, false),
    (3, 'rotor_thin', 'brakes', 'rotor', 'Disco', 'rotor_thickness_mm', 'replace', 'Delgado', 2, '{rotor}', null, false, false),
    (4, 'rotor_true', 'brakes', 'rotor', 'Disco', 'rotor_trueness_status', 'attention', 'Algo desviado', 1, '{rotor}', '(centrado|enderez|rectific|alinea).*(rotor|disco)', false, false),
    (4, 'rotor_true', 'brakes', 'rotor', 'Disco', 'rotor_trueness_status', 'misaligned', 'Desviado', 1, '{rotor}', '(centrado|enderez|rectific|alinea).*(rotor|disco)', false, false),
    (4, 'rotor_true', 'brakes', 'rotor', 'Disco', 'rotor_trueness_status', 'replace', 'Para cambiar', 2, '{rotor}', null, false, false),
    (5, 'rotor_dirt', 'brakes', 'rotor', 'Disco', 'rotor_contamination_status', 'dirty', 'Sucio', 1, '{rotor}', '^brakes: ', true, true),
    (5, 'rotor_dirt', 'brakes', 'rotor', 'Disco', 'rotor_contamination_status', 'contaminated', 'Contaminado', 2, '{rotor}', 'contamin.*(rotor|disco)', false, false),
    (5, 'rotor_dirt', 'brakes', 'rotor', 'Disco', 'rotor_contamination_status', 'replace', 'Para cambiar', 2, '{rotor}', null, false, false),
    (6, 'low_power', 'brakes', 'brake', 'Freno', 'low_power', 'yes', 'Frena poco', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', 'purg|sangr|^brakes: .*(regul|ajust|mantenc|piola|contamin)|(piola|funda).*freno', true, false),
    (7, 'spongy_lever', 'brakes', 'brake', 'Freno', 'spongy_lever', 'yes', 'Manilla esponjosa', 1, '{brake_caliper,brake_lever,complete_brake}', 'purg|sangr|^brakes: .*mantenc', false, false),
    (8, 'intermittent', 'brakes', 'brake', 'Freno', 'intermittent', 'yes', 'Frena a ratos', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', 'purg|sangr|^brakes: .*(regul|ajust|mantenc|piola|contamin)|(piola|funda).*freno', true, false),
    (9, 'rubbing', 'brakes', 'brake', 'Freno', 'rubbing', 'yes', 'Roza', 1, '{rotor,complete_brake}', '^brakes: .*(regul|ajust|mantenc)|(centrado|enderez|rectific|alinea).*(rotor|disco)', true, false),
    (10, 'vibration', 'brakes', 'brake', 'Freno', 'vibration', 'yes', 'Vibra', 1, '{brake_pad,rotor,rim_brake,complete_brake}', '^brakes: .*(regul|ajust|mantenc)|(centrado|enderez|rectific|alinea).*(rotor|disco)', true, false),
    (11, 'noise', 'brakes', 'brake', 'Freno', 'noise', 'yes', 'Suena', 1, '{brake_pad,rotor,rim_brake,complete_brake}', '^brakes: .*(regul|ajust|mantenc|contamin|limpi)|(centrado|enderez|rectific|alinea).*(rotor|disco)', true, false),
    (12, 'chain_wear', 'drivetrain', 'chain', 'Cadena', 'chain_wear', 'worn', 'Gastada', 1, '{chain,drivetrain_kit}', null, false, false),
    (12, 'chain_wear', 'drivetrain', 'chain', 'Cadena', 'chain_wear', 'replace', 'Muy gastada', 2, '{chain,drivetrain_kit}', null, false, false),
    (13, 'cassette', 'drivetrain', 'cassette', 'Piñón', 'cassette_condition', 'attention', 'Con desgaste', 1, '{cassette,drivetrain_kit}', null, false, false),
    (13, 'cassette', 'drivetrain', 'cassette', 'Piñón', 'cassette_condition', 'worn', 'Gastado', 1, '{cassette,drivetrain_kit}', null, false, false),
    (13, 'cassette', 'drivetrain', 'cassette', 'Piñón', 'cassette_condition', 'replace', 'Para cambiar', 2, '{cassette,drivetrain_kit}', null, false, false),
    (14, 'chainring', 'drivetrain', 'chainring', 'Volante', 'chainring_condition', 'attention', 'Con desgaste', 1, '{chainring,crankset}', null, false, false),
    (14, 'chainring', 'drivetrain', 'chainring', 'Volante', 'chainring_condition', 'worn', 'Gastado', 1, '{chainring,crankset}', null, false, false),
    (14, 'chainring', 'drivetrain', 'chainring', 'Volante', 'chainring_condition', 'replace', 'Para cambiar', 2, '{chainring,crankset}', null, false, false),
    (15, 'rear_derailleur', 'drivetrain', 'derailleur', 'Cambio trasero', 'rear_derailleur_condition', 'bent', 'Doblado', 2, '{rear_derailleur,derailleur_hanger}', '(postiza|patilla|colgador)', false, false),
    (15, 'rear_derailleur', 'drivetrain', 'derailleur', 'Cambio trasero', 'rear_derailleur_condition', 'replace', 'Para cambiar', 2, '{rear_derailleur}', null, false, false),
    (16, 'rear_derailleur_tune', 'drivetrain', 'derailleur', 'Cambio trasero', 'rear_derailleur_condition', 'attention', 'Requiere ajuste', 1, '{rear_derailleur}', '^shifting: |mantencion.*transmision', true, false),
    (17, 'front_derailleur', 'drivetrain', 'derailleur', 'Cambio delantero', 'front_derailleur_condition', 'bent', 'Doblado', 2, '{front_derailleur}', null, false, false),
    (17, 'front_derailleur', 'drivetrain', 'derailleur', 'Cambio delantero', 'front_derailleur_condition', 'replace', 'Para cambiar', 2, '{front_derailleur}', null, false, false),
    (18, 'front_derailleur_tune', 'drivetrain', 'derailleur', 'Cambio delantero', 'front_derailleur_condition', 'attention', 'Requiere ajuste', 1, '{front_derailleur}', '^shifting: |mantencion.*transmision', true, false),
    (19, 'shifter', 'drivetrain', 'shifter', 'Manilla de cambio', 'shifter_condition', 'replace', 'Para cambiar', 2, '{shifter,brake_shift_control}', null, false, false),
    (20, 'shifter_tune', 'drivetrain', 'shifter', 'Manilla de cambio', 'shifter_condition', 'attention', 'Imprecisa', 1, '{shifter,brake_shift_control}', '^shifting: |mantencion.*transmision', true, false),
    (20, 'shifter_tune', 'drivetrain', 'shifter', 'Manilla de cambio', 'shifter_condition', 'sticky', 'Pegada', 1, '{shifter,brake_shift_control}', '^shifting: .*mantenc|manilla|shifter|mando', true, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'frayed', 'Deshilachadas', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'corroded', 'Oxidadas', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'housing_damaged', 'Funda dañada', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'replace', 'Para cambiar', 2, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (22, 'cable_drag', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'high_friction', 'Duras', 1, '{}', '^shifting: .*(piola|funda|mantenc)|(piola|funda).*cambios|mantencion.*transmision', true, false),
    (24, 'lube', 'drivetrain', 'lube', 'Transmisión', 'chain_lubrication_status', 'dry', 'Seca', 1, '{}', '^cleaning: |limpi|lubric', true, true),
    (24, 'lube', 'drivetrain', 'lube', 'Transmisión', 'chain_lubrication_status', 'dirty', 'Sucia', 1, '{}', '^cleaning: |limpi', true, true),
    (24, 'lube', 'drivetrain', 'lube', 'Transmisión', 'chain_lubrication_status', 'contaminated', 'Muy sucia', 2, '{}', '^cleaning: |limpi', true, true),
    (25, 'tire', 'wheels', 'tire', 'Neumático', 'tire_condition', 'worn', 'Gastado', 1, '{tire}', null, false, false),
    (25, 'tire', 'wheels', 'tire', 'Neumático', 'tire_condition', 'damaged', 'Dañado', 2, '{tire}', null, false, false),
    (25, 'tire', 'wheels', 'tire', 'Neumático', 'tire_condition', 'replace', 'Para cambiar', 2, '{tire}', null, false, false),
    (26, 'wheel_true', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'attention', 'Descentrada', 1, '{wheel}', '^truing: (?!.*(rotor|disco))', true, false),
    (26, 'wheel_true', 'wheels', 'wheel', 'Rueda', 'spoke_condition', 'uneven', 'Descentrada', 1, '{wheel}', '^truing: (?!.*(rotor|disco))', true, false),
    (27, 'spokes_loose', 'wheels', 'wheel', 'Rueda', 'spoke_condition', 'loose', 'Rayos sueltos', 1, '{wheel}', '^truing: (?!.*(rotor|disco))', true, false),
    (28, 'spokes_cut', 'wheels', 'wheel', 'Rueda', 'spoke_condition', 'broken', 'Rayos cortados', 2, '{wheel}', 'enray|rayo', false, false),
    (29, 'rim', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'bent', 'Llanta doblada', 2, '{rim,wheel}', 'enray|enderez|cambio de (llanta|aro)', false, false),
    (29, 'rim', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'cracked', 'Llanta trizada', 2, '{rim,wheel}', 'cambio de (llanta|aro)', false, false),
    (29, 'rim', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'replace', 'Llanta para cambiar', 2, '{rim,wheel}', 'cambio de (llanta|aro)', false, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'play', 'Con juego', 1, '{hub,wheel}', '^hubs: ', true, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'rough', 'Gira áspera', 1, '{hub,wheel}', '^hubs: ', true, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'service', 'Pide mantención', 1, '{hub,wheel}', '^hubs: ', true, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'replace', 'Para cambiar', 2, '{hub,wheel}', '(cambio|reemplaz).*(rodamient|bolita|maza)', false, false),
    (31, 'tubeless', 'wheels', 'tubeless', 'Tubeless', 'tubeless_status', 'leaking', 'Pierde aire', 1, '{}', 'tubeless|sellante', false, false),
    (31, 'tubeless', 'wheels', 'tubeless', 'Tubeless', 'tubeless_status', 'dry_sealant', 'Líquido seco', 1, '{}', 'tubeless|sellante', false, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'play', 'Con juego', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'rough', 'Gira áspero', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'service', 'Pide mantención', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'replace', 'Para cambiar', 2, '{bottom_bracket,bottom_bracket_bearing}', '(cambio|reemplaz).*(rodamient|motor)', false, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'creaking', 'Cruje', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'clicking', 'Suena', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'knocking', 'Golpea', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'service', 'Pide revisión', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'play', 'Con juego', 1, '{headset}', '^headset: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'rough', 'Gira áspera', 1, '{headset}', '^headset: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'service', 'Pide mantención', 1, '{headset}', '^headset: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'replace', 'Para cambiar', 2, '{headset}', '(cambio|reemplaz).*(rodamient|direccion)', false, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'creaking', 'Cruje', 1, '{headset}', '^headset: ', true, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'clicking', 'Suena', 1, '{headset}', '^headset: ', true, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'knocking', 'Golpea', 1, '{headset}', '^headset: ', true, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'service', 'Pide revisión', 1, '{headset}', '^headset: ', true, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'play', 'Con juego', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'rough', 'Recorrido áspero', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'sticky', 'Se pega', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'service', 'Pide mantención', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'leaking', 'Con fuga', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'replace', 'Para cambiar', 2, '{fork}', null, false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'creaking', 'Cruje', 1, '{fork}', 'horquilla', false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'clicking', 'Suena', 1, '{fork}', 'horquilla', false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'knocking', 'Golpea', 1, '{fork}', 'horquilla', false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'service', 'Pide revisión', 1, '{fork}', 'horquilla', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'play', 'Con juego', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'rough', 'Recorrido áspero', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'sticky', 'Se pega', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'service', 'Pide mantención', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'leaking', 'Con fuga', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'replace', 'Para cambiar', 2, '{rear_shock}', null, false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'creaking', 'Cruje', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'clicking', 'Suena', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'knocking', 'Golpea', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'service', 'Pide revisión', 1, '{rear_shock}', 'amortiguador|shock', false, false)
  ), topic as (
    select distinct on (problem.q) problem.ord, problem.q, problem.place, problem.piece, problem.label, problem.field from problem
    union all
    select 23, 'shifting', 'drivetrain', 'shifting', 'Cambios', 'shifting_condition'
  ), fine(q, field, value, quiet) as (
    -- Su propio campo en «bien» y, de otro campo, lo que ya lo contesta: una rueda centrada no tiene
    -- los rayos sueltos, y si los cambios pasan bien no están desajustados.
    select topic.q, topic.field, 'ok', topic.q in ('spokes_loose', 'spokes_cut', 'rim', 'rear_derailleur_tune', 'front_derailleur_tune', 'shifter_tune', 'cable_drag') from topic
    union all
    values ('low_power', 'low_power', 'no', false), ('spongy_lever', 'spongy_lever', 'no', false), ('intermittent', 'intermittent', 'no', false),
      ('rubbing', 'rubbing', 'no', false), ('vibration', 'vibration', 'no', false), ('noise', 'noise', 'no', false),
      ('wheel_true', 'spoke_condition', 'ok', false), ('spokes_loose', 'rim_condition', 'ok', true), ('spokes_loose', 'spoke_condition', 'uneven', true),
      ('spokes_cut', 'spoke_condition', 'loose', true), ('spokes_cut', 'spoke_condition', 'uneven', true), ('rim', 'rim_condition', 'attention', true),
      ('rear_derailleur', 'rear_derailleur_condition', 'attention', true), ('front_derailleur', 'front_derailleur_condition', 'attention', true),
      ('shifter', 'shifter_condition', 'attention', true), ('shifter', 'shifter_condition', 'sticky', true),
      ('rear_derailleur_tune', 'shifting_condition', 'ok', true), ('front_derailleur_tune', 'shifting_condition', 'ok', true),
      ('shifter_tune', 'shifting_condition', 'ok', true), ('cable_drag', 'shifting_condition', 'ok', true)
  ), seat as (
    select s.key as system_key, s.value as data,
           case when s.key like 'front\_%' then 'front' when s.key like 'rear\_%' then 'rear' else 'none' end as side,
           case when s.key like '%\_brake' then 'brakes' when s.key like '%\_wheel' then 'wheels' else s.key end as place
      from jsonb_each(case when jsonb_typeof(p_sheet) = 'object' then p_sheet else '{}'::jsonb end) s
     where jsonb_typeof(s.value) = 'object'
  ), measured as (
    -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
    select seat.system_key, gauge.field,
           case when gauge.field <> 'rotor_thickness_mm' and raw.n <= 1 then raw.n * 100 else raw.n end as n
      from seat
      cross join (values ('pad_wear_percent'), ('rotor_thickness_mm'), ('chain_wear_percent')) gauge(field)
      cross join lateral (select case when seat.data ->> gauge.field ~ '^\d+(\.\d+)?$' then (seat.data ->> gauge.field)::numeric end as n) raw
     where raw.n is not null
  ), answer as (
    select seat.system_key, seat.side, seat.place, a.field, a.value, a.detail
      from seat
      cross join lateral (
        select f.key, f.value #>> '{}', null::text from jsonb_each(seat.data) f
         where jsonb_typeof(f.value) = 'string' and f.key not in ('overall_status', 'notes', 'chain_wear_band', 'chain_wear_percent', 'pad_wear_percent', 'rotor_thickness_mm')
        union all
        select sign.key, case when seat.data -> 'symptom_keys' ? sign.key then 'yes' else 'no' end, null
          from unnest(array['low_power', 'spongy_lever', 'intermittent', 'rubbing', 'vibration', 'noise']) sign(key)
         where jsonb_typeof(seat.data -> 'symptom_keys') = 'array' and seat.data -> 'symptom_keys' <> '[]'::jsonb
        union all
        select m.field, case m.field when 'pad_wear_percent' then case when m.n >= 75 then 'replace' when m.n >= 60 then 'worn' when m.n >= 50 then 'used' else 'ok' end
                 else case when m.n < 0.5 then null when m.n <= 1.55 then 'replace' when m.n <= 1.7 then 'used' else 'ok' end end,
               case m.field when 'pad_wear_percent' then round(m.n)::text || ' %' else replace(trim_scale(m.n)::text, '.', ',') || ' mm' end
          from measured m where m.system_key = seat.system_key and m.field <> 'chain_wear_percent'
        union all
        select 'chain_wear', case when chain.n >= 75 then 'replace' when chain.n >= 50 then 'worn' when chain.n is not null then 'ok'
                 else case seat.data ->> 'chain_wear_band' when 'over_75' then 'replace' when '50_to_75' then 'worn' when 'below_50' then 'ok' end end,
               coalesce(replace(round(chain.n / 100, 2)::text, '.', ','),
                 case seat.data ->> 'chain_wear_band' when 'over_75' then 'más de 0,75' when '50_to_75' then 'entre 0,50 y 0,75' when 'below_50' then 'menos de 0,50' end)
          from (select max(m.n) as n from measured m where m.system_key = seat.system_key and m.field = 'chain_wear_percent') chain) a(field, value, detail)
     where a.value is not null
  ), found as (
    select distinct on (topic.q, answer.system_key)
           topic.ord, topic.q, answer.system_key,
           case topic.piece when 'derailleur' then split_part(topic.q, '_', 1) else answer.side end as side, topic.piece,
           case when topic.label <> 'Pastillas' or not coalesce(p_rim, true) then topic.label when p_rim then 'Patines' else 'Pastillas o patines' end as label,
           case when p_rim and topic.label = 'Pastillas' then regexp_replace(problem.says, 'as$', 'os') else problem.says end as says,
           answer.detail, coalesce(problem.level, 0) as level, coalesce(problem.slots, '{}')::text[] as slots, problem.work,
           coalesce(problem.tuned, false) as tuned, coalesce(problem.passes, false) as passes, coalesce(fine.quiet, false) as quiet
      from answer
      join topic on topic.place = answer.place
      left join problem on problem.q = topic.q and problem.field = answer.field and problem.value = answer.value
      left join fine on fine.q = topic.q and fine.field = answer.field and fine.value = answer.value
     where problem.q is not null or fine.q is not null
     order by topic.q, answer.system_key, problem.level desc nulls last, fine.quiet
  )
  select found.* from found
  union all
  -- Vale hasta la próxima hoja que mire el sistema. Lo que ya explican los problemas no es un «bien».
  select 99, 'mark', seat.system_key, seat.side, 'mark', case when seat.wrote is null then 'Sin detalle' else 'Nota del taller' end,
         case when seat.wrote is null then case mark.level when 2 then 'Crítico' when 1 then 'En atención' end end, case when mark.level > 0 then seat.wrote end,
         mark.level, '{}'::text[],
         case seat.place when 'brakes' then '^brakes: |purg|sangr|rotor|piola|funda' when 'wheels' then '^(tires|tubes|truing|hubs|wheels): (?!.*(rotor|disco))' when 'cockpit' then '^(headset|cockpit): '
           when 'drivetrain' then '^(chain|sprockets|chainrings|shifting|cleaning|drivetrain): |transmision' when 'suspension' then '^suspension: |horquilla|amortiguador|shock'
           else '^' || seat.place || ': ' end, seat.place <> 'suspension', mark.level = 0 and mark.said > 0, true
    from (select seat.*, left(regexp_replace(public.bike_note_internal(seat.data ->> 'notes'), '\s+', ' ', 'g'), 160) as wrote from seat) seat
    cross join lateral (select case seat.data ->> 'overall_status' when 'critical' then 2 when 'attention' then 1 when 'ok' then 0 end as said) marked
    cross join lateral (select marked.said, case when marked.said > coalesce((select max(found.level) from found where found.system_key = seat.system_key), 0) then marked.said else 0 end as level) mark
   where marked.said is not null
$$;

create or replace function public.bike_condition_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, system_key text, status text, note text, job_id uuid, job_number text, seen_at timestamptz)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with jobs as materialized (select * from public.bike_jobs_internal(p_tenant_id, p_bike_ids)),
  findings as materialized (
    select jobs.bike_id, jobs.job_id, jobs.job_number, jobs.arrived_at, jobs.created_at, jobs.here, found.*
      from jobs
      cross join lateral public.bike_findings_internal(jobs.sheet, public.job_bike_has_rim_brakes_internal(p_tenant_id, jobs.bike_id, null, jobs.sheet)) found
     where jobs.sheet is not null
  ), last_seen as materialized (
    select distinct on (findings.bike_id, findings.system_key, findings.q) findings.*
      from findings
     order by findings.bike_id, findings.system_key, findings.q, findings.arrived_at desc, findings.created_at desc, findings.job_id desc
  ), work as materialized (
    select line.*, line.whole or line.says_both
             or sum(line.quantity) over (partition by line.bike_id, line.job_id, line.side, coalesce(line.slot_key, line.name)) > 1 as covers_both
      from (
        select jobs.bike_id, jobs.job_id, jobs.job_number, jobs.arrived_at, jobs.created_at, jobs.done_at, i.quantity,
               kind.is_service, kind.whole or kind.is_service and said.name ~ '^mantencion (full|semi|basica)' as whole, fitted.slot_key, coalesce(kind.part, '') || ': ' || said.name as name,
               -- El lado de la línea, el que se contestó en «Configurar» o el que dice su nombre.
               (select s.key from (values (1, i.location_key), (2, asked.wheel), (3, case when jsonb_array_length(asked.derailleurs) = 1 then asked.derailleurs ->> 0 end),
                                          (4, case when said.name ~ '\mtraser' then 'rear' when said.name ~ '\mdelanter' then 'front' end)) s(n, key)
                 where s.key in ('front', 'rear') order by s.n limit 1) as side,
               coalesce(asked.wheel = 'both', false) or jsonb_array_length(asked.derailleurs) > 1 or said.name ~ 'frenos ?(/|y) ?cambios|mantencion.*transmision' as says_both
          from jobs
          join public.mechanic_job_items i
            on i.job_id = jobs.job_id and i.tenant_id = p_tenant_id and i.job_bike_id is not distinct from jobs.job_bike_id
          cross join lateral (select translate(lower(coalesce(i.product_name, '')), 'áéíóúüñ', 'aeiouun') as name) said
          cross join lateral (select i.service_configuration_data ->> 'which_wheel' as wheel,
                                     case when jsonb_typeof(i.service_configuration_data -> 'derailleurs') = 'array' then i.service_configuration_data -> 'derailleurs' else '[]'::jsonb end as derailleurs) asked
          cross join lateral public.job_line_kind_internal(p_tenant_id, coalesce(i.service_product_id, i.product_id), i.item_type, i.system_key, i.product_name) kind
          left join lateral (
            select piece.slot_key
              from public.product_spec_bindings_internal_v1 b cross join lateral public.bike_part_of_family_internal(b.technical_family) piece
             where not kind.is_service and b.product_id = i.product_id and b.tenant_id = i.tenant_id limit 1) fitted on true
         where jobs.done and exists (select from last_seen where last_seen.bike_id = jobs.bike_id and last_seen.level > 0)
           and not public.job_part_left_pending_v1(p_tenant_id, jobs.job_id, jobs.job_bike_id, i.product_id)) line
  ), judged as materialized (
    select seen.bike_id, seen.system_key, seen.ord, seen.label, seen.says, seen.detail,
           case when fix.job_id is null then seen.level else 0 end as level,
           coalesce(fix.job_id, seen.job_id) as job_id, coalesce(fix.job_number, seen.job_number) as job_number,
           coalesce(fix.done_at, seen.arrived_at) as at
      from last_seen seen
      left join lateral (
        select work.job_id, work.job_number, work.done_at
          from work
         where work.bike_id = seen.bike_id
           and (work.job_id = seen.job_id or (work.arrived_at, work.created_at) > (seen.arrived_at, seen.created_at))
           and coalesce(work.slot_key = any (seen.slots) or work.name ~ seen.work and (work.is_service or seen.q = 'mark') or work.whole and seen.tuned, false)
           and case
                 -- Un cambio trasero es trasero sin que la línea diga el lado.
                 when seen.side = 'none' or seen.piece = 'derailleur' and work.slot_key is not null then true
                 -- Una mantención completa es de toda la bici, aunque la línea diga un lado.
                 when work.whole then true
                 when work.side is not null then work.side = seen.side
                 when work.covers_both or seen.q = 'mark' then true
                 -- Sin lado: vale si, por lo que se sabía al hacerlo, el otro lado no tenía nada.
                 else not exists (
                   select from findings other
                    where other.bike_id = seen.bike_id and other.piece = seen.piece and other.side <> seen.side and other.level > 0 and not other.passes
                      and (other.arrived_at, other.created_at) <= (work.arrived_at, work.created_at)
                      and not exists (
                        select from findings later
                         where later.bike_id = other.bike_id and later.system_key = other.system_key and later.q = other.q
                           and (later.arrived_at, later.created_at) > (other.arrived_at, other.created_at)
                           and (later.arrived_at, later.created_at) <= (work.arrived_at, work.created_at))) end
         order by work.arrived_at, work.created_at, work.job_id limit 1) fix on seen.level > 0
     where seen.here or not seen.passes
  ), notes as (
    select judged.bike_id, judged.system_key, judged.label, max(judged.level) as level, min(judged.ord) as ord,
           string_agg(concat_ws(', ', lower(judged.says), judged.detail), ', ' order by judged.level desc, judged.ord) as said
      from judged where judged.level > 0 group by 1, 2, 3
  ), worst as (
    -- Lo peor que sigue así o, si todo está bien, lo último que lo dice.
    select distinct on (judged.bike_id, judged.system_key) judged.*
      from judged
     order by judged.bike_id, judged.system_key, judged.level desc, judged.at desc, judged.job_id
  )
  select worst.bike_id, worst.system_key, case worst.level when 2 then 'critical' when 1 then 'attention' else 'ok' end,
         (select string_agg(notes.label || ': ' || notes.said, ' · ' order by notes.level desc, notes.ord)
            from notes where notes.bike_id = worst.bike_id and notes.system_key = worst.system_key),
         worst.job_id, worst.job_number, worst.at
    from worst
$$;

commit;
