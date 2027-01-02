select 1 / (case when public.fit_phrase_internal('{side}BrakeFluidType', '"aceite_mineral"', '{"Aceite Mineral":"aceite_mineral"}') = 'Aceite mineral'
                   and public.fit_phrase_internal('rearBrakeFluidType', '"aceite_mineral"', '{}') = 'Aceite mineral'
                   and public.fit_phrase_internal('{side}BrakeCablePull', '"Tiro largo (V-brake / disco mecánico tiro largo)"', '{}') = 'Tiro largo' then 1 else 0 end) as por_rueda;
