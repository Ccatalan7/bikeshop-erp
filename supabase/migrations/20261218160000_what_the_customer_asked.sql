-- Lo que pidió el cliente, leído en asuntos (2026-12-18).
--
-- Al recibir una bici, «Pide» queda escrito a mano: «CAMBIO DE CAMARA TRASERA»,
-- «REVISIÓN DE MAZA TRASERA POR JUEGO. REVISIÓN DE FRENO DELANTERO», «DIAGNÓSTICO
-- COMPLETO». Para que el ERP prepare la revisión y el presupuesto desde la
-- recepción, sin esperar a que alguien arme las líneas, primero tiene que saber qué
-- se pidió. Esta regla lo lee sin IA: parte el texto en trozos («+», «.», «,», « y »,
-- « mas »…), y de cada trozo saca
--   * qué se pide (`kind`): `full` (diagnóstico o revisión completa), `change`
--     (cambiar, reponer, instalar), `service` (mantención, limpieza, centrado,
--     regulación, sangrado) o `review` (revisar, ruido, juego); un trozo sin verbo
--     hereda el del anterior («revisión de transmisión y freno delantero»);
--   * de qué pieza (`key` y `part`, las mismas claves de `job_sheet_asks_internal`
--     cuando la pieza está en la hoja: `pads:brakes`, `chain:chain`,
--     `bearing:hubs`…; las que la hoja no tiene llevan clave propia: `tube:tubes`,
--     `axle:hubs`, `grips:cockpit`…);
--   * de qué lado (`front`, `rear`, `both` o `none` si no lo dice).
-- El lado sale de la pieza («cáliper trasero», «ambos frenos», «trasera pinchada»),
-- si no del trozo, y lo que sigue unido por «y», «,» o «más» conserva el del anterior
-- («cambio de maza delantera más enrayado»). La misma pieza nombrada dos veces es un
-- asunto, con el lado más preciso y el pedido más fuerte.
-- Medido con los 492 pedidos del taller antes de publicarla: 8 quedan sin asunto
-- (teléfonos, «guardar bici», «embalaje»). Lo que no entiende no lo inventa: sin
-- pieza reconocida, el trozo no da asunto.

begin;

set local lock_timeout = '5s';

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
                  (17, 'wheel', 'truing', 'Rueda', true, false, '\m(llantas?|rayos?|radios?)\M|\menrayad\w*', null, null),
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
                       '\m(pinon|cassette|volante|corona|cadena)'),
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
    v_break := null;
  end loop;

  return query
    select u.i::integer, u.k, u.p, u.s, u.kd, u.nm, u.sd
      from unnest(v_keys, v_parts, v_sides, v_kinds, v_names, v_saids) with ordinality u(k, p, s, kd, nm, sd, i);
end;
$function$;

revoke all on function public.job_request_asks_internal(text) from public, anon, authenticated, service_role;

comment on function public.job_request_asks_internal(text) is
  'Lo que pidió el cliente, en asuntos: pieza (clave de la hoja cuando existe), lado y si es cambio, servicio, revisión o diagnóstico completo. Sin IA (20261218160000).';

commit;
