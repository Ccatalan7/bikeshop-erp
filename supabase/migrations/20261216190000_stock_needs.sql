-- Lo que no puede faltar: el stock mirado por necesidad, no por código
-- (2026-12-16).
--
-- El dueño: «el concepto detrás es si tenemos ejes traseros o delanteros
-- perforados QR… más allá de la marca, más allá de qué proveedor se compra» y
-- «hay productos que simplemente se compran para clientes en un momento dado…
-- pero hay cosas que sí o sí no pueden faltar».
--
-- * Una necesidad junta las fichas que sirven para lo mismo. Sale de la
--   categoría y de las medidas de la ficha técnica; el nombre responde sólo
--   cuando la ficha no lo dice. Nadie la escribe a mano.
-- * Cuánto se va, cuánto hay, cuánto viene y para cuánto alcanza se miran por
--   necesidad. Por código el ERP ve quiebres que no existen: una cámara
--   «agotada» con otras cuatro equivalentes en el estante.
-- * El ritmo se calcula de las ventas (siempre, a veces, a pedido) y una
--   persona puede cambiarlo.
-- * Una piola, un parche o un terminal se gasta sin que nada lo descuente: ahí
--   el número del ERP no sirve y manda lo que una persona vio en el estante.
--
-- * Lo que se pide por mensaje cuenta como «viene» desde que sale el mensaje.
--   Antes sólo se veían los pedidos que dejan correo, y lo demás se podía
--   comprar dos veces.
--
-- Nada de aquí compra, descuenta ni ajusta stock. Fuera del respaldo del
-- taller.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- Las reglas
-- ---------------------------------------------------------------------------

create or replace function public.stock_need_fold_internal(p_text text)
returns text
language sql
immutable
set search_path = pg_catalog
as $function$
  -- Minúsculas, sin tildes, coma decimal como punto y sin comillas de pulgada.
  select regexp_replace(regexp_replace(
           translate(lower(coalesce(p_text, '')), 'áéíóúüñ”“″′´’"''', 'aeiouun        '),
           '(\d),(\d)', '\1.\2', 'g'), '\s+', ' ', 'g')
$function$;

-- Qué necesidad cubre un producto: lo que decide si sirve, no la marca ni el
-- proveedor. La familia sale de la categoría y las medidas, de la ficha; el
-- nombre sólo responde cuando la ficha no lo dice. Sin necesidad clara no
-- devuelve nada: ese producto se compra por sí mismo.
create or replace function public.stock_need_internal(p_family text, p_name text, p_facts jsonb)
returns table (need_key text, label text, family text)
language plpgsql
immutable
set search_path = pg_catalog, public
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
    v_num := coalesce((f->>'tire_width_mm')::numeric, (f->>'tire_width_in')::numeric * 25.4);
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

  elsif fam = 'pinones' then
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
    label := 'Cassette de ' || v_max || ' v'; need_key := 'cassette:' || v_max;
    return next; return;

  elsif fam = 'desviador trasero' then
    family := 'Cambios';
    v_kind := case
      when n ~ '\m12\s?s|12v|12 v|m7100|m6100|m8100' then '12'
      when n ~ '1[01]\s?v|1[01]\s?s\M|m5100|m5120|u6000' then '10-11'
      when n ~ '\m9\s?v|9-speed|\m9\s?s\M|mx ?9|m2000|r3000|m370|m3000' then '9'
      when n ~ '7/8|7-8|7 y 8|\m8\s?v|\m8\s?vel|m310|mx ?8|m230|6/7/8|m360' then '8'
      else '6-7' end;
    if v_kind = '6-7' then
      if f->>'rear_derailleur_mount_type' ilike 'con u%' or n ~ 'apernar|apernado|riveted|c/pata|con pata|c apernar|hg43a' then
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
    family := 'Cambios'; label := 'Cambio delantero'; need_key := 'cambio-delantero';
    return next; return;

  elsif fam = 'shifters' then
    family := 'Cambios';
    v_max := (f->>'shifter_indexed_positions')::numeric::integer;
    v_side := coalesce(f->>'shifter_position', case when n ~ 'izquierd' then 'izquierdo' when n ~ 'derech' then 'derecho' end);
    if v_max is null then
      m := regexp_match(n, '(\d{1,2})\s*(?:velocidades|veloc|vel|v|speed|s)\M');
      v_max := m[1]::integer;
    end if;
    if v_max is null then return; end if;
    if v_side ilike 'izq%' or v_max <= 3 then label := 'Manilla de cambio izquierda'; need_key := 'manilla-cambio:izquierda';
    elsif v_side ilike 'par%' or n ~ '\mset\M|\mpar\M|3x' then label := 'Manillas de cambio, par de ' || v_max || ' v'; need_key := 'manilla-cambio:par:' || v_max;
    else label := 'Manilla de cambio de ' || v_max || ' v'; need_key := 'manilla-cambio:' || v_max; end if;
    return next; return;

  elsif fam in ('pastillas', 'gomas v-brake') then
    family := 'Frenos';
    if f->>'braking_surface' ilike 'llanta%' or n ~ 'patin|goma|zapata|v-?brake' then
      if n ~ 'electrico' then return; end if;
      if n ~ 'ruta|road|caliper' then label := 'Patines de freno de ruta'; need_key := 'patines:ruta';
      else label := 'Patines de freno V-brake'; need_key := 'patines:v-brake'; end if;
    elsif n ~ '(ds|ms)-?0?1\s?[sb]?\M|b0?1s' then label := 'Pastillas de disco B01'; need_key := 'pastillas:b01';
    elsif n ~ '(ds|ms)-?\d{2}' then
      m := regexp_match(n, '(?:ds|ms)-?(\d{2})');
      label := 'Pastillas de disco DS' || m[1]; need_key := 'pastillas:ds' || m[1];
    elsif n ~ 'zoom|db-?280' then label := 'Pastillas de disco Zoom'; need_key := 'pastillas:zoom';
    elsif n ~ 'bb5' then label := 'Pastillas de disco BB5'; need_key := 'pastillas:bb5';
    elsif n ~ 'avid|sram' then label := 'Pastillas de disco Avid y SRAM'; need_key := 'pastillas:avid-sram';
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
    else label := 'Disco de ' || v_max || ' mm'; need_key := 'disco:' || v_max; end if;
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
    return next; return;

  elsif fam = 'manillas' then
    family := 'Frenos'; label := 'Manillas de freno'; need_key := 'manillas-freno';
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
    return next; return;

  elsif fam = 'maza' then
    family := 'Ruedas';
    v_side := case when f->>'hub_package_position' ilike 'juego%' then null
                   when f->>'hub_package_position' ilike 'delant%' or n ~ 'delanter' then 'delantera'
                   when f->>'hub_package_position' ilike 'traser%' or n ~ 'traser' then 'trasera' end;
    v_max := (f->>'spoke_hole_count')::numeric::integer;
    if v_side is null or v_max is null then return; end if;
    if v_side = 'trasera' then
      v_kind := case when f->>'hub_drive_receiver_kind' ilike 'rosca%' or n ~ 'con hilo|rosca' then 'de hilo'
                     when f->>'hub_drive_receiver_kind' ilike 'n%cleo%' or n ~ '\mhg\M|cassette|microspline|\mxd\M|\m8v\M' then 'de cassette' end;
      if v_kind is null then return; end if;
    end if;
    label := concat_ws(' ', 'Maza', v_side, v_kind) || ', ' || v_max || ' hoyos';
    need_key := concat_ws(':', 'maza', v_side, replace(v_kind, 'de ', ''), v_max);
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
      v_max := case when v_num < 112 then 110 when v_num < 116 then 113 when v_num < 120.5 then 118
                    when v_num < 123.6 then 122 when v_num < 126.5 then 125 else 127 end;
      v_lo := coalesce((f->>'bb_shell_width_mm')::numeric, case when n ~ '73' then 73 else 68 end);
      label := 'Motor cuadrado ' || v_lo || ' × ' || v_max || ' mm'; need_key := 'motor:' || v_lo || ':' || v_max;
    elsif n ~ 'integrado|hollowtech|bsa for|22/24' then label := 'Motor integrado'; need_key := 'motor:integrado';
    else return; end if;
    return next; return;

  elsif fam = 'juego de direccion' then
    family := 'Motor y dirección';
    if n ~ 'semi' then label := 'Juego de dirección semi integrado'; need_key := 'direccion:semi';
    elsif n ~ 'a-?head|extern' then label := 'Juego de dirección externo'; need_key := 'direccion:externo';
    elsif n ~ 'hilo|rosca|1 pulgada' then label := 'Juego de dirección con hilo'; need_key := 'direccion:hilo';
    else return; end if;
    return next; return;

  elsif fam in ('volante', 'volantes') then
    family := 'Motor y dirección';
    if n ~ '(22|24|28).{0,6}(32|34|38).{0,6}(42|48)|(42|48).{0,6}(32|34|38).{0,6}(22|24|28)|ty301|ty501' then label := 'Volante de 3 platos'; need_key := 'volante:3';
    elsif n ~ 'fixi|\m1v\M|monoplato' then label := 'Volante de 1 plato'; need_key := 'volante:1';
    else return; end if;
    return next; return;

  elsif fam = 'biela izquierda' then
    family := 'Motor y dirección'; label := 'Biela izquierda'; need_key := 'biela-izquierda';
    return next; return;

  elsif fam in ('fundas y piolas', 'cambios', 'frenos') then
    family := 'Insumos';
    if n ~ 'hebilla|guia' then return; end if;
    if n ~ 'terminal|tope(?! barril)|punta' and n !~ 'cable (cambio|freno|delanter)' then label := 'Terminal de piola'; need_key := 'terminal-piola';
    elsif n ~ 'funda' then
      if n ~ 'cambio|4 ?mm' then label := 'Funda de cambio'; need_key := 'funda:cambio';
      else label := 'Funda de freno'; need_key := 'funda:freno'; end if;
    elsif n ~ 'piola|cable' then
      if n ~ 'cambio' then label := 'Piola de cambio'; need_key := 'piola:cambio';
      elsif n ~ 'ruta|pera' then label := 'Piola de freno de ruta'; need_key := 'piola:freno-ruta';
      else label := 'Piola de freno'; need_key := 'piola:freno'; end if;
    else return; end if;
    return next; return;

  elsif fam = 'terminales y topes' then
    family := 'Insumos'; label := 'Terminal de piola'; need_key := 'terminal-piola';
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
    return next; return;

  elsif n ~ 'adaptador' and n ~ 'valvula' then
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
    if f->>'body_material' ilike 'alum%' or n ~ 'alumin|cnc' then label := 'Pedales de aluminio'; need_key := 'pedales:aluminio';
    else label := 'Pedales de plástico'; need_key := 'pedales:plastico'; end if;
    return next; return;

  elsif fam = 'punos' then
    family := 'Accesorios'; label := 'Puños'; need_key := 'punos';
    return next; return;

  elsif fam = 'collerin' then
    family := 'Accesorios';
    m := regexp_match(n, '(28\.6|31\.8|34\.9)');
    if m is null then return; end if;
    label := 'Collerín de ' || m[1] || ' mm'; need_key := 'collerin:' || m[1];
    return next; return;

  elsif fam in ('asiento', 'asientos') and n ~ 'sillin|asiento' and n !~ 'funda|cubre|poste|tija|adaptador' then
    family := 'Accesorios'; label := 'Sillín'; need_key := 'sillin';
    return next; return;

  elsif fam = 'lubricantes' then
    family := 'Accesorios'; label := 'Lubricante de cadena'; need_key := 'lubricante';
    return next; return;

  elsif fam = 'bombines' then
    family := 'Accesorios'; label := 'Bombín'; need_key := 'bombin';
    return next; return;

  elsif fam = 'candados' then
    family := 'Accesorios'; label := 'Candado'; need_key := 'candado';
    return next; return;

  elsif n ~ 'pata (de apoyo|soporte)' then
    family := 'Accesorios'; label := 'Pata de apoyo'; need_key := 'pata-apoyo';
    return next; return;
  end if;
end;
$function$;

-- La familia de una línea que todavía no tiene ficha (lo que viene en un
-- pedido), por la palabra que la nombra.
create or replace function public.stock_need_text_family_internal(p_text text)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select case
      when t ~ '\mcamaras?\M' then 'Cámaras'
      when t ~ '\m(neumaticos?|ntco|neum)\M' then 'Neumáticos'
      when t ~ 'missinglink|conexion (de )?cadena' then 'Missinglink'
      when t ~ '\mcadenas?\M' and t !~ 'cubre|guia|limpia|corta' then 'Cadenas'
      when t ~ 'cassette' then 'Cassette'
      when t ~ '\mpinon' then 'Piñones'
      when t ~ '\m(cable|piola|funda)s?\M' and t ~ 'freno|cambio|piola' then 'Fundas y piolas'
      when t ~ '\mterminal' then 'Terminales y topes'
      when t ~ '\mpatin(es)?\M' or t ~ '\mpastillas?\M' then 'Pastillas'
      when t ~ '\mrotor|\mdisco (de )?freno' then 'Rotores'
      when t ~ '\mcaliper' then 'Calipers'
      when t ~ 'juego de direccion|^direccion' then 'Juego de dirección'
      when t ~ '\m(eje|motor)\M.*\mmotor\M|^motor\M|motor sellado' then 'Motor'
      when t ~ '\meje (trasero|delantero|macizo|perforado|bloqueo)' then 'Ejes'
      when t ~ '\m(manillas?|shifters?) (de )?cambio' then 'Shifters'
      when t ~ '\mcambiador|desviador delantero' then 'Desviadores delanteros'
      when t ~ '\mcambio (shimano|trasero|sensah|saiguan|monsoon|rd)|desviador trasero' then 'Desviador Trasero'
      when t ~ '\mvolante' then 'Volante'
      when t ~ '\mmaza' then 'Maza'
      when t ~ '\mpedal(es)?\M' then 'Pedales'
      when t ~ '\mpunos?\M' then 'Puños'
      when t ~ '\mluz\M|\mluces\M' then 'Luces'
      when t ~ 'pegamento|solucion 20' then 'Pegamento parches'
      when t ~ '\mparches?\M' then 'Parches'
    end
    from (select public.stock_need_fold_internal(p_text) as t) f
$function$;

create or replace function public.stock_need_facts_internal(p_tenant_id uuid)
returns table (product_id uuid, family text, name text, facts jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with goods as (
    select p.id, regexp_replace(c.full_path, '^.* / ', '') as family, p.name, p.price
      from public.products p
      join public.product_categories c on c.id = p.category_id and c.tenant_id = p.tenant_id
     where p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
       and not coalesce(p.is_service, false) and not coalesce(p.is_set, false)
  ), facts as (
    select f.subject_id, jsonb_object_agg(d.key, coalesce(o.labels, trim_scale(f.value_number)::text, f.value_boolean::text, f.value_text)) as facts
      from public.spec_facts f
      join public.spec_definitions d on d.id = f.spec_definition_id
      left join lateral (
        select string_agg(v.label, '|' order by fv.position, v.sort_order) as labels
          from public.spec_fact_values fv join public.spec_definition_values v on v.id = fv.value_id
         where fv.fact_id = f.id) o on true
     where f.tenant_id = p_tenant_id and f.subject_type = 'product' and coalesce(f.subject_scope, '') in ('', 'product')
       and d.key in ('wheel_size', 'valve_standard', 'tire_width_mm', 'tire_width_in', 'chain_speeds', 'chain_width_family',
                     'sprocket_count', 'largest_cog_teeth', 'rear_derailleur_mount_type', 'shifter_position',
                     'shifter_indexed_positions', 'braking_surface', 'rotor_diameter_mm_value', 'rotor_mount_type',
                     'brake_position', 'brake_actuation', 'wheel_position', 'axle_hollow', 'hub_package_position',
                     'spoke_hole_count', 'hub_drive_receiver_kind', 'spindle_interface', 'spindle_length_mm', 'bb_shell_width_mm',
                     'light_position', 'pedal_type', 'body_material')
     group by f.subject_id
  ), tubes as (
    select f.subject_id,
           min((r.value#>>'{values,width_min_mm}')::numeric) as lo, max((r.value#>>'{values,width_max_mm}')::numeric) as hi
      from public.spec_facts f
      join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'tube_fit_rows'
      cross join lateral jsonb_array_elements(case when jsonb_typeof(f.value_json->'rows') = 'array' then f.value_json->'rows' else '[]'::jsonb end) r
     where f.tenant_id = p_tenant_id and f.subject_type = 'product'
       and r.value#>>'{values,width_min_mm}' ~ '^\d+(\.\d+)?$' and r.value#>>'{values,width_max_mm}' ~ '^\d+(\.\d+)?$'
     group by f.subject_id
  )
  select g.id, g.family, g.name,
         coalesce(f.facts, '{}'::jsonb)
           || case when g.price > 0 then jsonb_build_object('price', g.price::text) else '{}'::jsonb end
           || case when t.lo is null then '{}'::jsonb else jsonb_build_object('tube_min_mm', t.lo::text, 'tube_max_mm', t.hi::text) end
    from goods g left join facts f on f.subject_id = g.id left join tubes t on t.subject_id = g.id
$function$;

-- ---------------------------------------------------------------------------
-- Lo que se guarda
-- ---------------------------------------------------------------------------

create table if not exists public.stock_needs (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  need_key text not null,
  label text not null,
  family text not null,
  -- El ERP no descuenta lo que se gasta en un servicio: manda el estante.
  by_eye boolean not null default false,
  used_year numeric not null default 0,
  used_quarter numeric not null default 0,
  used_months integer not null default 0,
  last_used_on date,
  rhythm text not null default 'order',
  primary key (tenant_id, need_key),
  constraint stock_needs_rhythm check (rhythm in ('always', 'sometimes', 'order'))
);

create table if not exists public.stock_need_products (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null,
  need_key text not null,
  sold_year numeric not null default 0,
  bought_on date,
  bought_cost numeric,
  supplier_id uuid,
  primary key (tenant_id, product_id)
);

create index if not exists stock_need_products_need on public.stock_need_products (tenant_id, need_key);

-- Cuándo se calculó por última vez, para no repetirlo si nada cambió.
create table if not exists public.stock_need_runs (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  computed_at timestamptz not null
);

-- Lo que decidió una persona: manda sobre el cálculo.
create table if not exists public.stock_need_choices (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  need_key text not null,
  rhythm text,
  min_units integer,
  note text,
  actor uuid,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, need_key),
  constraint stock_need_choices_rhythm check (rhythm is null or rhythm in ('always', 'sometimes', 'order')),
  constraint stock_need_choices_min check (min_units is null or min_units between 0 and 500),
  constraint stock_need_choices_note check (note is null or length(note) <= 300)
);

-- Lo que alguien vio en el estante. La última manda.
create table if not exists public.stock_need_checks (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  need_key text not null,
  seen text not null,
  actor uuid,
  created_at timestamptz not null default clock_timestamp(),
  constraint stock_need_checks_seen check (seen in ('plenty', 'low', 'none'))
);

create index if not exists stock_need_checks_last on public.stock_need_checks (tenant_id, need_key, created_at desc);

-- Lo que se le pidió a un proveedor por mensaje, o en un portal que no manda
-- correo. Sin esto el ERP volvía a proponerlo al día siguiente.
create table if not exists public.stock_need_asks (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null,
  product_id uuid not null,
  need_key text not null,
  quantity integer not null,
  -- El chat donde quedó escrito: cuenta desde que sale un mensaje.
  conversation_id uuid,
  asked_at timestamptz not null default clock_timestamp(),
  cancelled_at timestamptz,
  actor uuid,
  constraint stock_need_asks_quantity check (quantity between 1 and 500)
);

create index if not exists stock_need_asks_open on public.stock_need_asks (tenant_id, asked_at desc) where cancelled_at is null;

comment on table public.stock_needs is
  'Cada necesidad de stock del taller y cuánto se va (20261216190000). Se recalcula sola desde la ficha técnica y las ventas.';
comment on table public.stock_need_products is
  'Qué productos cubren cada necesidad, con su última compra (20261216190000).';
comment on table public.stock_need_choices is
  'Lo que una persona decidió sobre una necesidad: siempre, a veces o a pedido, y un mínimo (20261216190000).';
comment on table public.stock_need_checks is
  'Lo que alguien vio en el estante de un insumo que el ERP no descuenta (20261216190000).';

comment on table public.stock_need_asks is
  'Lo pedido a un proveedor por mensaje o en un portal sin correo (20261216190000). Cuenta como «viene» hasta que aparece el pedido, llega su factura, alguien lo saca o pasan 21 días.';

alter table public.stock_needs enable row level security;
alter table public.stock_need_asks enable row level security;
alter table public.stock_need_products enable row level security;
alter table public.stock_need_choices enable row level security;
alter table public.stock_need_checks enable row level security;
alter table public.stock_need_runs enable row level security;
revoke all on public.stock_needs, public.stock_need_asks, public.stock_need_products, public.stock_need_choices, public.stock_need_checks, public.stock_need_runs from public, anon, authenticated;
grant all on public.stock_needs, public.stock_need_asks, public.stock_need_products, public.stock_need_choices, public.stock_need_checks, public.stock_need_runs to service_role;


-- ---------------------------------------------------------------------------
-- El cálculo
-- ---------------------------------------------------------------------------

-- Qué producto cubre qué y cuánto se va de cada cosa. Una venta de una ficha
-- unida cuenta para la que quedó. Lo que gasta un servicio sin decirlo (una
-- piola en «Cambio de piola») se suma por el nombre del servicio.
create or replace function public.refresh_stock_needs_internal(p_tenant_id uuid)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_started timestamptz := clock_timestamp();
  v_today date := (v_started at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
begin
  create temporary table stock_need_goods on commit drop as
    select g.product_id, x.need_key, x.label, x.family
      from public.stock_need_facts_internal(p_tenant_id) g
      cross join lateral public.stock_need_internal(g.family, g.name, g.facts) x;

  create temporary table stock_need_lines on commit drop as
    select coalesce(p.merged_into_product_id, p.id) as product_id, p.is_service, p.name, i.date::date as sold_on,
           (item.value->>'quantity')::numeric as quantity
      from public.sales_invoices i
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join public.products p on p.tenant_id = i.tenant_id and p.id::text = item.value->>'product_id'
     where i.tenant_id = p_tenant_id and i.date >= v_today - 365 and i.voided_at is null
       and coalesce(i.status, '') not in ('cancelled', 'draft', 'void', 'voided')
       and coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$';

  create temporary table stock_need_usage on commit drop as
    select g.need_key, l.sold_on, l.quantity from stock_need_lines l join stock_need_goods g using (product_id)
    union all
    select used.need_key, l.sold_on, l.quantity * used.units
      from stock_need_lines l
      cross join lateral (select public.stock_need_fold_internal(l.name) as n) s
      cross join lateral (values
        ('piola:freno', case when s.n ~ 'fundas y piolas' and s.n ~ 'freno' then 1 when s.n ~ 'cambio de piola' then 0.5 end),
        ('piola:cambio', case when s.n ~ 'fundas y piolas' and s.n ~ '(de|y) cambios' then 1 when s.n ~ 'cambio de piola' then 0.5 end),
        ('funda:freno', case when s.n ~ 'fundas y piolas' and s.n ~ 'freno' then 1 end),
        ('funda:cambio', case when s.n ~ 'fundas y piolas' and s.n ~ '(de|y) cambios' then 1 end),
        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end)) used(need_key, units)
     where l.is_service and used.units is not null;

  insert into public.stock_needs as need (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, last_used_on, rhythm)
  select p_tenant_id, g.need_key, min(g.label), min(g.family), min(g.family) = 'Insumos',
         coalesce(max(u.year), 0), coalesce(max(u.quarter), 0), coalesce(max(u.months), 0), max(u.last_on),
         case when coalesce(max(u.months), 0) >= 6 or coalesce(max(u.year), 0) >= 12 then 'always'
              when coalesce(max(u.months), 0) >= 3 then 'sometimes' else 'order' end
    from stock_need_goods g
    left join (select need_key, sum(quantity) as year, sum(quantity) filter (where sold_on > v_today - 91) as quarter,
                      count(distinct date_trunc('month', sold_on)) as months, max(sold_on) as last_on
                 from stock_need_usage group by need_key) u using (need_key)
   group by g.need_key
  on conflict (tenant_id, need_key) do update
     set label = excluded.label, family = excluded.family, by_eye = excluded.by_eye, used_year = excluded.used_year,
         used_quarter = excluded.used_quarter, used_months = excluded.used_months, last_used_on = excluded.last_used_on,
         rhythm = excluded.rhythm
   where (need.label, need.family, need.by_eye, need.used_year, need.used_quarter, need.used_months, need.last_used_on, need.rhythm)
         is distinct from (excluded.label, excluded.family, excluded.by_eye, excluded.used_year, excluded.used_quarter,
                           excluded.used_months, excluded.last_used_on, excluded.rhythm);

  insert into public.stock_need_products as member (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
  select p_tenant_id, g.product_id, g.need_key, coalesce(sold.units, 0), bought.bought_on, bought.cost, bought.supplier_id
    from stock_need_goods g
    left join (select product_id, sum(quantity) as units from stock_need_lines group by product_id) sold using (product_id)
    left join lateral (
      select invoice.date::date as bought_on, invoice.supplier_id, round(line.net_amount / line.quantity) as cost
        from public.purchase_invoice_lines line
        join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
       where line.tenant_id = p_tenant_id and line.product_id = g.product_id and line.quantity > 0 and line.net_amount > 0
         and invoice.status in ('received', 'paid')
       order by invoice.date desc limit 1) bought on true
  on conflict (tenant_id, product_id) do update
     set need_key = excluded.need_key, sold_year = excluded.sold_year, bought_on = excluded.bought_on,
         bought_cost = excluded.bought_cost, supplier_id = excluded.supplier_id
   where (member.need_key, member.sold_year, member.bought_on, member.bought_cost, member.supplier_id)
         is distinct from (excluded.need_key, excluded.sold_year, excluded.bought_on, excluded.bought_cost, excluded.supplier_id);

  -- Un producto archivado, unido o reclasificado deja de cubrir lo que cubría.
  delete from public.stock_need_products member
   where member.tenant_id = p_tenant_id and not exists (select 1 from stock_need_goods g where g.product_id = member.product_id);
  delete from public.stock_needs need
   where need.tenant_id = p_tenant_id and not exists (select 1 from stock_need_goods g where g.need_key = need.need_key);

  drop table stock_need_goods, stock_need_lines, stock_need_usage;
  insert into public.stock_need_runs as run (tenant_id, computed_at) values (p_tenant_id, v_started)
  on conflict (tenant_id) do update set computed_at = excluded.computed_at;
  return (select count(*) from public.stock_needs need where need.tenant_id = p_tenant_id);
end;
$function$;

-- El repaso de todos los talleres, cada hora: sólo si algo cambió desde el
-- anterior, o si cambió el día (los doce meses se corren solos).
create or replace function public.refresh_stock_needs_all_internal()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid;
  v_last timestamptz;
  v_done integer := 0;
begin
  for v_tenant in select t.id from public.tenants t where t.is_active loop
    select run.computed_at into v_last from public.stock_need_runs run where run.tenant_id = v_tenant;
    if v_last is null or v_last < clock_timestamp() - interval '20 hours'
       or exists (select 1 from public.products p where p.tenant_id = v_tenant and p.updated_at > v_last)
       or exists (select 1 from public.spec_facts f where f.tenant_id = v_tenant and f.updated_at > v_last)
       or exists (select 1 from public.sales_invoices i where i.tenant_id = v_tenant and i.updated_at > v_last)
       or exists (select 1 from public.purchase_invoices i where i.tenant_id = v_tenant and i.updated_at > v_last) then
      perform public.refresh_stock_needs_internal(v_tenant);
      v_done := v_done + 1;
    end if;
  end loop;
  return v_done;
end;
$function$;

-- Lo pedido por mensaje que sigue vivo. Manda cualquier rastro mejor: el
-- pedido leído del correo o del portal, o la factura.
create or replace function public.stock_need_asks_open_internal(p_tenant_id uuid)
returns table (ask_id uuid, supplier_id uuid, product_id uuid, need_key text, quantity integer, asked_at timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select a.id, a.supplier_id, a.product_id, a.need_key, a.quantity, a.asked_at
    from (select ask.*, (ask.asked_at at time zone public.workshop_time_zone_internal(ask.tenant_id))::date as asked_on
            from public.stock_need_asks ask
           where ask.tenant_id = p_tenant_id and ask.cancelled_at is null
             and ask.asked_at > clock_timestamp() - interval '21 days') a
   where (a.conversation_id is null or exists (
           select 1 from public.messages m
            where m.tenant_id = a.tenant_id and m.conversation_id = a.conversation_id
              and m.message_direction = 'outbound' and m.created_at >= a.asked_at - interval '1 minute'))
     -- El pedido leído después. O el de ese mismo día con lo mismo: se pidió en
     -- el portal y recién después alguien lo anotó.
     and not exists (
           select 1 from public.supplier_orders so
            where so.tenant_id = a.tenant_id and so.supplier_id = a.supplier_id and so.lines_state = 'ok'
              and (so.ordered_at >= a.asked_at
                   or (so.ordered_at >= a.asked_at - interval '1 day' and exists (
                         select 1 from public.supplier_order_lines l
                          where l.order_id = so.id and l.product_id = a.product_id))))
     -- Su factura: una de después, o una de ese mismo día que trae lo pedido.
     and not exists (
           select 1 from public.purchase_invoices i
            where i.tenant_id = a.tenant_id and i.supplier_id = a.supplier_id
              and lower(coalesce(i.status, '')) not in ('draft', 'cancelled', 'canceled', 'void', 'voided')
              and (i.date::date > a.asked_on
                   or (i.date::date = a.asked_on and exists (
                         select 1 from public.purchase_invoice_lines l
                           join public.stock_need_products member on member.tenant_id = a.tenant_id and member.product_id = l.product_id
                          where l.purchase_invoice_id = i.id and member.need_key = a.need_key))))
$function$;

-- Cada línea que viene de un proveedor y todavía no se ingresa, con ficha o
-- sin ella. La regla de qué pedido sigue en camino tiene este solo dueño.
create or replace function public.supplier_incoming_lines_internal(p_tenant_id uuid)
returns table (order_id uuid, supplier_id uuid, product_id uuid, description text, quantity numeric, delivered boolean)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with orders as (
    select so.id, so.supplier_id, so.origin, so.purchase_invoice_id,
           coalesce(bool_or(e.kind = 'delivered'), false) as delivered
      from public.supplier_orders so
      left join public.supplier_order_events e on e.order_id = so.id
     where so.tenant_id = p_tenant_id and so.closed_at is null
     group by so.id
    having not coalesce(bool_or(e.kind = 'received'), false)
       and (so.origin = 'erp' or so.ordered_at >= now() - interval '30 days'
            or coalesce(bool_or(e.kind in ('invoiced', 'shipped', 'out_for_delivery', 'delivered', 'registered')), false))
  )
  select o.id, o.supplier_id, l.product_id, l.description, l.quantity, o.delivered
    from orders o
    join public.supplier_order_lines l on l.order_id = o.id
  union all
  select o.id, o.supplier_id, pil.product_id, coalesce(pil.description, pil.product_name_snapshot), pil.quantity, o.delivered
    from orders o
    join public.purchase_invoice_lines pil
      on o.origin = 'erp' and pil.tenant_id = p_tenant_id and pil.purchase_invoice_id = o.purchase_invoice_id
     and pil.product_id is not null and pil.quantity > 0
  union all
  select a.ask_id, a.supplier_id, a.product_id, null::text, a.quantity::numeric, false
    from public.stock_need_asks_open_internal(p_tenant_id) a
$function$;

create or replace function public.supplier_incoming_products_internal(p_tenant_id uuid)
returns table (product_id uuid, coming numeric, on_site numeric)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select l.product_id, coalesce(sum(l.quantity) filter (where not l.delivered), 0),
         coalesce(sum(l.quantity) filter (where l.delivered), 0)
    from public.supplier_incoming_lines_internal(p_tenant_id) l
   where l.product_id is not null
   group by l.product_id
$function$;

-- Cómo está cada necesidad ahora: lo que hay sin contar lo apartado en
-- trabajos, lo que viene, para cuánto alcanza y cuánto falta pedir.
--
-- `suggest` es lo que falta: se pide para dos meses cuando lo que hay y lo que
-- viene no llega a cinco semanas. `topup` es lo que conviene sumar si a ese
-- proveedor ya se le va a pedir algo: completa los dos meses sin pagar otro
-- flete. Lo de «a veces» y «a pedido» no se repone solo, salvo que alguien le
-- haya puesto un mínimo.
create or replace function public.stock_needs_now_internal(p_tenant_id uuid)
returns table (need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer,
  note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer,
  on_site numeric, coming numeric, seen text, seen_at timestamptz, months numeric, state text, suggest integer, topup integer, buy jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with incoming as (
    select coalesce(member.need_key, guess.need_key) as need_key,
           coalesce(sum(line.quantity) filter (where not line.delivered), 0) as coming,
           coalesce(sum(line.quantity) filter (where line.delivered), 0) as on_site
      from public.supplier_incoming_lines_internal(p_tenant_id) line
      left join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member
        on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, line.product_id)
      left join lateral public.stock_need_internal(
        public.stock_need_text_family_internal(line.description), line.description, null) guess on member.need_key is null
     group by 1
  ), held as (
    select c.product_id, sum(c.quantity) as quantity
      from public.active_inventory_commitments_v1 c where c.tenant_id = p_tenant_id group by c.product_id
  ), shelf as (
    select member.need_key,
           sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0) - coalesce(held.quantity, 0), 0))::integer as have,
           (count(*) filter (where coalesce(product.stock_quantity, product.inventory_qty, 0) < 0))::integer as negatives
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join held on held.product_id = member.product_id
     where member.tenant_id = p_tenant_id
     group by member.need_key
  ), buying as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, lo último que se compró.
    select distinct on (member.need_key) member.need_key,
           jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name)) as buy
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
     where member.tenant_id = p_tenant_id and member.bought_on is not null
     order by member.need_key, (member.bought_on > current_date - 540) desc, member.sold_year desc, member.bought_on desc
  ), looked as (
    select distinct on (c.need_key) c.need_key, c.seen, c.created_at
      from public.stock_need_checks c where c.tenant_id = p_tenant_id
     order by c.need_key, c.created_at desc
  ), facts as (
    select need.need_key, need.label, need.family, need.by_eye, coalesce(choice.rhythm, need.rhythm) as rhythm,
           choice.rhythm is not null or choice.min_units is not null as chosen, choice.min_units, choice.note,
           round(greatest(need.used_year / 12, need.used_quarter / 3), 1) as per_month, need.used_year, need.last_used_on,
           coalesce(shelf.have, 0) as have, coalesce(shelf.negatives, 0) as negatives,
           coalesce(incoming.on_site, 0) as on_site, coalesce(incoming.coming, 0) as coming,
           -- Lo que se vio hace más de un mes ya no dice nada.
           case when looked.created_at > clock_timestamp() - interval '30 days' then looked.seen end as seen,
           looked.created_at as seen_at, buying.buy
      from public.stock_needs need
      left join public.stock_need_choices choice on choice.tenant_id = need.tenant_id and choice.need_key = need.need_key
      left join shelf on shelf.need_key = need.need_key
      left join incoming on incoming.need_key = need.need_key
      left join buying on buying.need_key = need.need_key
      left join looked on looked.need_key = need.need_key
     where need.tenant_id = p_tenant_id
  )
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at,
         case when not f.by_eye and f.per_month > 0 then round((f.have + f.on_site + f.coming) / f.per_month, 1) end,
         case
           when f.by_eye then case f.seen when 'none' then 'none' when 'low' then 'low' when 'plenty' then 'ok' else 'unseen' end
           when f.have + f.on_site <= 0 then 'none'
           when f.per_month > 0 and f.have + f.on_site < f.per_month then 'low'
           when f.have >= 6 and f.have > f.per_month * 12 then 'over'
           else 'ok' end,
         case
           when f.by_eye then
             case when f.rhythm = 'always' and f.seen in ('none', 'low') and f.on_site + f.coming <= 0
                  then greatest(ceil(f.per_month * 3), 1) else 0 end
           when f.rhythm = 'always' and f.have + f.on_site + f.coming < f.per_month * 1.25
             then greatest(ceil(f.per_month * 2), coalesce(f.min_units, 0)) - (f.have + f.on_site + f.coming)
           when f.have + f.on_site + f.coming < f.min_units then f.min_units - (f.have + f.on_site + f.coming)
           else 0 end::integer,
         case
           when not f.by_eye and f.rhythm = 'always' and f.have + f.on_site + f.coming >= f.per_month * 1.25
             then greatest(ceil(f.per_month * 2) - (f.have + f.on_site + f.coming), 0)
           else 0 end::integer,
         f.buy
    from facts f
$function$;

-- ---------------------------------------------------------------------------
-- Lo que usa la app
-- ---------------------------------------------------------------------------

create or replace function public.stock_needs_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    'needs', coalesce((
      with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant))
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'key', n.need_key, 'label', n.label, 'family', n.family, 'by_eye', n.by_eye, 'rhythm', n.rhythm, 'chosen', n.chosen,
               'min_units', n.min_units, 'note', n.note, 'per_month', n.per_month, 'used_year', n.used_year,
               'last_used_on', n.last_used_on, 'have', n.have, 'negatives', nullif(n.negatives, 0), 'on_site', nullif(n.on_site, 0),
               'coming', nullif(n.coming, 0), 'seen', n.seen, 'seen_at', n.seen_at, 'months', n.months, 'state', n.state,
               'suggest', nullif(n.suggest, 0), 'topup', nullif(n.topup, 0), 'buy', n.buy,
               'asks', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', ask.ask_id, 'quantity', ask.quantity,
                          'asked_at', ask.asked_at, 'supplier', supplier.name)) order by ask.asked_at)
                   from asks ask
                   left join public.suppliers supplier on supplier.id = ask.supplier_id and supplier.tenant_id = v_tenant
                  where ask.need_key = n.need_key),
               'products', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                          'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                          'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
                          'supplier', supplier.name))
                        order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name)
                   from public.stock_need_products member
                   join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                   left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
                  where member.tenant_id = v_tenant and member.need_key = n.need_key
                    and (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                         or member.bought_on > current_date - 540))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n), '[]'::jsonb));
end;
$function$;

-- «Siempre», «a veces» o «a pedido», y un mínimo. Sin nada, vuelve a lo
-- calculado.
create or replace function public.stock_need_decide_v1(p_key text, p_rhythm text default null, p_min_units integer default null, p_note text default null)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  if not exists (select 1 from public.stock_needs need where need.tenant_id = v_tenant and need.need_key = p_key) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  if p_rhythm is null and p_min_units is null and nullif(btrim(p_note), '') is null then
    delete from public.stock_need_choices choice where choice.tenant_id = v_tenant and choice.need_key = p_key;
    return;
  end if;
  insert into public.stock_need_choices as choice (tenant_id, need_key, rhythm, min_units, note, actor)
  values (v_tenant, p_key, p_rhythm, p_min_units, left(nullif(btrim(p_note), ''), 300), auth.uid())
  on conflict (tenant_id, need_key) do update
     set rhythm = excluded.rhythm, min_units = excluded.min_units, note = excluded.note, actor = excluded.actor,
         updated_at = clock_timestamp();
end;
$function$;

-- Lo que alguien vio en el estante: queda harto, queda poco o no queda.
create or replace function public.stock_need_check_v1(p_key text, p_seen text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  if not exists (select 1 from public.stock_needs need where need.tenant_id = v_tenant and need.need_key = p_key and need.by_eye) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  insert into public.stock_need_checks (tenant_id, need_key, seen, actor) values (v_tenant, p_key, p_seen, auth.uid());
end;
$function$;

-- «Esto se le pidió a este proveedor». Con un chat, cuenta desde que sale el
-- mensaje; sin chat, al tiro. Devuelve lo anotado, para deshacerlo.
create or replace function public.stock_need_ask_v1(p_supplier_id uuid, p_lines jsonb, p_conversation_id uuid default null)
returns uuid[]
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_ids uuid[];
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 1 and 100
     or not exists (select 1 from public.suppliers s where s.id = p_supplier_id and s.tenant_id = v_tenant)
     or (p_conversation_id is not null and not exists (
           select 1 from public.conversations c where c.id = p_conversation_id and c.tenant_id = v_tenant)) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  -- Un pedido que quedó escrito y nunca salió se reemplaza por el de ahora.
  update public.stock_need_asks a set cancelled_at = clock_timestamp()
   where a.tenant_id = v_tenant and a.supplier_id = p_supplier_id and a.cancelled_at is null and a.conversation_id is not null
     and not exists (select 1 from public.messages m
                      where m.tenant_id = v_tenant and m.conversation_id = a.conversation_id
                        and m.message_direction = 'outbound' and m.created_at >= a.asked_at - interval '1 minute');
  with saved as (
    insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, conversation_id, actor)
    select v_tenant, p_supplier_id, member.product_id, member.need_key, line.quantity, p_conversation_id, auth.uid()
      from jsonb_to_recordset(p_lines) line(product_id uuid, quantity integer)
      join public.stock_need_products member on member.tenant_id = v_tenant and member.product_id = line.product_id
    returning id)
  select array_agg(id) into v_ids from saved;
  if coalesce(array_length(v_ids, 1), 0) <> jsonb_array_length(p_lines) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  return v_ids;
end;
$function$;

-- «Al final no viene», o deshacer.
create or replace function public.stock_need_ask_cancel_v1(p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  update public.stock_need_asks a set cancelled_at = clock_timestamp()
   where a.tenant_id = v_tenant and a.id = any(p_ids) and a.cancelled_at is null;
end;
$function$;

-- ---------------------------------------------------------------------------
-- «Hoy»
-- ---------------------------------------------------------------------------

-- Tres filas a lo más: los insumos que se miran una vez por semana, lo que se
-- está acabando (para no prometerlo) y, para quien compra, lo que falta pedir.
create or replace function public.agent_today_stock_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with needs as materialized (
    select * from public.stock_needs_now_internal(p_tenant_id)
  ), week as (
    select to_char(p_now at time zone public.workshop_time_zone_internal(p_tenant_id), 'IYYY-"W"IW') as w
  ), eye as (
    select n.* from needs n
     where n.by_eye and n.rhythm = 'always' and coalesce(n.seen_at, '-infinity') < p_now - interval '7 days'
  ), short as (
    select n.* from needs n where not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
  ), wanted as (
    select n.*, n.suggest * coalesce((n.buy->>'cost')::numeric, 0) as net from needs n where n.suggest > 0
  )
  select 'stock:check:' || week.w, 'stock_check', 'calm', 'shop', 42::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', (select count(*) from eye),
           'needs', (select jsonb_agg(jsonb_build_object('key', e.need_key, 'label', e.label) order by e.used_year desc, e.label) from eye e))
    from week where exists (select 1 from eye)
  union all
  select 'stock:short:' || week.w, 'stock_short', 'calm', 'shop', 44, null, null,
         jsonb_build_object('count', (select count(*) from short),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', s.need_key, 'label', s.label, 'state', s.state,
                              'have', s.have, 'coming', nullif(s.coming + s.on_site, 0), 'per_month', s.per_month))
                              order by s.state = 'low', s.per_month desc) from short s))
    from week where exists (select 1 from short)
  union all
  select 'stock:buy:' || week.w, 'stock_buy', 'calm', 'owner', 4, null, null,
         jsonb_build_object('count', (select count(*) from wanted), 'net', (select sum(w.net) from wanted w),
           'suppliers', (select count(distinct w.buy->>'supplier_id') from wanted w),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', w.need_key, 'label', w.label, 'suggest', w.suggest,
                              'state', w.state, 'supplier', w.buy->>'supplier')) order by w.per_month desc) from wanted w))
    from week where exists (select 1 from wanted)
$function$;

-- Cómo se llama lo que ya se hizo. Una fila que junta varias cosas no trae
-- nombre propio: antes salía su código («questions») en «Hecho hoy».
create or replace function public.agent_today_title_internal(p_kind text, p_data jsonb)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

create or replace function public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;
  return v_all;
end;
$function$;

revoke all on function public.stock_need_fold_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_internal(text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_text_family_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_facts_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.refresh_stock_needs_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.refresh_stock_needs_all_internal() from public, anon, authenticated, service_role;
revoke all on function public.stock_need_asks_open_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.supplier_incoming_lines_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.stock_needs_now_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_stock_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.stock_needs_v1() from public, anon, authenticated, service_role;
revoke all on function public.stock_need_decide_v1(text, text, integer, text) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_check_v1(text, text) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_ask_v1(uuid, jsonb, uuid) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_ask_cancel_v1(uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.stock_needs_v1() to authenticated;
grant execute on function public.stock_need_ask_v1(uuid, jsonb, uuid) to authenticated;
grant execute on function public.stock_need_ask_cancel_v1(uuid[]) to authenticated;
grant execute on function public.stock_need_decide_v1(text, text, integer, text) to authenticated;
grant execute on function public.stock_need_check_v1(text, text) to authenticated;

-- Una vez por hora mientras el taller trabaja, y antes de abrir.
do $agenda$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_stock_needs';
    perform cron.schedule('vinabike_stock_needs', '27 10-23 * * *', 'select public.refresh_stock_needs_all_internal()');
  end if;
end;
$agenda$;

select public.refresh_stock_needs_all_internal();

commit;
