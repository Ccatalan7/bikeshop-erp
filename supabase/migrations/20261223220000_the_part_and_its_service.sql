-- Un repuesto no hace el servicio de su grupo, y hay repuestos que no van sin el suyo (2026-12-23, R-183).
--
-- 1. «Mantención de frenos y cambio de pastillas»: al agregar las pastillas, la mantención salía de «Lo que
--    pidió» sin cobrarse, porque cualquier repuesto de freno daba por hecho lo pedido para el freno. Igual
--    al agregar de a uno lo que pide el diagnóstico.
-- 2. «Cambio de maza» mostraba sólo la maza (≈ $28.000), y siempre se cobra además el enrayado ($22.000). En un
--    año: 29 de 29 mazas y 9 de 9 llantas con su enrayado, 19 de 22 ejes con mantención de maza, y 7 de 7
--    postizas con la regulación de cambios. Lo que no se cambia solo trae su servicio.
-- 3. «Cambio de frenos» decía ≈ $8.000, unas pastillas; se cobró de $9.000 a $50.000. «Cambio de piola de
--    freno» decía ≈ $150, un tope de funda. Lo que no se puede estimar se elige, sin precio.
-- 4. «Eje de motor» es del motor, una maza no es un eje, y a la rueda de adelante no va un eje trasero.
begin;
set local lock_timeout = '5s';

do $asks$
declare
  source text := pg_get_functiondef('public.job_request_asks_internal(text)'::regprocedure);
  axle constant text := $a$null, '\meje de centro',$a$;
  ending constant text := $a$  return query
    select u.i::integer, u.k, u.p, u.s, u.kd, u.nm, u.sd$a$;
begin
  if strpos(source, 'Lo que no se cambia solo') > 0 then return; end if;
  if cardinality(string_to_array(source, axle)) <> 2 or cardinality(string_to_array(source, ending)) <> 2 then
    raise exception 'Revisar la definición actual de job_request_asks_internal';
  end if;
  source := replace(source, axle, $b$null, '\mejes?\s+(de|del)\s+(centro|motor|pedalier|volante|biela|pedal)',$b$);
  execute replace(source, ending, $b$  -- Lo que no se cambia solo: con el eje se abre la maza, la maza y la llanta nuevas se enrayan, y la
  -- postiza pide regular los cambios.
  for i in reverse coalesce(array_length(v_keys, 1), 0) .. 1 loop
    continue when v_kinds[i] <> 'change';
    select pair.* into c
      from (values ('axle:hubs', 'bearing:hubs', 'hubs', 'Maza', 'mantencion de maza'),
                   ('bearing:hubs', 'wheel:truing', 'truing', 'Rueda', 'enrayado'),
                   ('wheel:truing', 'spokes:truing', 'truing', 'Rayos', 'enrayado'),
                   ('hanger:shifting', 'cables:shifting', 'shifting', 'Cambios', 'regular cambios')) pair(k, goes, part, name, said)
     where pair.k = v_keys[i]
       -- «Cambio de rueda» es la rueda armada.
       and not (pair.k = 'wheel:truing' and v_saids[i] !~ '\m(llantas?|aros?)\M')
       -- El cambio trasero nuevo ya se instala regulado.
       and not (pair.k = 'hanger:shifting' and 'derailleur:shifting' = any (v_keys));
    continue when not found;
    v_at := null;
    for j in 1 .. array_length(v_keys, 1) loop
      if v_keys[j] = c.goes and (v_sides[j] = v_sides[i] or v_sides[j] in ('both', 'none') or v_sides[i] in ('both', 'none')) then
        v_at := j;
        exit;
      end if;
    end loop;
    if v_at is null then
      v_keys := v_keys[1:i] || c.goes || v_keys[i + 1:];
      v_parts := v_parts[1:i] || c.part || v_parts[i + 1:];
      v_sides := v_sides[1:i] || v_sides[i] || v_sides[i + 1:];
      v_kinds := v_kinds[1:i] || 'service'::text || v_kinds[i + 1:];
      v_names := v_names[1:i] || c.name || v_names[i + 1:];
      v_saids := v_saids[1:i] || c.said || v_saids[i + 1:];
    elsif v_kinds[v_at] = 'review' or v_kinds[v_at] = 'service' and c.said = 'enrayado' and v_saids[v_at] !~ 'enray' then
      v_kinds[v_at] := 'service';
      v_saids[v_at] := c.said;
    end if;
  end loop;

$b$ || ending);
end
$asks$;

-- Con ese repuesto puesto, el servicio pedido sigue faltando. La pieza entera no está aquí: un cáliper
-- o una maza nueva no esperan mantención.
create or replace function public.part_leaves_service_internal(p_key text, p_path text)
returns boolean language sql immutable set search_path to 'pg_catalog', 'pg_temp' as $$
  select coalesce(p_path ~ case
    when p_key = 'brake:brakes' then '/ frenos / (pastillas|v-brake / (gomas|noodles)|rotor|adaptadores|manillas|regulador)|/ frenos hidraulicos / (cable|fittings)|fundas y piolas|liquido frenos'
    when p_key = 'bearing:hubs' then '/ mazas / ejes'
    when p_key in ('wheel:truing', 'spokes:truing') then '/ ruedas / (rayos|niples|agujas|llantas)'
    when p_key like '%:shifting' then '/ cambios / (postiza|roldanas|regulador)|fundas y piolas' end, false)
$$;

do $gaps$
declare
  asked text := pg_get_functiondef('public.job_request_gaps_internal(text,jsonb,boolean,jsonb)'::regprocedure);
  sheet text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'job_sheet_gaps_internal'));
  form text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'job_diagnosis_gaps_v1'));
  options text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'job_part_options_internal'));
  asked_at constant text := $a$                  select 1 from lines
                   where (asked.side = 'none'$a$;
  sheet_at constant text := $a$          where (ask.side = 'none'$a$;
  form_at constant text := $a$public.job_sheet_gaps_internal(p_sheet, judged.rim, judged.list) gap$a$;
  options_at constant text := $a$         row_number() over (order by counted.offer desc,
$a$;
  pieces_at constant text := $a$       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') !~ '(/ calipers|/ herraduras|/ frenos hidraulicos|/ kits|/ biela izquierda|/ catalina)'
$a$;
  offer text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'asked_offer_internal'));
  offer_at constant text := $a$     where p_kind = 'change' and not o.service$a$;
  verb text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'asked_intervention_internal'));
  verb_at constant text := $a$    when p_key = 'spokes:truing' then 'true_wheel'
$a$;
begin
  if strpos(asked, 'part_leaves_service_internal') > 0 then return; end if;
  if cardinality(string_to_array(asked, asked_at)) <> 2 or cardinality(string_to_array(sheet, sheet_at)) <> 2
     or cardinality(string_to_array(form, form_at)) <> 2 or cardinality(string_to_array(options, options_at)) <> 2
     or cardinality(string_to_array(options, pieces_at)) <> 2 or cardinality(string_to_array(offer, offer_at)) <> 2
     or cardinality(string_to_array(verb, verb_at)) <> 2 then
    raise exception 'Revisar la definición actual de lo que falta en un trabajo';
  end if;
  execute replace(asked, asked_at, $b$                  select 1 from lines
                   where not (asked.kind = 'service' and not coalesce(lines.service, false)
                              and public.part_leaves_service_internal(asked.key, lines.path))
                     and (asked.side = 'none'$b$);
  -- Lo del diagnóstico, sólo mientras se cotiza (`p_exact`): en «Hoy» y al entregar, el freno que frenaba
  -- poco y salió con pastillas y disco nuevos quedó resuelto (3 trabajos de 61).
  drop function public.job_sheet_gaps_internal(jsonb, boolean, jsonb);
  execute replace(replace(sheet, 'p_lines jsonb)', 'p_lines jsonb, p_exact boolean DEFAULT false)'), sheet_at, $b$          where not (p_exact and ask.service and not coalesce(line.service, false)
                     and public.part_leaves_service_internal(ask.key, line.path))
            and (ask.side = 'none'$b$);
  execute replace(form, form_at, 'public.job_sheet_gaps_internal(p_sheet, judged.rim, judged.list, true) gap');
  execute replace(verb, verb_at, $b$    when p_key = 'spokes:truing' and p_kind = 'service' and s.said ~ 'enray' then 'lace_wheel'
$b$ || verb_at || $b$    when p_key = 'brake_cables:brakes' and p_kind = 'change' and s.said ~ 'piola' and s.said !~ 'funda' then 'frayed_shift_cable'
$b$);
  -- «Cambio de frenos» o «de transmisión» no tiene un precio: es elegir qué se pone.
  execute replace(offer, offer_at, offer_at || $b$
       and p_key not in ('brake:brakes', 'drivetrain:drivetrain', 'accessory:accessories', 'brake_cables:brakes', 'cables:shifting')$b$);
  execute replace(replace(options, pieces_at, $b$       -- Lo que se pidió por su nombre: el freno y no sus repuestos, la maza y no su eje.
       and case when p_change and p_key in ('brake:brakes', 'caliper:brakes')
                then translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') ~ '/ (calipers|herraduras|frenos hidraulicos completos)$'
                else translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') !~ '(/ calipers|/ herraduras|/ frenos hidraulicos|/ kits|/ biela izquierda|/ catalina)' end
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') !~ case p_key
             when 'bearing:hubs' then '/ mazas / ejes' when 'brake_cables:brakes' then '/ fundas y piolas / cambios'
             when 'cables:shifting' then '/ fundas y piolas / frenos' else '^$' end
$b$), options_at, options_at || $b$           -- La que dice ser de la otra rueda va al final.
           case p_side when 'front' then counted.name ~* 'traser' and counted.name !~* 'delanter'
                       when 'rear' then counted.name ~* 'delanter' and counted.name !~* 'traser' else false end,
$b$);
end
$gaps$;

revoke all on function public.part_leaves_service_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_sheet_gaps_internal(jsonb, boolean, jsonb, boolean) from public, anon, authenticated, service_role;
notify pgrst, 'reload schema';
commit;
