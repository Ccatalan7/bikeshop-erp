-- «Lo que no puede faltar» juntaba piezas que no se reemplazan, y una tapaba la falta de la otra.
--
-- `stock_need_internal` dice qué productos sirven para lo mismo. Algunas familias quedaban en un solo grupo: la
-- maza para disco con la que no lleva disco, la herradura V-brake con la de tiro lateral, los cambios delanteros
-- de tres abrazaderas, el disco de 1,8 mm con el de 2,3. Con una de las dos en el estante la lista decía «hay» y
-- no pedía la que faltaba.
--
-- Se separa por lo que dice la ficha y, si no lo dice, por el nombre. Lo que calza igual sigue junto: marca y
-- proveedor no separan. En dos gamas va sólo el disco de 160, además del neumático 26 que ya lo estaba.
--
-- Además:
--   - «para apernar» en un cambio trasero es directo a la postiza. Se leía como «con pata», y la lista pedía el
--     que casi no se vende (docs/wiki/compatibilidad/paginas/palabras-del-taller.md);
--   - mazas y piñones guardados en la categoría madre no tenían grupo;
--   - lo que nunca se ha comprado por el ERP no tenía a quién pedirse. Ahora se propone al proveedor de su ficha;
--   - un producto que cambia de grupo se lleva su línea del carro y lo que se pidió de él.
--
-- Parte con la agrupación anterior: `company_settings.stock_need_groups` = before. Sin ese ajuste, la nueva.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Lo que no puede faltar».
-- Prueba: supabase/tests/each_part_by_what_it_fits.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231200000_each_part_by_what_it_fits.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. La agrupación anterior queda aparte, para volver a ella con el ajuste.
do $before$
declare
  v_live constant regprocedure := 'public.stock_need_internal(text, text, jsonb)';
begin
  if md5((select prosrc from pg_proc where oid = v_live)) <> '737d13781e885969af1f85df26a1a32d' then
    raise exception 'stock_need_internal cambió desde que se escribió esto: hay que releerla antes de reemplazarla';
  end if;
  execute replace(pg_get_functiondef(v_live), 'FUNCTION public.stock_need_internal(', 'FUNCTION public.stock_need_before_internal(');
end;
$before$;
revoke all on function public.stock_need_before_internal(text, text, jsonb) from public, anon, authenticated, service_role;

-- 2. Qué sirve para lo mismo.
create or replace function public.stock_need_internal(p_family text, p_name text, p_facts jsonb)
returns table(need_key text, label text, family text)
language plpgsql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
declare
  fam text := public.stock_need_fold_internal(p_family);
  n text := public.stock_need_fold_internal(p_name);
  f jsonb := coalesce(p_facts, '{}'::jsonb);
  m text[];
  v_size text;
  v_lo numeric;
  v_hi numeric;
  v_num numeric;
  v_max integer;
  v_side text;
  v_kind text;
begin
  -- `company_settings.stock_need_groups` = before: como se agrupaba hasta el 2026-12-29.
  if p_facts->>'groups' = 'before' then
    return query select g.need_key, g.label, g.family from public.stock_need_before_internal(p_family, p_name, p_facts) g;
    return;
  end if;

  -- Aro, para cámaras y neumáticos.
  if fam in ('camaras', 'camaras anti-pinchazo', 'neumaticos') then
    v_size := replace(replace(public.stock_need_fold_internal(split_part(f->>'wheel_size', '|', 1)), ' ', ''), 'c', '');
    if v_size !~ '^(12|14|16|18|20|24|26|27\.5|28|29|700)$' or v_size is null then
      m := regexp_match(n, '(?:^|[^0-9.])(12|14|16|18|20|24|26|27\.5|28|29|700)\s*c?\s*(?:x|-|\s|$)');
      v_size := m[1];
    end if;
    if v_size = '28' then v_size := '700'; end if;
    if v_size is null then return; end if;
  end if;

  if fam in ('camaras', 'camaras anti-pinchazo') then
    family := 'Cámaras';
    v_lo := (f->>'tube_min_mm')::numeric;
    v_hi := (f->>'tube_max_mm')::numeric;
    if v_lo is null then
      m := regexp_match(n, '(?:x|-)\s*(\d+(?:\.\d+)?)\s*(?:/|-|a)?\s*(\d+(?:\.\d+)?)?');
      v_lo := m[1]::numeric;
      v_hi := coalesce(m[2]::numeric, v_lo);
      if v_lo < 5 then v_lo := v_lo * 25.4; end if;
      if v_hi < 5 then v_hi := v_hi * 25.4; end if;
    end if;
    v_kind := case
      when f->>'valve_standard' ilike 'francesa%' then 'francesa'
      when f->>'valve_standard' ilike 'auto%' then 'auto'
      when n ~ 'franc|presta|v/?f\M|f/?v\M|\mfv\d' then 'francesa'
      else 'auto' end;
    if v_size = '700' then
      if v_hi <= 32 and v_lo < 27 then v_side := 'de ruta'; need_key := 'ruta';
      elsif coalesce(v_lo, 28) < 33 then v_side := 'urbana'; need_key := 'urbana';
      else v_side := 'ancha'; need_key := 'ancha'; end if;
    elsif v_size in ('26', '24', '20') then
      if v_hi <= 46 then v_side := 'delgada'; need_key := 'delgada';
      elsif v_lo >= 57 then v_side := 'ancha'; need_key := 'ancha'; end if;
    end if;
    label := concat_ws(' ', 'Cámara', v_size, v_side) || ', válvula ' || v_kind;
    need_key := concat_ws(':', 'camara', v_size, need_key, v_kind);
    return next; return;

  elsif fam = 'neumaticos' then
    family := 'Neumáticos';
    v_num := (f->>'tire_width_mm')::numeric;
    if v_num is null then
      m := regexp_match(n, 'x\s*(\d+(?:\.\d+)?)');
      v_num := m[1]::numeric;
      if v_num < 5 then v_num := v_num * 25.4; end if;
    end if;
    if v_size = '700' then
      if v_num <= 28.5 then v_side := 'de ruta'; need_key := 'ruta';
      elsif v_num > 42 then v_side := 'gravel'; need_key := 'gravel';
      else v_side := 'urbano'; need_key := 'urbano'; end if;
    elsif v_size = '26' then
      -- El 26 de cerro se tiene en dos gamas (dueño, 2026-12-16): una barata
      -- «para el que busca solamente salir del apuro» y la que más se vende.
      -- Sin precio a la vista, la que más se vende.
      if v_num < 48.2 then v_side := 'urbano'; need_key := 'urbano';
      elsif (f->>'price')::numeric < 13000 then v_side := 'MTB económico'; need_key := 'mtb:economico';
      else v_side := 'MTB'; need_key := 'mtb'; end if;
    elsif v_size in ('27.5', '29') then v_side := 'MTB'; need_key := 'mtb';
    end if;
    -- «24 × 1 3/8» es otro diámetro que «24 × 2.10»: no entra en la misma llanta.
    if v_size in ('16', '20', '24', '26') and n ~ 'x ?1[- .]?3/8' then v_side := '× 1 3/8'; need_key := 'delgado'; end if;
    label := concat_ws(' ', 'Neumático', v_size, v_side);
    need_key := concat_ws(':', 'neumatico', v_size, need_key);
    return next; return;

  elsif fam = 'cadenas' then
    family := 'Transmisión';
    select max(x::integer), min(x::integer) into v_max, v_num
      from regexp_split_to_table(f->>'chain_speeds', '\|') x where x ~ '^\d+$';
    if v_max is null then
      m := regexp_match(n, '(\d{1,2})\s*(?:velocidades|veloc|vel|v|speed|s)\M');
      v_max := m[1]::integer;
      v_num := v_max;
    end if;
    if v_max is null and (f->>'chain_width_family' ilike '1/8%' or n ~ '1/2 ?x ?1/8') then v_max := 1; v_num := 1; end if;
    if v_max is null then return; end if;
    if v_num = 1 then label := 'Cadena de 1 v'; need_key := 'cadena:1';
    elsif v_max <= 8 then label := 'Cadena de 6 a 8 v'; need_key := 'cadena:6-8';
    elsif f->>'chain_profile_family' ilike '%t-type%' or n ~ 't-type|flattop' then
      label := 'Cadena de ' || v_max || ' v T-Type'; need_key := 'cadena:' || v_max || ':t-type';
    else label := 'Cadena de ' || v_max || ' v'; need_key := 'cadena:' || v_max; end if;
    return next; return;

  elsif fam = 'missinglink' then
    family := 'Transmisión';
    m := regexp_match(n, '(?:6[-/ ]7[-/ ])?(8)\M|(\d{1,2})\s*(?:velocidades|veloc|vel|v|speed|s)\M');
    v_max := coalesce(m[2], m[1])::integer;
    if v_max is null then return; end if;
    if v_max <= 8 then label := 'Missinglink de 6 a 8 v'; need_key := 'missinglink:6-8';
    else label := 'Missinglink de ' || v_max || ' v'; need_key := 'missinglink:' || v_max; end if;
    return next; return;

  elsif fam in ('pinones', 'freewheel') then
    family := 'Transmisión';
    v_max := (f->>'sprocket_count')::numeric::integer;
    v_num := (f->>'largest_cog_teeth')::numeric;
    if v_max is null then
      m := regexp_match(n, '(\d)\s*(?:velocidades|veloc|vel|v|speed|s)\M');
      v_max := m[1]::integer;
    end if;
    if v_num is null then
      m := regexp_match(n, '\d{2}\s*(?:-|/|x)\s*(\d{2})\s*t?');
      v_num := m[1]::numeric;
    end if;
    if v_max is null then return; end if;
    if v_max = 1 then label := 'Piñón de 1 v'; need_key := 'pinon:1';
    elsif v_num >= 32 then label := 'Piñón de hilo de ' || v_max || ' v, grande'; need_key := 'pinon:' || v_max || ':grande';
    else label := 'Piñón de hilo de ' || v_max || ' v'; need_key := 'pinon:' || v_max; end if;
    return next; return;

  elsif fam = 'cassette' then
    family := 'Transmisión';
    v_max := (f->>'sprocket_count')::numeric::integer;
    if v_max is null then
      m := regexp_match(n, '(\d{1,2})\s*(?:velocidades|veloc|vel|v|speed|s)\M');
      v_max := m[1]::integer;
    end if;
    if v_max is null then return; end if;
    -- Un piñón suelto para agrandar el cassette no es un cassette.
    if n ~ '\mcoronas?\M|one ?up' then return; end if;
    label := 'Cassette de ' || v_max || ' v'; need_key := 'cassette:' || v_max;
    v_num := (f->>'largest_cog_teeth')::numeric;
    if v_num is null then
      m := regexp_match(n, '\d{2}\s*(?:-|/|x)\s*(\d{2})\s*t?\M');
      v_num := m[1]::numeric;
    end if;
    -- Cada núcleo recibe el suyo: un Micro Spline no entra en uno corriente.
    v_kind := case when n ~ 't-type' then 'T-Type'
                   when f->>'cassette_spline_standard' ilike '%micro spline%' or n ~ 'micro ?spline' then 'Micro Spline'
                   when f->>'cassette_spline_standard' ilike 'sram xd%' or n ~ '\mxdr?\M' then 'XD'
                   when f->>'cassette_spline_standard' ilike '%spline l2%' then 'de ruta' end;
    if v_kind is not null then
      label := label || ' ' || v_kind; need_key := need_key || ':' || replace(public.stock_need_fold_internal(v_kind), ' ', '-');
    -- Un cambio de 8, 9 o 10 v llega a 34 o 36 dientes.
    elsif v_max between 8 and 10 and v_num >= 40 then
      label := label || ', grande'; need_key := need_key || ':grande';
    end if;
    return next; return;

  elsif fam = 'desviador trasero' then
    family := 'Cambios';
    v_kind := case
      when n ~ '\m12\s?s|12v|12 v|m7100|m6100|m8100' then '12'
      when n ~ '1[01]\s?v|1[01]\s?s\M|m5100|m5120|u6000' then '10-11'
      when n ~ '\m9\s?v|9-speed|\m9\s?s\M|mx ?9|m2000|r3000|m370|m3000' then '9'
      when n ~ '7/8|7-8|7 y 8|\m8\s?v|\m8\s?vel|m310|mx ?8|m230|6/7/8|m360' then '8'
      else '6-7' end;
    if f->>'shift_actuation_family' ilike '%cues%' or n ~ '\mcues\M' then
      label := 'Cambio trasero CUES'; need_key := 'cambio:cues';
    elsif v_kind = '9' and n ~ '\m(sora|claris|tiagra)\M|\mr[2-9]000\M|-r[2-9]000\M' then
      label := 'Cambio trasero de 9 v, ruta'; need_key := 'cambio:9:ruta';
    elsif v_kind = '6-7' then
      -- «Para apernar» va directo a la postiza; el que trae su uña es «con pata» (docs/wiki/compatibilidad,
      -- palabras-del-taller). Manda la ficha.
      if f->>'rear_derailleur_mount_type' ilike 'con u%'
         or (f->>'rear_derailleur_mount_type' is null and n ~ 'riveted|c/ ?pata|con pata(?! (larga|media|corta))') then
        label := 'Cambio trasero de 6 y 7 v, con pata'; need_key := 'cambio:6-7:pata';
      else
        label := 'Cambio trasero de 6 y 7 v, directo'; need_key := 'cambio:6-7:directo';
      end if;
    else
      label := 'Cambio trasero de ' || case v_kind when '10-11' then '10 y 11' else v_kind end || ' v';
      need_key := 'cambio:' || v_kind;
    end if;
    return next; return;

  elsif fam = 'desviadores delanteros' then
    family := 'Cambios';
    -- La abrazadera es la del tubo del asiento. El que trae reducción sirve para las medidas que dice.
    v_size := coalesce(f->>'front_derailleur_tube_mm', (select string_agg(x[1], '|') from regexp_matches(n, '(28\.6|31\.8|34\.9)', 'g') x));
    if v_size is null then return; end if;
    if n ~ '\m(claris|sora|tiagra|ruta|105|ultegra)\M' then
      label := 'Cambio delantero de ruta'; need_key := 'cambio-delantero:ruta';
    else
      v_size := case when v_size ~ '31\.8' then '31.8' when v_size ~ '34\.9' then '34.9' else '28.6' end;
      label := 'Cambio delantero de ' || replace(v_size, '.', ',') || ' mm'; need_key := 'cambio-delantero:' || v_size;
      -- El cable llega por arriba o por abajo. El de tiro doble sirve para los dos.
      if f->>'front_derailleur_cable_pull' ilike '%abajo%'
         or (f->>'front_derailleur_cable_pull' is null and n ~ 'abajo|down ?pull' and n !~ 'arriba|dual|doble') then
        label := label || ', tiro abajo'; need_key := need_key || ':abajo';
      end if;
    end if;
    return next; return;

  elsif fam = 'shifters' then
    family := 'Cambios';
    v_max := (f->>'shifter_indexed_positions')::numeric::integer;
    v_side := coalesce(f->>'shifter_position', case when n ~ 'izquierd' then 'izquierdo' when n ~ 'derech' then 'derecho' end);
    if v_max is null then
      m := regexp_match(n, '(\d{1,2})\s*(?:velocidades|veloc|vel|v|speed|s)\M');
      v_max := m[1]::integer;
    end if;
    if v_max is null and coalesce(v_side, '') not ilike 'izq%' then return; end if;
    if v_side ilike 'izq%' or v_max <= 3 then label := 'Manilla de cambio izquierda'; need_key := 'manilla-cambio:izquierda';
    elsif f->>'shift_actuation_family' ilike '%cues%' or n ~ '\mcues\M' then
      label := 'Manilla de cambio de ' || v_max || ' v CUES'; need_key := 'manilla-cambio:' || v_max || ':cues';
    elsif f->>'shifter_control_style' ilike 'integrado%' or n ~ '\mruta\M' then
      label := 'Manilla de cambio y freno de ruta, ' || v_max || ' v'; need_key := 'manilla-cambio:' || v_max || ':ruta';
    -- Una mitad de un juego sigue siendo de un lado: manda la ficha.
    elsif v_side ilike 'par%' or (n ~ '\mset\M|\mpar\M|3x' and coalesce(f->>'shifter_position', '') not ilike 'der%') then label := 'Manillas de cambio, par de ' || v_max || ' v'; need_key := 'manilla-cambio:par:' || v_max;
    else label := 'Manilla de cambio de ' || v_max || ' v'; need_key := 'manilla-cambio:' || v_max; end if;
    return next; return;

  elsif fam in ('pastillas', 'gomas v-brake') then
    family := 'Frenos';
    if f->>'braking_surface' ilike 'llanta%' or n ~ 'patin|goma|zapata|v-?brake' then
      if n ~ 'electrico' then return; end if;
      -- El fuelle de la piola no frena.
      if f->>'control_part_kind' ilike 'fuelle%' or n ~ 'gom(a|ita) (para|de) (cable|piola|freno v)' then return; end if;
      if f->>'rim_pad_stud_type' ilike 'poste liso%' or n ~ '\mvastago\M' then
        label := 'Patines de freno de poste liso'; need_key := 'patines:poste-liso';
      elsif n ~ 'ruta|road|caliper' or f->>'rim_pad_stud_type' ilike 'perno de ruta%' then label := 'Patines de freno de ruta'; need_key := 'patines:ruta';
      else label := 'Patines de freno V-brake'; need_key := 'patines:v-brake'; end if;
    elsif n ~ '(ds|ms|mj)-?0?1\s?[sb]?\M|b0?1s' or coalesce(f->>'pad_shape_code', '') ~* '^\s*b0?1s?\M' then
      label := 'Pastillas de disco B01'; need_key := 'pastillas:b01';
    elsif n ~ 'bb5' or coalesce(f->>'pad_shape_code', '') ~* '^\s*avid bb5\M' then
      label := 'Pastillas de disco BB5'; need_key := 'pastillas:bb5';
    elsif btrim(regexp_replace(coalesce(f->>'pad_shape_code', ''), '\s*\(.*$', '')) <> '' then
      v_kind := btrim(regexp_replace(f->>'pad_shape_code', '\s*\(.*$', ''));
      label := 'Pastillas de disco ' || v_kind;
      need_key := 'pastillas:' || btrim(regexp_replace(public.stock_need_fold_internal(v_kind), '[^a-z0-9]+', '-', 'g'), '-');
    elsif n ~ 'zoom|db-?280' then label := 'Pastillas de disco Zoom'; need_key := 'pastillas:zoom';
    elsif n ~ '\mds-?\d{2}' then
      m := regexp_match(n, '\mds-?(\d{2})');
      label := 'Pastillas de disco DS' || m[1]; need_key := 'pastillas:ds' || m[1];
    elsif n ~ '\mm[sj]-?\d{2}[a-z]?' then
      m := regexp_match(n, '\mm[sj]-?(\d{2}[a-z]?)');
      label := 'Pastillas de disco MS-' || upper(m[1]); need_key := 'pastillas:ms' || m[1];
    else return; end if;
    return next; return;

  elsif fam = 'rotores' then
    family := 'Frenos';
    v_max := (f->>'rotor_diameter_mm_value')::numeric::integer;
    if v_max is null then
      m := regexp_match(n, '(140|160|180|203)');
      v_max := m[1]::integer;
    end if;
    if v_max is null then return; end if;
    if f->>'rotor_mount_type' ilike 'center%' then label := 'Disco de ' || v_max || ' mm centerlock'; need_key := 'disco:' || v_max || ':centerlock';
    -- Un cáliper corriente abre para un disco de 1,8 mm: uno de 2,3 roza.
    elsif coalesce((f->>'rotor_nominal_thickness_mm')::numeric > 2.05, n ~ '\m2\.3 ?mm') then
      label := 'Disco de ' || v_max || ' mm, grosor 2,3'; need_key := 'disco:' || v_max || ':2.3';
    else label := 'Disco de ' || v_max || ' mm'; need_key := 'disco:' || v_max;
      -- El de 160 se vende en dos gamas todos los meses. Los demás, no.
      -- Sin precio a la vista, la que más se vende.
      if v_max = 160 and (f->>'price')::numeric >= 14000 then label := label || ', gama media'; need_key := need_key || ':media';
      elsif v_max = 160 then label := label || ', económico'; end if;
    end if;
    return next; return;

  elsif fam = 'calipers' then
    family := 'Frenos';
    v_side := case when f->>'brake_position' ilike 'delant%' or n ~ 'delanter' then 'delantero'
                   when f->>'brake_position' ilike 'traser%' or n ~ 'traser' then 'trasero' end;
    if v_side is null or not (f->>'brake_actuation' ilike 'mec%' or n ~ 'mecanic') then return; end if;
    label := 'Caliper mecánico ' || v_side; need_key := 'caliper:' || v_side;
    return next; return;

  elsif fam = 'frenos hidraulicos completos' then
    family := 'Frenos';
    v_side := case when n ~ 'delanter' then 'delantero' when n ~ 'traser' then 'trasero' end;
    if v_side is null then return; end if;
    label := 'Freno hidráulico ' || v_side; need_key := 'freno-hidraulico:' || v_side;
    return next; return;

  elsif fam = 'herraduras' then
    family := 'Frenos'; label := 'Herraduras V-brake'; need_key := 'herraduras';
    if n ~ '\mresorte|\mgom(a|ita)s?\M|\mcodos?\M|noodle' then return; end if;
    -- V-brake va en los pernos del cuadro y pide manilla de tiro largo; la de tiro lateral, en un perno
    -- al centro y con tiro corto.
    if f->>'rim_brake_family' ilike 'u-brake%' or (f->>'rim_brake_family' is null and n ~ 'u-?brake') then
      label := 'Freno U-brake'; need_key := 'herraduras:u-brake';
    elsif f->>'rim_brake_family' ilike 'herradura%'
       or (f->>'rim_brake_family' is null and n !~ 'v-?brake' and n ~ 'lateral|pista|\mruta\M|caliper') then
      label := 'Herraduras de tiro lateral'; need_key := 'herraduras:lateral';
    end if;
    return next; return;

  elsif fam = 'manillas' then
    family := 'Frenos'; label := 'Manillas de freno'; need_key := 'manillas-freno';
    if f->>'lever_cable_pull' ilike 'tiro corto%' or (f->>'lever_cable_pull' is null and n ~ '\m(ruta|cantilever)\M') then
      label := 'Manillas de freno de ruta'; need_key := 'manillas-freno:corto';
    end if;
    return next; return;

  elsif fam = 'liquido frenos' then
    family := 'Insumos';
    if n ~ 'mineral' then label := 'Aceite mineral de freno'; need_key := 'liquido:mineral';
    elsif n ~ '\mdot\M' then label := 'Líquido de freno DOT'; need_key := 'liquido:dot';
    else return; end if;
    return next; return;

  elsif fam = 'ejes' then
    family := 'Ruedas';
    if n ~ 'pasante|sellado|motor' then return; end if;
    v_side := case when f->>'wheel_position' ilike 'delant%' or n ~ 'delanter' then 'delantero' else 'trasero' end;
    if coalesce((f->>'axle_hollow')::boolean, false) or n ~ 'perforado|bloqueo|quick' then
      label := 'Eje ' || v_side || ' perforado'; need_key := 'eje:' || v_side || ':perforado';
    else label := 'Eje ' || v_side || ' macizo'; need_key := 'eje:' || v_side || ':macizo'; end if;
    if v_side = 'delantero' and need_key ~ 'macizo' and (f->>'axle_diameter_thread' ilike '5/16%' or n ~ '5/16') then
      label := label || ' de 5/16'; need_key := need_key || ':5-16';
    end if;
    return next; return;

  elsif fam in ('maza', 'mazas') then
    family := 'Ruedas';
    v_side := case when f->>'hub_package_position' ilike 'juego%' then null
                   when f->>'hub_package_position' ilike 'delant%' or n ~ 'delanter' then 'delantera'
                   when f->>'hub_package_position' ilike 'traser%' or n ~ 'traser' then 'trasera' end;
    v_max := (f->>'spoke_hole_count')::numeric::integer;
    if v_max is null then
      m := regexp_match(n, '(?:^|[^0-9])(20|24|28|32|36) ?(?:h|hoyos|agujeros|rayos)\M');
      v_max := m[1]::integer;
    end if;
    if v_side is null or v_max is null then return; end if;
    if v_side = 'trasera' then
      v_kind := case when f->>'hub_drive_receiver_kind' ilike 'driver%' then 'BMX'
                     when f->>'hub_drive_receiver_kind' ilike '%fijo%' then 'de piñón fijo'
                     when f->>'hub_drive_receiver_kind' ilike 'rosca%'
                       or (f->>'hub_drive_receiver_kind' is null and n ~ '\mhilo\M|rosca|freewheel') then 'de hilo'
                     when f->>'hub_drive_receiver_kind' ilike 'n%cleo%'
                       or (f->>'hub_drive_receiver_kind' is null and n ~ '\mhg\M|cassette|micro ?spline|\mxd\M|\m8v\M') then
                       case when f->>'cassette_spline_standard' ilike '%micro spline%' or n ~ 'micro ?spline' then 'Micro Spline'
                            when f->>'cassette_spline_standard' ilike 'sram xd%' or n ~ '\mxdr?\M' then 'XD'
                            else 'de cassette' end end;
      if v_kind is null then return; end if;
    end if;
    -- El disco va en la pestaña de la maza: la que no la trae no sirve. Y la de eje pasante no entra en un
    -- cuadro de cierre rápido.
    if f->>'hub_axle_mount_kind' ilike 'eje pasante%' or n ~ 'boost|pasante' then
      v_size := concat_ws(' × ', coalesce(f->>'hub_axle_diameter_mm', case when v_side = 'trasera' then '12' else '15' end),
                          coalesce(f->>'hub_old_mm', case when n ~ 'boost' then case when v_side = 'trasera' then '148' else '110' end end));
    elsif f->>'rotor_mount_type' ilike 'center%' then v_size := 'para disco centerlock';
    elsif coalesce((f->>'hub_rotor_mount_present')::boolean, n ~ '\mdis[ck]') then v_size := 'para disco';
    else v_size := 'sin disco'; end if;
    label := concat_ws(' ', 'Maza', v_side, v_kind, v_size) || ', ' || v_max || ' hoyos';
    need_key := concat_ws(':', 'maza', v_side,
      nullif(replace(replace(public.stock_need_fold_internal(v_kind), 'de ', ''), ' ', '-'), ''), v_max,
      nullif(case v_size when 'sin disco' then '' when 'para disco' then 'disco' when 'para disco centerlock' then 'centerlock'
                         else replace(v_size, ' × ', 'x') end, ''));
    return next; return;

  elsif fam in ('motor', 'motores') then
    family := 'Motor y dirección';
    if f->>'spindle_interface' ilike 'cuadra%' or n ~ '(68|73)\s*[x/]\s*1[0-3]\d|cuadrad' then
      v_num := (f->>'spindle_length_mm')::numeric;
      if v_num is null then
        m := regexp_match(n, '(1[0-3]\d(?:\.\d)?)\s*(?:mm|m)?');
        v_num := m[1]::numeric;
      end if;
      if v_num is null then return; end if;
      v_max := case when v_num < 105 then 103 when v_num < 109 then 107 when v_num < 112 then 110 when v_num < 116 then 113 when v_num < 120.5 then 118
                    when v_num < 123.6 then 122 when v_num < 126.5 then 125 else 127 end;
      v_lo := coalesce((f->>'bb_shell_width_mm')::numeric, case when n ~ '73' then 73 else 68 end);
      label := 'Motor cuadrado ' || v_lo || ' × ' || v_max || ' mm'; need_key := 'motor:' || v_lo || ':' || v_max;
    elsif n ~ 'integrado|hollowtech|bsa for|22/24'
       or (f->>'bb_construction' ilike 'integrado%' and f->>'bb_shell_standard' ilike 'bsa%'
           and f->>'spindle_interface_accepted' ilike '%24mm%') then label := 'Motor integrado'; need_key := 'motor:integrado';
    else return; end if;
    return next; return;

  elsif fam = 'juego de direccion' then
    family := 'Motor y dirección';
    if n ~ 'semi' or f->>'headset_standard' ilike 'semi%' then
      label := 'Juego de dirección semi integrado'; need_key := 'direccion:semi';
      -- La taza de abajo es la del cuadro: 44 para una horquilla recta, 56 o 50 para una cónica.
      v_kind := concat_ws(' ', f->>'headset_lower_shis', case when f->>'headset_lower_shis' is null then n end);
      if v_kind ~* 'zs56|56 ?mm|/56' then label := label || ' 44/56'; need_key := need_key || ':56';
      elsif v_kind ~* 'ec49|zs49|50\.6' then label := label || ' 44/50'; need_key := need_key || ':50';
      elsif f->>'steerer_fit' ilike 'tapered%' or v_kind ~* '44/40|conic|tapered' then label := label || ' 44, cónico'; need_key := need_key || ':conico'; end if;
    elsif f->>'headset_standard' ilike 'integrado%' then
      label := 'Juego de dirección integrado'; need_key := 'direccion:integrado';
    elsif n ~ 'a-?head|extern' or f->>'headset_standard' ilike 'externo%' then
      label := 'Juego de dirección externo'; need_key := 'direccion:externo';
      if f->>'steerer_fit' ilike '1" (%' or (f->>'steerer_fit' is null and n ~ '^direccion 25\.4') then
        label := label || ' de 1 pulgada'; need_key := need_key || ':1'; end if;
    elsif n ~ 'hilo|rosca|1 pulgada' then label := 'Juego de dirección con hilo'; need_key := 'direccion:hilo';
    else return; end if;
    return next; return;

  elsif fam in ('volante', 'volantes') then
    family := 'Motor y dirección';
    v_max := coalesce((f->>'included_chainring_count')::numeric::integer,
      case when n ~ '(22|24|28).{0,6}(32|34|38).{0,6}(42|48)|(42|48).{0,6}(32|34|38).{0,6}(22|24|28)|ty301|ty501' then 3
           when n ~ '\m\d{2} ?t? ?[/x] ?\d{2}t?\M' then 2
           when n ~ 'fixi|\m1v\M|monoplato' then 1 end);
    if v_max is null or f->>'crankset_construction' ilike 'una pieza%' then return; end if;
    -- El de eje incorporado lleva motor integrado; el otro, uno de eje cuadrado.
    if f->>'crankset_construction' ilike 'dos piezas%' or f->>'spindle_interface' ilike 'hollowtech%' then
      label := 'Volante integrado'; need_key := 'volante:integrado';
    else label := 'Volante de ' || v_max || case when v_max = 1 then ' plato' else ' platos' end; need_key := 'volante:' || v_max; end if;
    return next; return;

  elsif fam = 'biela izquierda' then
    family := 'Motor y dirección'; label := 'Biela izquierda'; need_key := 'biela-izquierda';
    if f->>'crank_arm_system_construction' ilike 'dos piezas%' or n ~ 'integrad' then
      label := 'Biela izquierda para eje integrado'; need_key := 'biela-izquierda:integrada';
    end if;
    return next; return;

  elsif fam in ('fundas y piolas', 'cambios', 'frenos') then
    family := 'Insumos';
    if n ~ 'hebilla|guia' then return; end if;
    if f->>'control_part_kind' ~* '^(tope|capuch)' or n ~ '(tope|terminal)e?s? (de )?(la )?funda|capuchon' then
      label := 'Tope de funda'; need_key := 'tope-funda'; return next; return;
    end if;
    if n ~ 'terminal|tope(?! barril)|punta' and n !~ 'cable (cambio|freno|delanter)' then label := 'Terminal de piola'; need_key := 'terminal-piola';
    elsif n ~ 'funda' then
      if n ~ 'cambio|4 ?mm' then label := 'Funda de cambio'; need_key := 'funda:cambio';
      else label := 'Funda de freno'; need_key := 'funda:freno'; end if;
    elsif n ~ 'piola|cable' then
      if n ~ 'cambio' then label := 'Piola de cambio'; need_key := 'piola:cambio';
      elsif n ~ 'ruta|ruter|pera' then label := 'Piola de freno de ruta'; need_key := 'piola:freno-ruta';
      else label := 'Piola de freno'; need_key := 'piola:freno'; end if;
    else return; end if;
    return next; return;

  elsif fam = 'terminales y topes' then
    family := 'Insumos'; label := 'Terminal de piola'; need_key := 'terminal-piola';
    -- La punta de la piola y el tope donde entra la funda son dos cosas.
    if f->>'control_part_kind' ~* '^(tope|capuch)'
       or (f->>'control_part_kind' is null and n ~ '(tope|terminal)e?s? (de )?(la )?funda|capuchon') then
      label := 'Tope de funda'; need_key := 'tope-funda';
    end if;
    return next; return;

  elsif fam = 'parches' then
    family := 'Insumos'; label := 'Parche'; need_key := 'parche';
    return next; return;

  elsif fam = 'pegamento parches' then
    family := 'Insumos'; label := 'Pegamento de parche'; need_key := 'pegamento-parche';
    return next; return;

  elsif fam = 'liquido tubeless' then
    family := 'Insumos'; label := 'Líquido tubeless'; need_key := 'liquido:tubeless';
    return next; return;

  elsif fam = 'valvula tubeless' then
    family := 'Insumos'; label := 'Válvula tubeless'; need_key := 'valvula-tubeless';
    if f->>'valve_part_kind' ilike 'ob%s' or n ~ '\mobus\M|nucleo de valvula' then
      label := 'Obús de válvula'; need_key := 'obus-valvula';
    end if;
    return next; return;

  elsif n ~ 'adaptador' and n ~ 'valvula' and n !~ 'scooter|electric' then
    family := 'Accesorios'; label := 'Adaptador de válvula'; need_key := 'adaptador-valvula';
    return next; return;

  elsif fam = 'luces' then
    family := 'Accesorios';
    if f->>'light_position' ilike 'traser%' or n ~ 'traser' then label := 'Luz trasera'; need_key := 'luz:trasera';
    elsif f->>'light_position' ilike 'delant%' or n ~ 'delanter|lumen|\d+lm' then label := 'Luz delantera'; need_key := 'luz:delantera';
    else return; end if;
    return next; return;

  elsif fam = 'pedales' then
    family := 'Accesorios';
    if f->>'pedal_type' ilike 'autom%' then return; end if;
    if f->>'pedal_thread_standard' ilike '1/2%' or (f->>'pedal_thread_standard' is null and n ~ '\m1/2\M') then
      label := 'Pedales de 1/2 pulgada'; need_key := 'pedales:1-2';
    elsif f->>'body_material' ilike 'alum%' or n ~ 'alumin|cnc' then label := 'Pedales de aluminio'; need_key := 'pedales:aluminio';
    else label := 'Pedales de plástico'; need_key := 'pedales:plastico'; end if;
    return next; return;

  elsif fam = 'punos' then
    family := 'Accesorios'; label := 'Puños'; need_key := 'punos';
    if f->>'intended_rider' ilike 'ni%o' or n ~ '\mnin[oa]s?\M' then label := 'Puños de niño'; need_key := 'punos:nino'; end if;
    return next; return;

  elsif fam = 'collerin' then
    family := 'Accesorios';
    m := regexp_match(n, '(28\.6|31\.8|34\.9)');
    if m is null then return; end if;
    label := 'Collerín de ' || m[1] || ' mm'; need_key := 'collerin:' || m[1];
    return next; return;

  elsif fam in ('asiento', 'asientos') and n ~ 'sillin|asiento' and n !~ 'funda|cubre|poste|tija|adaptador|tubo de asiento' then
    family := 'Accesorios'; label := 'Asiento'; need_key := 'sillin';
    if f->>'saddle_intended_use' ilike 'ni%o' or n ~ '\mnin[oa]s?\M|\mkids?\M' then label := 'Asiento de niño'; need_key := 'sillin:nino'; end if;
    return next; return;

  elsif fam = 'lubricantes' then
    -- Un limpiador o el aceite de una horquilla no lubrican la cadena.
    if f->>'chemical_kind' ~* '^(limpiador|desengras|otro|silicona)' or n ~ 'limpiador|desengras|horquilla|lower legs' then return; end if;
    family := 'Accesorios'; label := 'Lubricante de cadena'; need_key := 'lubricante';
    return next; return;

  elsif fam = 'bombines' then
    family := 'Accesorios'; label := 'Bombín de mano'; need_key := 'bombin';
    if f->>'pump_kind' ilike 'bomba de susp%' or (f->>'pump_kind' is null and n ~ 'shock|suspension') then
      label := 'Bombín de suspensión'; need_key := 'bombin:suspension';
    elsif f->>'pump_kind' ilike 'de pie%' or (f->>'pump_kind' is null and n ~ '\m(pie|piso)\M') then
      label := 'Bombín de pie'; need_key := 'bombin:pie';
    end if;
    return next; return;

  elsif fam = 'candados' then
    family := 'Accesorios'; label := 'Candado de cable'; need_key := 'candado';
    if f->>'lock_kind' ~* 'u-lock|kit u' or (f->>'lock_kind' is null and n ~ '\mu-?lock\M') then
      label := 'Candado en U'; need_key := 'candado:u';
    end if;
    return next; return;

  elsif n ~ 'pata (de apoyo|soporte)' then
    family := 'Accesorios'; label := 'Pata de apoyo'; need_key := 'pata-apoyo';
    return next; return;
  end if;
end;
$function$
;


-- 3. El ajuste, para quien agrupa sin tener la ficha a mano.
create function public.stock_need_mode_internal(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select jsonb_build_object('groups', s.value) from public.company_settings s
   where s.tenant_id = p_tenant_id and s.key = 'stock_need_groups' and s.value = 'before'
$$;
revoke all on function public.stock_need_mode_internal(uuid) from public, anon, authenticated, service_role;

insert into public.company_settings (tenant_id, key, value)
select distinct need.tenant_id, 'stock_need_groups', 'before' from public.stock_needs need
on conflict (tenant_id, key) do nothing;

-- 4. Lo que se lee de cada ficha.
select pg_temp.patch_function('public.stock_need_facts_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$                     'light_position', 'pedal_type', 'body_material')$old$,
$new$                     'light_position', 'pedal_type', 'body_material',
                     'hub_rotor_mount_present', 'hub_axle_mount_kind', 'hub_axle_diameter_mm', 'hub_old_mm',
                     'cassette_spline_standard', 'rim_brake_family', 'lever_cable_pull', 'front_derailleur_tube_mm',
                     'front_derailleur_cable_pull', 'pump_kind', 'shift_actuation_family', 'rotor_nominal_thickness_mm',
                     'headset_standard', 'headset_lower_shis', 'steerer_fit', 'crank_arm_system_construction',
                     'control_part_kind', 'valve_part_kind', 'rim_pad_stud_type', 'shifter_control_style', 'lock_kind',
                     'chemical_kind', 'saddle_intended_use', 'intended_rider', 'pedal_thread_standard', 'axle_diameter_thread',
                     'crankset_construction', 'included_chainring_count', 'bb_construction', 'bb_shell_standard',
                     'spindle_interface_accepted', 'chain_profile_family')$new$),
  jsonb_build_array($old$           || case when t.lo is null then '{}'::jsonb else jsonb_build_object('tube_min_mm', t.lo::text, 'tube_max_mm', t.hi::text) end$old$,
$new$           || case when t.lo is null then '{}'::jsonb else jsonb_build_object('tube_min_mm', t.lo::text, 'tube_max_mm', t.hi::text) end
           || coalesce(mode.said, '{}'::jsonb)$new$),
  jsonb_build_array($old$    from goods g left join facts f on f.subject_id = g.id left join tubes t on t.subject_id = g.id$old$,
$new$    from goods g left join facts f on f.subject_id = g.id left join tubes t on t.subject_id = g.id
   cross join (select public.stock_need_mode_internal(p_tenant_id) as said) mode$new$)));

-- 5. A quién se le pide lo que nunca se ha comprado: al proveedor de su ficha, después de lo que sí se compró.
select pg_temp.patch_function('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$public.stock_need_text_family_internal(line.description), line.description, null) guess on member.need_key is null$old$,
$new$public.stock_need_text_family_internal(line.description), line.description, public.stock_need_mode_internal(p_tenant_id)) guess on member.need_key is null$new$),
  jsonb_build_array($old$           case when member.bought_on is not null then jsonb_strip_nulls($old$,
$new$           case when member.bought_on is not null or supplier.id is not null then jsonb_strip_nulls($new$),
  jsonb_build_array($old$      left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id$old$,
$new$      left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
        and (member.supplier_id is not null or supplier.is_active)$new$),
  jsonb_build_array($old$said.product_id = member.product_id and said.supplier_id = member.supplier_id$old$,
$new$said.product_id = member.product_id and said.supplier_id = supplier.id$new$),
  jsonb_build_array($old$    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, lo último que se compró.$old$,
$new$    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, entre lo que tiene a quién pedirse.$new$),
  jsonb_build_array($old$(member.bought_on > current_date - 540) desc nulls last,
              member.sold_year desc$old$,
$new$(member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, member.sold_year desc$new$)));

-- 6. Lo que está en el carro o ya se pidió sigue a su producto.
create function public.stock_lines_follow_product_internal(p_tenant_id uuid)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  update public.stock_need_asks ask set need_key = member.need_key
    from public.stock_need_products member
   where ask.tenant_id = p_tenant_id and ask.cancelled_at is null
     and member.tenant_id = p_tenant_id and member.product_id = ask.product_id and member.need_key <> ask.need_key;
  if not exists (select 1 from public.stock_cart_lines line
                   join public.stock_need_products member on member.tenant_id = line.tenant_id and member.product_id = line.product_id
                  where line.tenant_id = p_tenant_id and not line.superseded and line.need_key <> member.need_key) then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('stock-cart:' || p_tenant_id, 0));
  update public.stock_cart_lines line set need_key = member.need_key, revision = line.revision + 1
    from public.stock_need_products member
   where line.tenant_id = p_tenant_id and not line.superseded and line.kind <> 'need'
     and member.tenant_id = p_tenant_id and member.product_id = line.product_id and member.need_key <> line.need_key;
  -- La de un grupo lleva su clave. Si el grupo nuevo ya tiene la suya, ésta queda como una ficha elegida aparte.
  with moved as (
    select line.id, member.need_key, line.supplier_id, line.product_id,
           row_number() over (partition by member.need_key order by line.quantity desc, line.updated_at desc, line.id) = 1
             and not exists (select 1 from public.stock_cart_lines other
                              where other.tenant_id = p_tenant_id and not other.superseded and other.line_key = 'need:' || member.need_key) as leads
      from public.stock_cart_lines line
      join public.stock_need_products member on member.tenant_id = line.tenant_id and member.product_id = line.product_id
     where line.tenant_id = p_tenant_id and not line.superseded and line.kind = 'need' and line.need_key <> member.need_key
  )
  update public.stock_cart_lines line
     set need_key = moved.need_key, revision = line.revision + 1,
         kind = case when moved.leads then 'need' else 'product' end,
         line_key = case when moved.leads then 'need:' || moved.need_key else 'product:' || moved.supplier_id || ':' || moved.product_id end
    from moved
   where line.id = moved.id
     and (moved.leads or (moved.supplier_id is not null and not exists (
            select 1 from public.stock_cart_lines other where other.tenant_id = p_tenant_id and not other.superseded
               and other.line_key = 'product:' || moved.supplier_id || ':' || moved.product_id)));
end;
$$;
revoke all on function public.stock_lines_follow_product_internal(uuid) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.refresh_stock_needs_internal(uuid)', jsonb_build_array(
  -- Cada tramo de funda lleva un tope en cada punta, y un cambio de fundas renueva dos tramos por lo menos.
  jsonb_build_array($old$        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end)) used(need_key, units)$old$,
$new$        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end),
        ('tope-funda', case when s.n ~ 'fundas y piolas' then 4 end)) used(need_key, units)$new$),
  jsonb_build_array($old$  drop table stock_need_goods, stock_need_lines, stock_need_usage, stock_need_weeks, stock_need_rates;$old$,
$new$  perform public.stock_lines_follow_product_internal(p_tenant_id);

  drop table stock_need_goods, stock_need_lines, stock_need_usage, stock_need_weeks, stock_need_rates;$new$)));

-- 7. La lista: a quién se le pide cada producto, y sin los grupos que no tienen nada adentro.
select pg_temp.patch_function('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$               where member.tenant_id = v_tenant and member.bought_on > current_date - 540
               union select$old$,
$new$               where member.tenant_id = v_tenant and member.bought_on > current_date - 540
               union select product.supplier_id from public.stock_need_products member
                       join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                      where member.tenant_id = v_tenant and member.bought_on is null and member.sold_year > 0 and product.supplier_id is not null
               union select$new$),
  jsonb_build_array($old$                   left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id$old$,
$new$                   left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                     and (member.supplier_id is not null or supplier.is_active)$new$),
  jsonb_build_array($old$                         or member.bought_on > current_date - 540))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n), '[]'::jsonb));$old$,
$new$                         or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0)))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n
       where n.chosen or n.used_year > 0 or n.have > 0 or n.negatives > 0 or n.on_site + n.coming > 0
          or exists (select 1 from public.stock_need_products member
                      where member.tenant_id = v_tenant and member.need_key = n.need_key and member.bought_on > current_date - 540)
          or exists (select 1 from public.stock_cart_open_internal(v_tenant) line where line.need_key = n.need_key)), '[]'::jsonb));$new$)));

-- 8. En el papel del cliente va qué pieza es, no su gama.
select pg_temp.patch_function('public.job_line_paper_name_internal(uuid, text, uuid, text, text)', jsonb_build_array(
  jsonb_build_array($old$               coalesce(own.label, read.label, p_short, '')$old$,
$new$               coalesce(regexp_replace(coalesce(own.label, read.label), ',? (económico|gama media)$', ''), p_short, '')$new$)));

commit;
