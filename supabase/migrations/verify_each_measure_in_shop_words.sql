-- Ningún código de la ficha de una bici sale sin su nombre en español.
select 1 / (case when count(*) filter (where said is null or said ~ '[a-z]_[a-z0-9]|^(straight|tapered|road|bmx|coaster|campagnolo)') = 0 then 1 else 0 end) as con_nombre from (
  select public.fit_phrase_internal(t.k, x.v, '{}') as said from (values
    ('steererFit', '["straight_1","straight_1_1_8","straight_1_1_4","straight_1_5","tapered_1_1_8_1_5"]'::jsonb),
    ('rearDerailleurMount', '["Con uña / claw","Direct mount","Pata/postiza estándar"]'),
    ('shiftActuationFamily', '["shimano_sis_6_9","shimano_dynasys_10","shimano_dynasys_11_12","shimano_linkglide","shimano_road","sram_x_actuation","sram_axs_road","sram_t_type","microshift_advent","friction_universal"]'),
    ('frontBrakeCablePull', '["Tiro largo (V-brake / disco mecánico tiro largo)"]'), ('rearSpokeHead', '["J-Bend","Straight Pull"]'),
    ('rimBrakeFamily', '["v_brake","road_caliper_short_reach","road_caliper_long_reach","u_brake","rod_brake"]'),
    ('spindleInterface', '["isis","octalink","one_piece","bmx_19","square_jis"]'), ('bottomBracketFamily', '["bsa_threaded","mid","one_piece"]'),
    ('freehubType', '["bmx_driver","campagnolo","coaster_hub","shimano_hg"]')) t(k, vs) cross join lateral jsonb_array_elements(t.vs) x(v)) z;
select 1 / (case when public.fit_phrase_internal('steererFit', '"straight_1_1_8"', '{}') = 'Tubo recto de 1 1/8″' and public.fit_phrase_internal('rearCogCount', '8', '{}') = '8 piñones'
                   and public.fit_phrase_internal('rearBrakePadShape', '"B01S"', '{}') = 'B01S' then 1 else 0 end) as frases;
