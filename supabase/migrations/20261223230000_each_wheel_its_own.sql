-- Cada rueda con lo suyo (2026-12-23, R-183).
--
-- «Cambio de maza trasera, cambio de eje delantero» decía «Maza 2 × $28.000»: el servicio que se suma por el
-- eje usaba la misma clave que la maza nueva, y lo que falta se junta por clave. Pasaba igual con el centrado
-- de una rueda y el enrayado de la otra. Ningún pedido real de los 613 lo tenía; se vio al probar la pantalla.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  source text := pg_get_functiondef('public.job_request_asks_internal(text)'::regprocedure);
  first constant integer := strpos(source, '  -- Lo que no se cambia solo');
  last constant integer := strpos(source, '  return query
    select u.i::integer, u.k, u.p, u.s, u.kd, u.nm, u.sd');
begin
  if strpos(source, 'Lo que se enraya ya queda centrado') > 0 then return; end if;
  if first = 0 or last < first then raise exception 'Revisar la definición actual de job_request_asks_internal'; end if;
  execute left(source, first - 1) || $b$  -- Lo que no se cambia solo: con el eje se abre la maza, la maza y la llanta nuevas se enrayan, y la
  -- postiza pide regular los cambios.
  for i in reverse coalesce(array_length(v_keys, 1), 0) .. 1 loop
    continue when v_kinds[i] <> 'change';
    select pair.* into c
      from (values ('axle:hubs', 'bearing:hubs', 'hubs', 'Maza', 'mantencion de maza'),
                   ('bearing:hubs', 'spokes:truing', 'truing', 'Enrayado', 'enrayado'),
                   ('wheel:truing', 'spokes:truing', 'truing', 'Enrayado', 'enrayado'),
                   ('hanger:shifting', 'cables:shifting', 'shifting', 'Cambios', 'regular cambios')) pair(k, goes, part, name, said)
     where pair.k = v_keys[i]
       -- «Cambio de rueda» es la rueda armada.
       and not (pair.k = 'wheel:truing' and v_saids[i] !~ '\m(llantas?|aros?)\M')
       -- El cambio trasero nuevo ya se instala regulado.
       and not (pair.k = 'hanger:shifting' and 'derailleur:shifting' = any (v_keys));
    continue when not found;
    v_at := null;
    v_hit := false;
    for j in 1 .. array_length(v_keys, 1) loop
      continue when v_keys[j] <> c.goes;
      if v_sides[j] = v_sides[i] or v_sides[j] in ('both', 'none') or v_sides[i] in ('both', 'none') then
        v_at := j;
        exit;
      end if;
      -- Esa pieza se cambia en la otra rueda: juntas se leerían como dos iguales.
      v_hit := v_hit or v_kinds[j] = 'change';
    end loop;
    if v_at is null and not v_hit then
      v_keys := v_keys[1:i] || c.goes || v_keys[i + 1:];
      v_parts := v_parts[1:i] || c.part || v_parts[i + 1:];
      v_sides := v_sides[1:i] || v_sides[i] || v_sides[i + 1:];
      v_kinds := v_kinds[1:i] || 'service'::text || v_kinds[i + 1:];
      v_names := v_names[1:i] || c.name || v_names[i + 1:];
      v_saids := v_saids[1:i] || c.said || v_saids[i + 1:];
    elsif v_kinds[v_at] = 'review' or c.said = 'enrayado' then
      v_kinds[v_at] := 'service';
      v_names[v_at] := c.name;
      v_saids[v_at] := c.said;
    end if;
  end loop;

  return query
    select u.i::integer, u.k, u.p,
           -- Lo que se enraya ya queda centrado: de «ambas», falta la otra.
           case when laced.side = 'front' and u.s = 'both' then 'rear' when laced.side = 'rear' and u.s = 'both' then 'front' else u.s end,
           u.kd, u.nm, u.sd
      from unnest(v_keys, v_parts, v_sides, v_kinds, v_names, v_saids) with ordinality u(k, p, s, kd, nm, sd, i)
      left join lateral (
        select l.s as side from unnest(v_keys, v_sides, v_saids) l(k, s, sd)
         where u.k = 'wheel:truing' and u.kd <> 'change' and l.k = 'spokes:truing' and l.sd = 'enrayado' limit 1) laced on true
     where laced.side is null or not (laced.side in ('both', 'none') or u.s in ('none', laced.side));
end;
$function$
$b$;
end
$patch$;
commit;
