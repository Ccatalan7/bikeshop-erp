-- «Tee: 31,8 mm · straight 1 1 8»: lo que trae de fábrica una bici llega con su código, y a la mitad de los códigos les faltaba su nombre.
-- Los mismos nombres que ofrece la ficha de la bici al anotarlos (kBikeFitFacts).
begin;
set local lock_timeout = '4s';

do $words$
declare
  v_source text := pg_get_functiondef('public.fit_phrase_internal(text,jsonb,jsonb)'::regprocedure);
  v_old constant text := $old$  shown := case token when 'shimano_hg' then 'HG'$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'La frase no es la esperada'; end if;
  execute replace(v_source, v_old, $new$  shown := case regexp_replace(p_key, '^(front|rear)(?=[A-Z])', '')
    when 'steererFit' then case token when 'straight_1' then 'Tubo recto de 1″' when 'straight_1_1_8' then 'Tubo recto de 1 1/8″'
      when 'straight_1_1_4' then 'Tubo recto de 1 1/4″' when 'straight_1_5' then 'Tubo recto de 1,5″' when 'tapered_1_1_8_1_5' then 'Tubo cónico de 1 1/8 a 1,5″' end
    when 'BrakeFluidType' then case token when 'aceite_mineral' then 'Aceite mineral' end
    when 'DerailleurMount' then case token when 'Con uña / claw' then 'Con uña' when 'Direct mount' then 'Direct Mount' when 'Pata/postiza estándar' then 'A la postiza' end
    when 'shiftActuationFamily' then case token when 'shimano_sis_6_9' then 'Shimano de 6 a 9' when 'shimano_dynasys_10' then 'Shimano 10 de cerro'
      when 'shimano_dynasys_11_12' then 'Shimano 11 y 12 de cerro' when 'shimano_linkglide' then 'CUES y Linkglide' when 'shimano_road' then 'Shimano de ruta'
      when 'sram_x_actuation' then 'SRAM X-Actuation y Eagle' when 'sram_axs_road' then 'SRAM AXS de ruta' when 'sram_t_type' then 'SRAM T-Type'
      when 'microshift_advent' then 'microSHIFT Advent y Acolyte' when 'friction_universal' then 'Fricción' end
    when 'BrakeCablePull' then case when token like 'Tiro largo%' then 'Tiro largo' when token like 'Tiro corto%' then 'Tiro corto' end
    when 'BrakeCableHead' then case when token like 'Barril%' then 'Cabeza de barril' when token like 'Pera%' then 'Cabeza de pera' end
    when 'RimPadStudType' then case token when 'Espárrago roscado' then 'Espárrago con hilo' end
    when 'SpokeHead' then case token when 'J-Bend' then 'Con codo' when 'Straight Pull' then 'Recto' end
    when 'BrakeMount' then case token when 'International Standard' then 'IS' end
    when 'rimBrakeFamily' then case token when 'v_brake' then 'V-brake' when 'road_caliper_short_reach' then 'Herradura corta' when 'road_caliper_long_reach' then 'Herradura larga'
      when 'u_brake' then 'U-brake' when 'rod_brake' then 'Freno de varilla' end
    when 'spindleInterface' then case token when 'isis' then 'ISIS' when 'octalink' then 'Octalink' when 'one_piece' then 'Volante de una pieza'
      when 'bmx_19' then 'BMX de 19 mm' when 'bmx_22' then 'BMX de 22 mm' when 'bmx_24' then 'BMX de 24 mm' end
    when 'bottomBracketFamily' then case token when 'mid' then 'Caja Mid de BMX' when 'one_piece' then 'Caja americana' end
    when 'freehubType' then case token when 'bmx_driver' then 'Driver de BMX' when 'campagnolo' then 'Campagnolo' when 'coaster_hub' then 'Contrapedal' end
    when 'chainWidthFamily' then case when token in ('3/32', '1/8') then token || '″' end end;
  if shown is not null then return shown; end if;
  shown := case token when 'shimano_hg' then 'HG'$new$);
end $words$;

commit;
