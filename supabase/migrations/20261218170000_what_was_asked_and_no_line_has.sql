-- Lo que pidió el cliente y ninguna línea resuelve (2026-12-18).
--
-- `job_request_asks_internal` (20261218160000) lee «Pide» en asuntos. Esta regla los
-- compara con las líneas del trabajo, igual que la hoja de diagnóstico se compara con
-- ellas (`job_sheet_gaps_internal`): sale lo pedido que el presupuesto no trae. Es lo
-- mismo que en la recepción falta revisar o presupuestar, y no le pide a nadie anotar
-- nada: lo cierran las líneas que el taller ya escribe, y la hoja que ya llena.
--   - Un cambio pedido lo resuelve la pieza, o una línea que la cambia, en su lado.
--   - Una mantención o revisión pedida, cualquier línea de esa pieza o una mantención
--     completa; una revisión, además, la hoja que ya miró esa pieza.
--   - El diagnóstico completo, la hoja con algo mirado o cualquier servicio.
-- Parte en sombra: ninguna pantalla la lee todavía.

begin;

set local lock_timeout = '5s';

-- Los rayos son su propio asunto: «reponer rayos atrás, centrado» pide rayos, y el
-- centrado de la rueda se resuelve aparte.
create or replace function public.job_request_asks_internal(p_text text)
returns table (ord integer, key text, part text, side text, kind text, name text, said text)
language plpgsql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
#variable_conflict use_column
declare
  v_text text;
  c record;
  o record;
  v_tag text;
  v_break text;
  v_piece text;
  v_after text;
  v_own_kind text;
  v_kind text;
  v_last_kind text;
  v_pending text;
  v_side text;
  v_last_side text := 'none';
  v_brakes boolean;
  v_last_brakes boolean := false;
  v_cleaning boolean;
  v_last_cleaning boolean := false;
  v_part_side text;
  v_part_kind text;
  v_full boolean;
  v_hit boolean;
  v_at integer;
  v_strength constant text[] := array['review', 'service', 'change'];
  v_keys text[] := '{}';
  v_parts text[] := '{}';
  v_sides text[] := '{}';
  v_kinds text[] := '{}';
  v_names text[] := '{}';
  v_saids text[] := '{}';
begin
  -- Minúsculas, sin acentos ni comillas sueltas. «Delantera y trasera» es «ambas», y
  -- «freno de disco» es un freno: el tipo lo dice la ficha, no pide revisar el disco.
  v_text := translate(lower(coalesce(p_text, '')), 'áéíóúüñ´`''|', 'aeiouun    ');
  v_text := regexp_replace(v_text,
    '\m(delanter|traser)[oa]s?\s+y\s+(el\s+|la\s+|los\s+|las\s+)?(delanter|traser)[oa]s?\M', 'ambas', 'g');
  v_text := regexp_replace(v_text, '\m(frenos?)\s+(de\s+)?(disco|hidraulic\w*|mecanic\w*|v-?brakes?)\M', '\1', 'g');
  -- «Freno delantero [disco]»: el tipo entre paréntesis tampoco pide revisar el disco.
  v_text := regexp_replace(v_text,
    '\m(frenos?(\s+(delanter|traser)[oa]s?)?)\s*[\[(]\s*(disco|hidraulic\w*|mecanic\w*|v-?brakes?)\s*[\])]', '\1', 'g');
  -- Cortes: «|S» separa pedidos («+», «.», «;», salto de línea); «|W», partes de un
  -- mismo pedido («,», «/», corchetes, « y », « más », « con »); «|V», un verbo que
  -- empieza otro pedido sin puntuación («… POR JUEGO REVISIÓN DE FRENO …»).
  v_text := regexp_replace(v_text, '\s*[+.;\n\r]+\s*', '|S', 'g');
  v_text := regexp_replace(v_text, '\s*[,:\[\]()"/{}]+\s*', '|W', 'g');
  v_text := regexp_replace(v_text, '\s+(y|mas|e|con|o)\s+', '|W', 'g');
  v_text := regexp_replace(v_text,
    '\s+(?=(revision|revisar|cambio de|cambiar|mantencion|mantecion|mantener|limpieza|limpiar|centrado|centrar|reposicion|reponer|sangrar|sangrado|purgar|purgado|diagnostico|regulacion|regular|ajuste|ajustar|enrayado|instalacion|instalar|reinstalacion|reemplazo|reemplazar|inflar|apriete|apretar|arreglo|arreglar|lubricacion|lubricar|cotizar|cotizacion|solucionar|mejorar|rectificar|rectificacion|probar)\M)',
    '|V', 'g');
  v_text := regexp_replace(v_text,
    '(?<!(de|del|los|en|revision|revisar|regulacion|regular|ajuste|ajustar|mantencion))\s+(?=cambio\M(?!\s+(traser|delanter|izq|der|por)))',
    '|V', 'g');

  for c in select s.chunk, s.n from regexp_split_to_table(v_text, '\|') with ordinality s(chunk, n) order by s.n loop
    v_tag := case when c.n = 1 then 'S' else left(c.chunk, 1) end;
    v_piece := btrim(case when c.n = 1 then c.chunk else substr(c.chunk, 2) end);
    -- Entre dos trozos con texto vale el corte más fuerte.
    v_break := case when 'S' in (v_break, v_tag) then 'S' when 'V' in (v_break, v_tag) then 'V' else 'W' end;
    continue when v_piece = '';

    -- Qué se pide: el primer verbo del trozo. «Cambio de cámara» y «cambio neumático»
    -- piden cambiar; «cambio trasero», «pata de cambio» y «los cambios» son piezas.
    v_own_kind := (
      select k.kind
        from (values
                ('change', '(\m(cambiar|cambie|reemplaz|repon|reposici|instal|reinstal|nuev[oa]s?\M|pinchad|cotiza|traer|traiga)|(?<!(de|del|los|en|revision|revisar|regulacion|regular|ajuste|ajustar|mantencion)\s)\mcambio\M(?!\s+(traser|delanter|izq|der|por)))'),
                ('service', '\m(manten|mantecion|limpi|lavad|lavar|lubric|centrad|centrar|enrayad|sangr|purg|ajust|agust|regul|arregl|infl|engras|parch|rectific|tensa|tension|apret|apriet|soluciona|mejorar)'),
                ('review', '\m(revis|chequ|problema|suena|sonido|ruido|chill|cruj|juego|soltura|suelt|salt|falla|diagnost|malfuncion|mal funcion|desviad[oa]s?\M|frenad|trabad|roce|roza)')
             ) k(kind, verb)
        cross join lateral (select substring(v_piece from k.verb) as hit) h
       where h.hit is not null
       order by position(h.hit in v_piece)
       limit 1);
    -- Un verbo suelto («cambio y revisión de cámara») vale para el trozo que sigue.
    if v_pending is not null and v_break <> 'S' and (v_own_kind is null
        or array_position(v_strength, v_pending) > array_position(v_strength, v_own_kind)) then
      v_own_kind := v_pending;
    end if;
    v_pending := null;
    -- Sin verbo, el del trozo anterior; lo que sigue a «diagnóstico completo» es algo que mirar.
    v_kind := coalesce(v_own_kind, case when v_last_kind = 'full' then 'review' else v_last_kind end, 'review');

    v_side := case
      when v_piece ~ '\m(ambos|ambas|las dos|los dos)\M' then 'both'
      when v_piece ~ '\m(traser[oa]s?|atras|posterior)\M' then 'rear'
      when v_piece ~ '\m(delanter[oa]s?|dalanter[oa]s?|adelante|frontal)\M' then 'front'
      when v_piece ~ '\m(frenos|camaras|ruedas|mazas|neumaticos|ejes|llantas|discos|aros)\M' then 'both'
      -- «Cambio de maza delantera más enrayado»: lo que sigue en el mismo pedido es del mismo lado.
      when v_break = 'W' then v_last_side
      else 'none' end;
    -- «Freno delantero con cambio de piola»: la piola es del freno.
    v_brakes := v_piece ~ '\mfreno'
      or (v_break = 'W' and v_last_brakes and v_piece !~ '(\mcambios\M|\mcambio\s+(traser|delanter)|\mde cambio\M)');

    v_full := v_piece ~ '\m(revis|chequ|diagnost|manten)\w*\s+(\w+\s+){0,5}bici';
    -- «Limpieza completa de la bicicleta [transmisión, marco y ruedas]»: lo que sigue sin
    -- verbo a una limpieza es lo que se limpia, no otro pedido.
    if v_own_kind is null and v_break <> 'V' and v_last_cleaning then
      v_last_kind := v_kind;
      v_last_side := v_side;
      v_break := null;
      continue;
    end if;
    v_cleaning := false;
    v_hit := false;
    for o in
      select m.*
        from (select p.*, count(*) filter (where not p.fallback) over () as solid
                from (values
                  (1, 'tube', 'tubes', 'Cámara', true, false, '\m(camaras?|tubos?|valvulas?)\M|\m(pinchad|parch|desinfl)', null, null),
                  (2, 'tubeless', 'tubes', 'Tubeless', true, false, '\m(tubular|tubeless|sellante)', null, null),
                  (3, 'tire', 'tires', 'Neumático', true, false, '\m(neumatic\w*|nuematic\w*|neuma|cubiertas?|forros?)\M|\minfl', null,
                       '\m(camaras?|tubos?|valvulas?)\M|\mdesinfl'),
                  (4, 'chain', 'chain', 'Cadena', false, false, '\mcadenas?\M', null, null),
                  (5, 'sprockets', 'sprockets', 'Piñón', false, false, '\m(pinon\w*|cassette|casete)\M', null, null),
                  (6, 'chainrings', 'chainrings', 'Volante', false, false, '\m(volantes?|platos?|coronas?|catalinas?|bielas?)\M', null, null),
                  (7, 'pads', 'brakes', 'Pastillas', true, false, '\m(pastillas?|patin\w*|zapatas?)\M', null, null),
                  (8, 'rotor', 'brakes', 'Disco de freno', true, false, '\m(discos?|rotor\w*)\M', null, '\madaptador'),
                  (9, 'caliper', 'brakes', 'Cáliper', true, false, '\mcaliper\w*', null, null),
                  (10, 'adapter', 'brakes', 'Adaptador de freno', true, false, '\madaptador\w*', '\m(disco|freno|rotor|caliper|\d{3}\s*mm)', null),
                  (11, 'brake_cables', 'brakes', 'Piolas de freno', true, false, '\m(piolas?|fundas?)\M', 'brakes', null),
                  (12, 'bleed', 'brakes', 'Sangrado de frenos', true, false, '\m(sangr|purg)\w*', null, null),
                  (13, 'lever', 'brakes', 'Manilla de freno', true, false, '\m(manetas?|manillas?)\M', null, '\mcambio'),
                  (14, 'brake', 'brakes', 'Freno', true, false, '\mfrenos?\M', null,
                       '\m(pastilla|patin|zapata|disco|rotor|caliper|piola|funda|sangr|purg|adaptador|manilla|maneta)'),
                  (15, 'bearing', 'hubs', 'Maza', true, false, '\m(mazas?|masas?|nucleos?)\M', null, null),
                  (16, 'axle', 'hubs', 'Eje', true, false, '\m(ejes?|golillas?)\M', null, '\meje de centro'),
                  (17, 'wheel', 'truing', 'Rueda', true, false, '\mllantas?\M|\menrayad\w*', null, null),
                  -- «Reponer rayos» pide rayos: el centrado va aparte.
                  (41, 'spokes', 'truing', 'Rayos', true, false, '\m(rayos?|radios?|niples?)\M', null, null),
                  (18, 'wheel', 'truing', 'Rueda', true, false, '\mcentr(ad|ar)\w*', null, '\m(discos?|rotor\w*)\M'),
                  -- «Rueda» y «aro» cuentan sólo si el trozo no nombra otra pieza: «cámara aro 26» es una cámara.
                  (19, 'wheel', 'truing', 'Rueda', true, true, '\m(ruedas?|aros?)\M', null, '\minfl'),
                  (20, 'bearing', 'headset', 'Dirección', false, false, '\m(direccion|cazoletas?)\M', null, null),
                  (21, 'bearing', 'bottom_bracket', 'Motor', false, false, '\m(motor|pedalier|eje de centro)', null, null),
                  (22, 'derailleur', 'shifting', 'Cambio trasero', false, false,
                       'pata de cambio|\mcambios?\s+traser|\mdesviador(es)?\M|\mdescarrilador', null, '\mdesviador\s+delanter'),
                  (23, 'front_derailleur', 'shifting', 'Cambio delantero', false, false, '\m(cambios?|desviador)\s+delanter', null, null),
                  (24, 'shifter', 'shifting', 'Manilla de cambio', false, false, '\m(shifters?|mandos?|manillas? de cambio)\M', null, null),
                  (25, 'cables', 'shifting', 'Piolas de cambio', false, false, '\m(piolas?|fundas?)\M', 'shifting', null),
                  (26, 'cables', 'shifting', 'Cambios', false, false,
                       '\m(los|de|en|revisar|revision|regulacion|regular|ajuste|ajustar|mantencion)\s+(ambos\s+|los\s+)?cambios?\M|^cambios$', null,
                       'pata de cambio|\mcambios?\s+(traser|delanter)|presupuesto de cambio'),
                  (27, 'drivetrain', 'drivetrain', 'Transmisión', false, false, '\mtransmision', null, '\m(limpi|lubric|lavad|lavar)'),
                  (28, 'drivetrain', 'drivetrain', 'Transmisión', false, false, '\mped[ae]le(ar|o)', '\m(ruido|sonido|cruj|suena|chill|salt|trab)', null),
                  (29, 'fork', 'suspension', 'Suspensión', false, false, '\m(horquilla|suspension|amortiguador|shock)', null, null),
                  (30, 'hanger', 'shifting', 'Postiza', false, false, '\m(postiza|colgador|patilla)', null, null),
                  (31, 'grips', 'cockpit', 'Puños', false, false, '\mpunos?\M', null, null),
                  (32, 'pedals', 'drivetrain', 'Pedales', false, false, '\mpedal(es)?\M', null, null),
                  (33, 'saddle', 'cockpit', 'Sillín', false, false, '\m(sillin|asiento)', null, null),
                  (34, 'seatpost', 'cockpit', 'Tija', false, false, '\m(tija|collerin|dropper)', null, null),
                  (35, 'stem', 'cockpit', 'Tee', false, false, '\m(tee|potencia)\M', null, null),
                  (36, 'handlebar', 'cockpit', 'Manubrio', false, false, '\mmanubrio', null, null),
                  (37, 'frame', 'frame', 'Cuadro', false, false, '\m(cuadros?|marco)\M', null, null),
                  (38, 'dirt', 'cleaning', 'Limpieza de transmisión', false, false, '\m(limpi|lavad|lavar|lubric)', null,
                       '\m(pinon|cassette|volante|corona|cadena)|\m(limpi|lavad|lavar)\w*\s+(\w+\s+)?(complet|general|profund|total)|\m(limpi|lavad|lavar)\w*\s+(\w+\s+){0,2}bici'),
                  (42, 'wash', 'cleaning', 'Limpieza general', false, false,
                       '\m(limpi|lavad|lavar)\w*\s+(\w+\s+)?(complet|general|profund|total)|\m(limpi|lavad|lavar)\w*\s+(\w+\s+){0,2}bici', null, null),
                  (39, 'build', 'assembly', 'Armado', false, false, '\marm(ado|ar)\M', null, null),
                  (40, 'accessory', 'accessories', 'Accesorio', false, false,
                       '\m(tapabarros?|luz|luces|parrilla|canasto|timbre|campanilla|candado|caramayola|portabotellas?|bombin|pata lateral|parador|espejo|portaequipajes?)\M',
                       null, null)
                ) p(n, k, part, name, sided, fallback, pat, req, excl)
               where v_piece ~ p.pat
                 and (p.req is null
                      or (p.req = 'brakes' and v_brakes) or (p.req = 'shifting' and not v_brakes)
                      or (p.req not in ('brakes', 'shifting') and v_piece ~ p.req))
                 and (p.excl is null or v_piece !~ p.excl)) m
       where not m.fallback or m.solid = 0
       order by m.n
    loop
      v_hit := true;
      -- El lado de cada pieza: «ambos frenos», «cáliper trasero», «trasera pinchada»;
      -- si la pieza no lo dice, el del trozo.
      v_part_side := 'none';
      if o.sided then
        v_after := substring(regexp_replace(v_piece, '^.*?(?:' || o.pat || ')', '') from '^\w*((?:\s+\S+){0,3})');
        v_part_side := case
          when v_piece ~ ('\m(ambos|ambas|las dos|los dos)\s+(\w+\s+)?(?:' || o.pat || ')') then 'both'
          else coalesce(
            (select case when t ~ '^(traser|atras|posterior)' then 'rear' when t ~ '^amb' then 'both' else 'front' end
               from substring(v_after from '\m(traser|atras|posterior|delanter|dalanter|adelante|frontal|ambos|ambas)') t
              where t is not null),
            case when v_piece ~ ('\m(traser|atras|posterior)\w*\s+(\w+\s+)?(?:' || o.pat || ')') then 'rear'
                 when v_piece ~ ('\m(delanter|dalanter|adelante|frontal)\w*\s+(\w+\s+)?(?:' || o.pat || ')') then 'front' end,
            v_side) end;
      end if;
      -- «Neumático nuevo» es un cambio, aunque el trozo empiece con otro verbo.
      v_part_kind := case when v_piece ~ ('(?:' || o.pat || ')\w*(\s+(traser|delanter)\w*|\s+\d\S*)?\s+nuev[oa]s?\M')
                          then 'change' else v_kind end;
      -- La misma pieza nombrada de nuevo es un solo asunto: gana el lado más preciso y
      -- el pedido más fuerte (cambio sobre servicio sobre revisión).
      v_at := null;
      for i in 1 .. coalesce(array_length(v_keys, 1), 0) loop
        if v_keys[i] = o.k || ':' || o.part
           and (v_sides[i] in (v_part_side, 'both', 'none') or v_part_side in ('both', 'none')) then
          v_at := i;
          exit;
        end if;
      end loop;
      if v_at is null then
        v_keys := array_append(v_keys, o.k || ':' || o.part);
        v_parts := array_append(v_parts, o.part::text);
        v_sides := array_append(v_sides, v_part_side);
        v_kinds := array_append(v_kinds, v_part_kind);
        v_names := array_append(v_names, o.name::text);
        v_saids := array_append(v_saids, v_piece);
      else
        if v_sides[v_at] = 'none' or v_part_side = 'both' then
          v_sides[v_at] := v_part_side;
        end if;
        if array_position(v_strength, v_part_kind) > array_position(v_strength, v_kinds[v_at]) then
          v_kinds[v_at] := v_part_kind;
        end if;
      end if;
      v_brakes := v_brakes or o.part = 'brakes';
      v_cleaning := v_cleaning or o.k in ('dirt', 'wash');
    end loop;

    -- «Diagnóstico completo» pide mirar todo, salvo que nombre la pieza: «revisión
    -- completa de la transmisión» es revisar la transmisión. «Dejarla funcional y
    -- segura», «restaurar» y «recuperar» también: que ande, revisando todo.
    if v_full or (not v_hit and (v_piece ~ '\mdi[a-z]{2,5}stic'
        or v_piece ~ '\m(revision|revisar|presupuesto|chequeo|mantencion|servicio)\s+(\w+\s+)?(complet|general|full|total)'
        or v_piece ~ '\m(funcional|restaur|recuper|reviv|segur[oa]\M|pueda pedalear|que ande|que funcione)')) then
      if not 'full' = any(v_keys) then
        v_keys := array_append(v_keys, 'full'::text);
        v_parts := array_append(v_parts, 'all'::text);
        v_sides := array_append(v_sides, 'none'::text);
        v_kinds := array_append(v_kinds, 'full'::text);
        v_names := array_append(v_names, 'Diagnóstico completo'::text);
        v_saids := array_append(v_saids, v_piece);
      end if;
      v_kind := 'full';
    elsif not v_hit and v_own_kind is not null then
      v_pending := v_own_kind;
    end if;

    v_last_kind := v_kind;
    v_last_side := v_side;
    v_last_brakes := v_brakes;
    v_last_cleaning := v_cleaning;
    v_break := null;
  end loop;

  return query
    select u.i::integer, u.k, u.p, u.s, u.kd, u.nm, u.sd
      from unnest(v_keys, v_parts, v_sides, v_kinds, v_names, v_saids) with ordinality u(k, p, s, kd, nm, sd, i);
end;
$function$;

-- Con qué se resuelve cada asunto pedido. `covers`: la categoría de un repuesto o servicio
-- que lo resuelve; `parts`: la parte de una línea (job_line_part_internal) que lo resuelve;
-- `said`: cómo se llama una línea que lo resuelve, escrita a mano o del catálogo.
create or replace function public.job_request_rules_internal()
returns table (key text, covers text, parts text[], said text)
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select * from (values
    ('tube:tubes', '/ ruedas / (camaras|cubre camara)', null::text[], '(camara|pinchaz|parch)'),
    ('tubeless:tubes', '/ ruedas / tubeless', null, '(tubeless|sellante|tubular)'),
    ('tire:tires', '/ ruedas / neumaticos', null, '(neumatic|cubierta)'),
    ('chain:chain', '/ transmision / (cadenas|missinglink|kits)', array['chain', 'cleaning'], '\mcadena'),
    ('sprockets:sprockets', '/ transmision / (pinones|kits)', array['sprockets', 'cleaning'], '(pinon|cassette)'),
    ('chainrings:chainrings', '/ transmision / (volantes|bielas|platos)', array['cleaning'], '(volante|biela|\mplato|corona)'),
    ('pads:brakes', '/ frenos / (pastillas|v-brake / (gomas|herraduras))', null, '(pastilla|\mpatin|zapata)'),
    ('rotor:brakes', '/ frenos / (rotor|rotores)', null, '(\mdisco|rotor)'),
    ('caliper:brakes', '/ frenos / (calipers|frenos hidraulicos)', null, 'caliper'),
    ('adapter:brakes', '/ frenos / adaptadores', null, 'adaptador'),
    ('brake_cables:brakes', '(fundas y piolas|cables y fundas|/ noodles)', null, '(piola|funda)'),
    ('bleed:brakes', '(liquido frenos|frenos hidraulicos)', null, '(purg|sangr)'),
    ('lever:brakes', '/ frenos / manillas', null, '(manilla|maneta)'),
    ('brake:brakes', '/ frenos', array['brakes'], '(fren|pastilla|\mpatin|caliper)'),
    ('bearing:hubs', '/ ruedas / (mazas|rodamientos)', array['hubs'], '(maza|nucleo|rodamiento)'),
    ('axle:hubs', '/ ruedas / mazas / ejes', array['hubs'], '(\meje|\mcono)'),
    ('wheel:truing', '/ ruedas / llantas', array['truing'], '(centrad|enrayad|llanta)'),
    ('spokes:truing', '/ ruedas / (rayos|niples|agujas)', null, '(\mrayo|\mradio|\mniple)'),
    ('bearing:headset', '/ direccion / (juego|arana|espaciador)', array['headset'], 'direccion'),
    ('bearing:bottom_bracket', '/ motor', array['bottom_bracket'], '(\mmotor|pedalier)'),
    ('derailleur:shifting', '/ desviadores / desviador trasero', array['shifting'], '(desviador|cambio trasero|pata de cambio)'),
    ('front_derailleur:shifting', '/ desviadores / desviadores delanteros', array['shifting'], '(desviador delantero|cambio delantero)'),
    ('shifter:shifting', '/ cambios / shifters', array['shifting'], '(shifter|manilla de cambio|\mmando)'),
    ('cables:shifting', '/ fundas y piolas', array['shifting'], '(piola|funda)'),
    ('hanger:shifting', '/ cambios / postiza', null, 'postiza'),
    ('drivetrain:drivetrain', '/ transmision', array['chain', 'sprockets', 'shifting', 'cleaning'],
       '(transmision|\mcadena|pinon|cassette|volante)'),
    ('fork:suspension', '(/ suspension|/ direccion / horquillas)', array['suspension'], '(horquilla|suspension|amortiguador|shock)'),
    ('dirt:cleaning', '/ limpieza', array['cleaning'], '(limpi|lubric|lavad|oxido)'),
    ('wash:cleaning', '/ limpieza', array['cleaning'], '(limpi|lavad)'),
    ('grips:cockpit', '/ punos', null, '\mpuno'),
    ('pedals:drivetrain', '/ pedal', null, '\mpedal'),
    ('saddle:cockpit', '/ asientos / (asiento|cubre)', null, '(sillin|asiento)'),
    ('seatpost:cockpit', '/ asientos / (postes|collerin|adaptadores)', null, '(\mtija|collerin|poste|dropper)'),
    ('stem:cockpit', '/ direccion / tee', null, '(\mtee\M|potencia)'),
    ('handlebar:cockpit', '/ direccion / manubrios', null, 'manubrio'),
    ('frame:frame', '/ cuadros', null, '\mcuadro'),
    ('build:assembly', null, null, '\marmado'),
    ('accessory:accessories', '^accesorios', null, null)
  ) rule(key, covers, parts, said)
$$;

revoke all on function public.job_request_rules_internal() from public, anon, authenticated, service_role;

-- Lo pedido que las líneas no traen, junto por cosa como los vacíos de la hoja: los dos
-- frenos, una fila. `p_lines` son las líneas ya clasificadas por job_gap_lines_internal.
create or replace function public.job_request_gaps_internal(p_request text, p_sheet jsonb, p_rim boolean, p_lines jsonb)
returns table (ord integer, key text, name text, detail text, reason text, side text, quantity integer,
  service boolean, search text, part text)
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with lines as (
    select line.*
      from jsonb_to_recordset(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end)
             as line(path text, part text, whole boolean, service boolean, side text, name text)
  ), sheet as (
    select ask.key, ask.part, ask.side, ask.seen, ask.reason
      from public.job_sheet_asks_internal(p_sheet, p_rim) ask
  ), asked as (
    -- «Los dos» son dos asuntos: un freno arreglado no resuelve el otro.
    select ask.ord, ask.key, ask.part, ask.kind, ask.name, one.side
      from public.job_request_asks_internal(p_request) ask
      cross join lateral unnest(case when ask.side = 'both' then array['front', 'rear'] else array[ask.side] end) one(side)
  ), missing as (
    select asked.*
      from asked
      left join public.job_request_rules_internal() rule on rule.key = asked.key
     where case when asked.kind = 'full'
             then not exists (select 1 from sheet where sheet.seen)
              and not exists (select 1 from lines where coalesce(lines.service, false) or coalesce(lines.whole, false))
           else not exists (
                  select 1 from lines
                   where (asked.side = 'none' or coalesce(lines.side, 'none') not in ('front', 'rear')
                          or lines.side = asked.side)
                     and (coalesce(lines.path ~ rule.covers, false)
                          -- Un cambio lo resuelve la pieza o una línea que la cambia: «Mantención de
                          -- maza» no cambia la maza.
                          or (coalesce(lines.name ~ rule.said, false)
                              and (asked.kind <> 'change' or not coalesce(lines.service, false)
                                   or lines.name ~ '(cambio|reemplaz|instalac|reposic|repon)'))
                          or (asked.kind <> 'change'
                              and (coalesce(lines.whole, false) or coalesce(lines.part = any (rule.parts), false)))))
            -- Lo que se pidió revisar y la hoja ya miró: cualquier cosa de esa parte, en su lado
            -- («revisión de frenos» con el desgaste de las pastillas anotado).
            and not (asked.kind = 'review' and exists (
                  select 1 from sheet
                   where sheet.seen
                     and (sheet.key = asked.key or sheet.part = asked.part
                          or (asked.part = 'drivetrain' and sheet.part in ('chain', 'sprockets', 'chainrings', 'shifting', 'cleaning')))
                     and (asked.side = 'none' or sheet.side in ('none', asked.side))))
            -- Si la hoja dice algo de esa pieza, el aviso es el de la hoja: uno solo.
            and not exists (
                  select 1 from sheet
                   where sheet.key = asked.key and sheet.reason is not null
                     and (asked.side = 'none' or sheet.side in ('none', asked.side)))
           end
  )
  select min(missing.ord), missing.key, min(missing.name),
         case when count(*) = 2 then 'Adelante y atrás'
              when min(missing.side) = 'front' then 'Adelante'
              when min(missing.side) = 'rear' then 'Atrás' end,
         case min(missing.kind)
           when 'change' then 'Cambio pedido' when 'service' then 'Servicio pedido'
           when 'full' then 'Pedido' else 'Revisión pedida' end,
         case when count(*) = 1 then min(missing.side) else 'none' end,
         count(*)::integer,
         bool_and(missing.kind <> 'change'),
         translate(lower(min(missing.name)), 'áéíóúüñ', 'aeiouun'),
         min(missing.part)
    from missing
   group by missing.key
   order by 1
$$;

revoke all on function public.job_request_gaps_internal(text, jsonb, boolean, jsonb) from public, anon, authenticated, service_role;

comment on function public.job_request_gaps_internal(text, jsonb, boolean, jsonb) is
  'Lo que pidió el cliente y ninguna línea resuelve, junto por cosa. En sombra: ninguna pantalla la lee (20261218170000).';

-- Lo pedido que no traen las líneas guardadas de unos trabajos. Con `p_later`, para saber
-- qué se llevó la bici sin hacer: tampoco cuenta lo que se hizo en un trabajo posterior.
-- Las mismas líneas y el mismo «No hace falta» que los vacíos de la hoja.
create or replace function public.job_request_gaps_saved_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean default false)
returns table (job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text,
  side text, quantity integer, service boolean, search text, part text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with asked as materialized (
    select job_bike.id, job_bike.job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id,
           coalesce(nullif(btrim(job_bike.work_requested), ''), job.client_request) as request,
           job_bike.diagnosis_sheet_data as data, job.created_at
      from public.mechanic_job_bikes job_bike
      join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = job_bike.tenant_id
     where job_bike.tenant_id = p_tenant_id
       and job_bike.job_id = any (p_job_ids)
       and nullif(btrim(coalesce(nullif(btrim(job_bike.work_requested), ''), job.client_request)), '') is not null
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
  ), after as materialized (
    -- Los trabajos que vinieron después, para la misma bici.
    select asked.id as asked_id, job.id as job_id, job_bike.id as job_bike_id
      from asked
      join public.mechanic_job_bikes job_bike
        on p_later and job_bike.tenant_id = p_tenant_id and job_bike.bike_id = asked.bike_id and job_bike.job_id <> asked.job_id
      join public.mechanic_jobs job
        on job.id = job_bike.job_id and job.deleted_at is null and job.created_at > asked.created_at
  ), lines as materialized (
    select asked.id as asked_id, public.job_gap_lines_internal(p_tenant_id, (
             select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                      'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
               from public.mechanic_job_items item
              where item.tenant_id = p_tenant_id
                and (item.job_id = asked.job_id and (item.job_bike_id is null or item.job_bike_id = asked.id)
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
                and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_id = asked.job_id and (gone.job_bike_id is null or gone.job_bike_id = asked.id)
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = gone.job_id
                              and (gone.job_bike_id is null or gone.job_bike_id = after.job_bike_id))))) as list
      from asked
  )
  select asked.job_id, asked.id, asked.bike_id, gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity,
         gap.service, gap.search, gap.part
    from asked
    join lines on lines.asked_id = asked.id
    cross join lateral public.job_request_gaps_internal(
      asked.request, asked.data, public.job_bike_has_rim_brakes_internal(p_tenant_id, asked.bike_id, lines.list, asked.data),
      lines.list) gap
   where not exists (
           select 1 from public.mechanic_job_declined_items mark
            where mark.tenant_id = p_tenant_id
              and mark.operation_key = 'gap:' || asked.id || ':' || gap.key
              and mark.dismissed_at is not null
              and mark.note = gap.reason)
$$;

revoke all on function public.job_request_gaps_saved_internal(uuid, uuid[], boolean) from public, anon, authenticated, service_role;

-- Una cámara calza por aro, igual que el neumático: «CAMARA 29 X 1.75/2.35», «700 x 38/45c».
do $fits$
declare
  v_def text := pg_get_functiondef('public.job_option_fits_internal(text,text,jsonb)'::regprocedure);
  v_was constant text := $a$    when p_key = 'tire:tires' then case read.wheel$a$;
  v_now constant text := $b$    when p_key in ('tire:tires', 'tube:tubes') then case read.wheel$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'job_option_fits_internal no tiene la regla del neumático que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$fits$;

-- Las opciones de lo pedido que la hoja no tiene (una cámara, un eje, unos puños): la pieza,
-- de su categoría. Lo que la hoja tiene sigue igual.
do $options$
declare
  v_def text := pg_get_functiondef('public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric)'::regprocedure);
  v_was constant text := $a$  ), ask as (
    select ask.part, ask.service, ask.covers
      from public.job_sheet_asks_internal('{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
     where ask.key = p_key
     limit 1
  ), bike as ($a$;
  v_now constant text := $b$  ), ask as (
    select found.part, found.service, found.covers
      from (select ask.part, ask.service, ask.covers, 1 as source
              from public.job_sheet_asks_internal('{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
             where ask.key = p_key
            union all
            select split_part(rule.key, ':', 2), false, rule.covers, 2
              from public.job_request_rules_internal() rule
             where rule.key = p_key and rule.covers is not null) found
     order by found.source
     limit 1
  ), bike as ($b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'job_diagnosis_gap_options_v1 no tiene la lectura de la hoja que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$options$;

revoke all on function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric) from public, anon, service_role;
grant execute on function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric) to authenticated;

notify pgrst, 'reload schema';

commit;
