-- R-135 · El intérprete del pedido compila sólo lo que necesita (2026-12-19).
--
-- «Hoy» lee lo que pidió cada cliente para avisar lo que el presupuesto no lleva. Interpretar un
-- pedido de 49 letras costaba 9,8 ms, y 13 pedidos eran 171 de los 655 ms de la pantalla. La
-- función prueba más de 70 expresiones regulares por trozo, y PostgreSQL guarda compiladas sólo
-- las últimas 32 de cada conexión: al recorrerlas en ronda siempre llegaba a una recién botada y
-- la compilaba de nuevo, 0,08 ms contra 0,002 (lo sospechó GPT y se midió).
--
-- Cada expresión corre ahora sólo si el trozo trae alguna de las raíces que exige («freno»,
-- «camara», «tubo»…), que se buscan como texto. Las reglas no cambian. Una regla nueva lleva una
-- raíz por cada alternativa de su expresión: sin ella, esa alternativa no se mira nunca.
-- Comparado con la versión anterior: 22.100 frases generadas de cada alternativa y 2.627 textos
-- reales, iguales; y quitando las 213 raíces de a una, la comparación las descubre todas.
-- Prueba: supabase/tests/the_request_compiles_only_what_it_needs.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219052000_the_request_compiles_only_what_it_needs.sql

begin;

set local lock_timeout = '5s';

-- La versión de hoy, o la que deja este archivo: así se puede completar un despliegue a medias.
do $guard$
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = 'public.job_request_asks_internal(text)'::regprocedure)
     not in ('cd72fe9ba441e3d0ed760eb71d4f08ef', 'bc9eee7b79e7568339d7a0ec0608dc5b') then
    raise exception 'job_request_asks_internal changed since 2026-12-19, review before patching';
  end if;
end;
$guard$;

do $keep$
begin
  execute replace(pg_get_functiondef('public.job_request_asks_internal(text)'::regprocedure),
    'CREATE OR REPLACE FUNCTION public.job_request_asks_internal(', 'CREATE FUNCTION pg_temp.asks_before(');
end;
$keep$;

CREATE OR REPLACE FUNCTION public.job_request_asks_internal(p_text text)
 RETURNS TABLE(ord integer, key text, part text, side text, kind text, name text, said text)
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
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
  v_sided boolean;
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

  -- Cada expresión corre sólo si el texto trae alguna de las raíces que exige (R-135). PostgreSQL
  -- guarda 32 expresiones compiladas por conexión y aquí hay más de 70: recorrerlas todas las
  -- compilaba de nuevo cada vez, 0,08 ms contra 0,002. Una raíz va por cada alternativa; la
  -- prueba genera ejemplos de todas (`the_request_compiles_only_what_it_needs.sql`).
  if v_text like any (array['%delanter%', '%traser%']) then
    v_text := regexp_replace(v_text,
      '\m(delanter|traser)[oa]s?\s+y\s+(el\s+|la\s+|los\s+|las\s+)?(delanter|traser)[oa]s?\M', 'ambas', 'g');
  end if;
  if v_text like any (array['%disco%', '%hidraulic%', '%mecanic%', '%brake%']) and strpos(v_text, 'freno') > 0 then
    v_text := regexp_replace(v_text, '\m(frenos?)\s+(de\s+)?(disco|hidraulic\w*|mecanic\w*|v-?brakes?)\M', '\1', 'g');
    -- «Freno delantero [disco]»: el tipo entre paréntesis tampoco pide revisar el disco.
    v_text := regexp_replace(v_text,
      '\m(frenos?(\s+(delanter|traser)[oa]s?)?)\s*[\[(]\s*(disco|hidraulic\w*|mecanic\w*|v-?brakes?)\s*[\])]', '\1', 'g');
  end if;
  -- Cortes: «|S» separa pedidos («+», «.», «;», salto de línea); «|W», partes de un
  -- mismo pedido («,», «/», corchetes, « y », « más », « con »); «|V», un verbo que
  -- empieza otro pedido sin puntuación («… POR JUEGO REVISIÓN DE FRENO …»).
  if translate(v_text, E'+.;\n\r', '') <> v_text then
    v_text := regexp_replace(v_text, '\s*[+.;\n\r]+\s*', '|S', 'g');
  end if;
  if translate(v_text, ',:[]()"/{}', '') <> v_text then
    v_text := regexp_replace(v_text, '\s*[,:\[\]()"/{}]+\s*', '|W', 'g');
  end if;
  v_text := regexp_replace(v_text, '\s+(y|mas|e|con|o)\s+', '|W', 'g');
  v_text := regexp_replace(v_text,
    '\s+(?=(revision|revisar|cambio de|cambiar|mantencion|mantecion|mantener|limpieza|limpiar|centrado|centrar|reposicion|reponer|sangrar|sangrado|purgar|purgado|diagnostico|regulacion|regular|ajuste|ajustar|enrayado|instalacion|instalar|reinstalacion|reemplazo|reemplazar|inflar|apriete|apretar|arreglo|arreglar|lubricacion|lubricar|cotizar|cotizacion|solucionar|mejorar|rectificar|rectificacion|probar)\M)',
    '|V', 'g');
  if strpos(v_text, 'cambio') > 0 then
    v_text := regexp_replace(v_text,
      '(?<!(de|del|los|en|revision|revisar|regulacion|regular|ajuste|ajustar|mantencion))\s+(?=cambio\M(?!\s+(traser|delanter|izq|der|por)))',
      '|V', 'g');
  end if;

  for c in select s.chunk, s.n from string_to_table(v_text, '|') with ordinality s(chunk, n) order by s.n loop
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
                ('change', '(\m(cambiar|cambie|reemplaz|repon|reposici|instal|reinstal|nuev[oa]s?\M|pinchad|cotiza|traer|traiga)|(?<!(de|del|los|en|revision|revisar|regulacion|regular|ajuste|ajustar|mantencion)\s)\mcambio\M(?!\s+(traser|delanter|izq|der|por)))',
                 array['%cambi%', '%reemplaz%', '%repon%', '%reposici%', '%instal%', '%nuev%', '%pinchad%', '%cotiza%', '%traer%', '%traiga%']),
                ('service', '\m(manten|mantecion|limpi|lavad|lavar|lubric|centrad|centrar|enrayad|sangr|purg|ajust|agust|regul|arregl|infl|engras|parch|rectific|tensa|tension|apret|apriet|soluciona|mejorar)',
                 array['%manten%', '%mantecion%', '%limpi%', '%lavad%', '%lavar%', '%lubric%', '%centrad%', '%centrar%', '%enrayad%', '%sangr%', '%purg%', '%ajust%', '%agust%', '%regul%', '%arregl%', '%infl%', '%engras%', '%parch%', '%rectific%', '%tensa%', '%tension%', '%apret%', '%apriet%', '%soluciona%', '%mejorar%']),
                ('review', '\m(revis|chequ|problema|suena|sonido|ruido|chill|cruj|juego|soltura|suelt|salt|falla|diagnost|malfuncion|mal funcion|desviad[oa]s?\M|frenad|trabad|roce|roza)',
                 array['%revis%', '%chequ%', '%problema%', '%suena%', '%sonido%', '%ruido%', '%chill%', '%cruj%', '%juego%', '%soltura%', '%suelt%', '%salt%', '%falla%', '%diagnost%', '%malfuncion%', '%mal funcion%', '%desviad%', '%frenad%', '%trabad%', '%roce%', '%roza%'])
             ) k(kind, verb, roots)
        cross join lateral (select case when v_piece like any (k.roots) then substring(v_piece from k.verb) end as hit) h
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

    v_sided := v_piece like any (array['%ambos%', '%ambas%', '%las dos%', '%los dos%', '%traser%', '%atras%',
      '%posterior%', '%delanter%', '%dalanter%', '%adelante%', '%frontal%']);
    v_side := case
      when v_sided and v_piece ~ '\m(ambos|ambas|las dos|los dos)\M' then 'both'
      when v_sided and v_piece ~ '\m(traser[oa]s?|atras|posterior)\M' then 'rear'
      when v_sided and v_piece ~ '\m(delanter[oa]s?|dalanter[oa]s?|adelante|frontal)\M' then 'front'
      when v_piece like any (array['%frenos%', '%camaras%', '%ruedas%', '%mazas%', '%neumaticos%', '%ejes%', '%llantas%', '%discos%', '%aros%'])
        and v_piece ~ '\m(frenos|camaras|ruedas|mazas|neumaticos|ejes|llantas|discos|aros)\M' then 'both'
      -- «Cambio de maza delantera más enrayado»: lo que sigue en el mismo pedido es del mismo lado.
      when v_break = 'W' then v_last_side
      else 'none' end;
    -- «Freno delantero con cambio de piola»: la piola es del freno.
    v_brakes := (strpos(v_piece, 'freno') > 0 and v_piece ~ '\mfreno')
      or (v_break = 'W' and v_last_brakes and (strpos(v_piece, 'cambio') = 0 or v_piece !~ '(\mcambios\M|\mcambio\s+(traser|delanter)|\mde cambio\M)'));

    v_full := strpos(v_piece, 'bici') > 0 and v_piece ~ '\m(revis|chequ|diagnost|manten)\w*\s+(\w+\s+){0,5}bici';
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
                  (1, 'tube', 'tubes', 'Cámara', true, false, '\m(camaras?|tubos?|valvulas?)\M|\m(pinchad|parch|desinfl)', null, null,
                       array['%camara%', '%tubo%', '%valvula%', '%pinchad%', '%parch%', '%desinfl%']),
                  (2, 'tubeless', 'tubes', 'Tubeless', true, false, '\m(tubular|tubeless|sellante)', null, null,
                       array['%tubular%', '%tubeless%', '%sellante%']),
                  (3, 'tire', 'tires', 'Neumático', true, false, '\m(neumatic\w*|nuematic\w*|neuma|cubiertas?|forros?)\M|\minfl', null,
                       '\m(camaras?|tubos?|valvulas?)\M|\mdesinfl',
                       array['%neuma%', '%nuematic%', '%cubierta%', '%forro%', '%infl%']),
                  (4, 'chain', 'chain', 'Cadena', false, false, '\mcadenas?\M', null, null,
                       array['%cadena%']),
                  (5, 'sprockets', 'sprockets', 'Piñón', false, false, '\m(pinon\w*|cassette|casete)\M', null, null,
                       array['%pinon%', '%cassette%', '%casete%']),
                  (6, 'chainrings', 'chainrings', 'Volante', false, false, '\m(volantes?|platos?|coronas?|catalinas?|bielas?)\M', null, null,
                       array['%volante%', '%plato%', '%corona%', '%catalina%', '%biela%']),
                  (7, 'pads', 'brakes', 'Pastillas', true, false, '\m(pastillas?|patin\w*|zapatas?)\M', null, null,
                       array['%pastilla%', '%patin%', '%zapata%']),
                  (8, 'rotor', 'brakes', 'Disco de freno', true, false, '\m(discos?|rotor\w*)\M', null, '\madaptador',
                       array['%disco%', '%rotor%']),
                  (9, 'caliper', 'brakes', 'Cáliper', true, false, '\mcaliper\w*', null, null,
                       array['%caliper%']),
                  (10, 'adapter', 'brakes', 'Adaptador de freno', true, false, '\madaptador\w*', '\m(disco|freno|rotor|caliper|\d{3}\s*mm)', null,
                       array['%adaptador%']),
                  (11, 'brake_cables', 'brakes', 'Piolas de freno', true, false, '\m(piolas?|fundas?)\M', 'brakes', null,
                       array['%piola%', '%funda%']),
                  (12, 'bleed', 'brakes', 'Sangrado de frenos', true, false, '\m(sangr|purg)\w*', null, null,
                       array['%sangr%', '%purg%']),
                  (13, 'lever', 'brakes', 'Manilla de freno', true, false, '\m(manetas?|manillas?)\M', null, '\mcambio',
                       array['%maneta%', '%manilla%']),
                  (14, 'brake', 'brakes', 'Freno', true, false, '\mfrenos?\M', null,
                       '\m(pastilla|patin|zapata|disco|rotor|caliper|piola|funda|sangr|purg|adaptador|manilla|maneta)',
                       array['%freno%']),
                  (15, 'bearing', 'hubs', 'Maza', true, false, '\m(mazas?|masas?|nucleos?)\M', null, null,
                       array['%maza%', '%masa%', '%nucleo%']),
                  (16, 'axle', 'hubs', 'Eje', true, false, '\m(ejes?|golillas?)\M', null, '\meje de centro',
                       array['%eje%', '%golilla%']),
                  (17, 'wheel', 'truing', 'Rueda', true, false, '\mllantas?\M|\menrayad\w*', null, null,
                       array['%llanta%', '%enrayad%']),
                  -- «Reponer rayos» pide rayos: el centrado va aparte.
                  (41, 'spokes', 'truing', 'Rayos', true, false, '\m(rayos?|radios?|niples?)\M', null, null,
                       array['%rayo%', '%radio%', '%niple%']),
                  (18, 'wheel', 'truing', 'Rueda', true, false, '\mcentr(ad|ar)\w*', null, '\m(discos?|rotor\w*)\M',
                       array['%centrad%', '%centrar%']),
                  -- «Rueda» y «aro» cuentan sólo si el trozo no nombra otra pieza: «cámara aro 26» es una cámara.
                  (19, 'wheel', 'truing', 'Rueda', true, true, '\m(ruedas?|aros?)\M', null, '\minfl',
                       array['%rueda%', '%aro%']),
                  (20, 'bearing', 'headset', 'Dirección', false, false, '\m(direccion|cazoletas?)\M', null, null,
                       array['%direccion%', '%cazoleta%']),
                  (21, 'bearing', 'bottom_bracket', 'Motor', false, false, '\m(motor|pedalier|eje de centro)', null, null,
                       array['%motor%', '%pedalier%', '%eje de centro%']),
                  (22, 'derailleur', 'shifting', 'Cambio trasero', false, false,
                       'pata de cambio|\mcambios?\s+traser|\mdesviador(es)?\M|\mdescarrilador', null, '\mdesviador\s+delanter',
                       array['%cambio%', '%desviador%', '%descarrilador%']),
                  (23, 'front_derailleur', 'shifting', 'Cambio delantero', false, false, '\m(cambios?|desviador)\s+delanter', null, null,
                       array['%delanter%']),
                  (24, 'shifter', 'shifting', 'Manilla de cambio', false, false, '\m(shifters?|mandos?|manillas? de cambio)\M', null, null,
                       array['%shifter%', '%mando%', '%manilla%']),
                  (25, 'cables', 'shifting', 'Piolas de cambio', false, false, '\m(piolas?|fundas?)\M', 'shifting', null,
                       array['%piola%', '%funda%']),
                  (26, 'cables', 'shifting', 'Cambios', false, false,
                       '\m(los|de|en|revisar|revision|regulacion|regular|ajuste|ajustar|mantencion)\s+(ambos\s+|los\s+)?cambios?\M|^cambios$', null,
                       'pata de cambio|\mcambios?\s+(traser|delanter)|presupuesto de cambio',
                       array['%cambio%']),
                  (27, 'drivetrain', 'drivetrain', 'Transmisión', false, false, '\mtransmision', null, '\m(limpi|lubric|lavad|lavar)',
                       array['%transmision%']),
                  (28, 'drivetrain', 'drivetrain', 'Transmisión', false, false, '\mped[ae]le(ar|o)', '\m(ruido|sonido|cruj|suena|chill|salt|trab)', null,
                       array['%pedale%', '%pedele%']),
                  (29, 'fork', 'suspension', 'Suspensión', false, false, '\m(horquilla|suspension|amortiguador|shock)', null, null,
                       array['%horquilla%', '%suspension%', '%amortiguador%', '%shock%']),
                  (30, 'hanger', 'shifting', 'Postiza', false, false, '\m(postiza|colgador|patilla)', null, null,
                       array['%postiza%', '%colgador%', '%patilla%']),
                  (31, 'grips', 'cockpit', 'Puños', false, false, '\mpunos?\M', null, null,
                       array['%puno%']),
                  (32, 'pedals', 'drivetrain', 'Pedales', false, false, '\mpedal(es)?\M', null, null,
                       array['%pedal%']),
                  (33, 'saddle', 'cockpit', 'Sillín', false, false, '\m(sillin|asiento)', null, null,
                       array['%sillin%', '%asiento%']),
                  (34, 'seatpost', 'cockpit', 'Tija', false, false, '\m(tija|collerin|dropper)', null, null,
                       array['%tija%', '%collerin%', '%dropper%']),
                  (35, 'stem', 'cockpit', 'Tee', false, false, '\m(tee|potencia)\M', null, null,
                       array['%tee%', '%potencia%']),
                  (36, 'handlebar', 'cockpit', 'Manubrio', false, false, '\mmanubrio', null, null,
                       array['%manubrio%']),
                  (37, 'frame', 'frame', 'Cuadro', false, false, '\m(cuadros?|marco)\M', null, null,
                       array['%cuadro%', '%marco%']),
                  (38, 'dirt', 'cleaning', 'Limpieza de transmisión', false, false, '\m(limpi|lavad|lavar|lubric)', null,
                       '\m(pinon|cassette|volante|corona|cadena)|\m(limpi|lavad|lavar)\w*\s+(\w+\s+)?(complet|general|profund|total)|\m(limpi|lavad|lavar)\w*\s+(\w+\s+){0,2}bici',
                       array['%limpi%', '%lavad%', '%lavar%', '%lubric%']),
                  (42, 'wash', 'cleaning', 'Limpieza general', false, false,
                       '\m(limpi|lavad|lavar)\w*\s+(\w+\s+)?(complet|general|profund|total)|\m(limpi|lavad|lavar)\w*\s+(\w+\s+){0,2}bici', null, null,
                       array['%limpi%', '%lavad%', '%lavar%']),
                  (39, 'build', 'assembly', 'Armado', false, false, '\marm(ado|ar)\M', null, null,
                       array['%armado%', '%armar%']),
                  (40, 'accessory', 'accessories', 'Accesorio', false, false,
                       '\m(tapabarros?|luz|luces|parrilla|canasto|timbre|campanilla|candado|caramayola|portabotellas?|bombin|pata lateral|parador|espejo|portaequipajes?)\M',
                       null, null,
                       array['%tapabarro%', '%luz%', '%luces%', '%parrilla%', '%canasto%', '%timbre%', '%campanilla%', '%candado%', '%caramayola%', '%portabotella%', '%bombin%', '%pata lateral%', '%parador%', '%espejo%', '%portaequipaje%'])
                ) p(n, k, part, name, sided, fallback, pat, req, excl, roots)
               where case when v_piece like any (p.roots) then
                       v_piece ~ p.pat
                       and (p.req is null
                            or (p.req = 'brakes' and v_brakes) or (p.req = 'shifting' and not v_brakes)
                            or (p.req not in ('brakes', 'shifting') and v_piece ~ p.req))
                       and (p.excl is null or v_piece !~ p.excl)
                     else false end) m
       where not m.fallback or m.solid = 0
       order by m.n
    loop
      v_hit := true;
      -- El lado de cada pieza: «ambos frenos», «cáliper trasero», «trasera pinchada»;
      -- si la pieza no lo dice, el del trozo.
      v_part_side := 'none';
      if o.sided and not v_sided then
        -- Sin palabra de lado en el trozo, vale el del trozo.
        v_part_side := v_side;
      elsif o.sided then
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
      v_part_kind := case when strpos(v_piece, 'nuev') > 0 and v_piece ~ ('(?:' || o.pat || ')\w*(\s+(traser|delanter)\w*|\s+\d\S*)?\s+nuev[oa]s?\M')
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
    if v_full or (not v_hit and ((strpos(v_piece, 'stic') > 0 and v_piece ~ '\mdi[a-z]{2,5}stic')
        or (v_piece like any (array['%complet%', '%general%', '%full%', '%total%'])
            and v_piece ~ '\m(revision|revisar|presupuesto|chequeo|mantencion|servicio)\s+(\w+\s+)?(complet|general|full|total)')
        or (v_piece like any (array['%funcional%', '%restaur%', '%recuper%', '%reviv%', '%segur%', '%pueda pedalear%', '%que ande%', '%que funcione%'])
            and v_piece ~ '\m(funcional|restaur|recuper|reviv|segur[oa]\M|pueda pedalear|que ande|que funcione)'))) then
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

-- Los pedidos y diagnósticos reales se entienden igual.
do $check$
declare
  v_different integer;
begin
  select count(*) into v_different
    from (select distinct t.said
            from public.mechanic_jobs job
            cross join lateral (values (job.client_request), (job.diagnosis)) t(said)
           where nullif(btrim(t.said), '') is not null) texts
   where (select string_agg(a::text, '|' order by a.ord) from pg_temp.asks_before(texts.said) a)
         is distinct from
         (select string_agg(a::text, '|' order by a.ord) from public.job_request_asks_internal(texts.said) a);
  if v_different > 0 then
    raise exception 'R-135: % requests are understood differently', v_different;
  end if;
end;
$check$;

commit;
