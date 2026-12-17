-- Lo que se saca de un trabajo queda pendiente en la bicicleta (2026-12-17).
--
-- El historial de un trabajo anotaba lo que entra y nunca lo que sale. Cuando el
-- cliente decía «hagamos sólo los frenos», la línea se borraba en el formulario y se
-- perdía: «No aceptó», que sí la guarda, no se ha usado ni una vez. Desde mayo salen
-- así, sin otra que las reemplace, una de cada cuatro líneas de los trabajos.
--
--   - `mechanic_job_declined_items` pasa a guardar toda línea que sale, entera y con
--     su bici, por un disparador sobre las líneas: lo cubre el formulario, la tabla de
--     trabajos, la factura y lo que venga. `origin` dice por qué está ahí: `declined`,
--     alguien marcó «No aceptó»; `left`, salió sola; `cancelled`, la marca de
--     descartado de una línea de un trabajo cancelado; `history`, reconstruida de antes.
--   - `bike_pending_work_internal` decide cuál de esas quedó pendiente de verdad. Son
--     hechos guardados y una regla que los lee: la regla se corrige sin perder nada.
--   - No frena nada: si no se puede guardar, la línea sale igual y sólo se avisa en el
--     registro de la base.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217110000_what_a_job_left_for_later.sql

begin;

set local lock_timeout = '5s';

alter table public.mechanic_job_declined_items
  add column origin text not null default 'declined',
  add column job_stage text,
  add column dismissed_at timestamptz,
  add column dismissed_by uuid,
  add constraint mechanic_job_declined_items_origin_check
    check (origin in ('declined', 'left', 'cancelled', 'history')),
  add constraint mechanic_job_declined_items_dismiss_check
    check (dismissed_at is not null or dismissed_by is null);

comment on table public.mechanic_job_declined_items is
  'Las líneas que salieron de un trabajo, enteras y con su bici. Cuál quedó pendiente lo decide bike_pending_work_internal. Se deshace volviéndola al trabajo.';
comment on column public.mechanic_job_declined_items.origin is
  'declined: alguien marcó «No aceptó». left: salió de las líneas. cancelled: descartada en un trabajo cancelado. history: reconstruida del historial.';
comment on column public.mechanic_job_declined_items.job_stage is
  'En qué etapa estaba el trabajo cuando salió.';
comment on column public.mechanic_job_declined_items.dismissed_at is
  'Alguien dijo que ya no corre.';

-- De qué parte de la bicicleta es una línea, sea el servicio o su repuesto. Nulo cuando
-- es algo suelto (puños, un volante).
create function public.job_line_part_internal(p_profile text, p_category text, p_system_key text, p_name text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_profile in ('brake_adjustment', 'brake_cable_replace_adjust', 'brake_service_general', 'caliper_service',
                       'hydraulic_brake_bleed', 'piston_clean_and_reset', 'rotor_truing') then 'brakes'
    when p_profile in ('bottom_bracket_adjustment', 'bottom_bracket_service') then 'bottom_bracket'
    when p_profile = 'headset_service' then 'headset'
    when p_profile = 'derailleur_adjustment' then 'shifting'
    when p_profile = 'chain_lube' then 'cleaning'
    when p_profile = 'hub_service' then 'hubs'
    when p_profile in ('wheel_build_and_true', 'wheel_truing') then 'truing'
    when p_profile in ('tube_replacement', 'tubeless_conversion') then 'tires'
    -- «Fundas y piolas» es de los frenos o de los cambios: lo dice la línea.
    when said.cat ~ '(cables y fundas|fundas y piolas)' then
      case when p_system_key like '%brake%' or said.name ~ 'fren' and said.name !~ 'cambio' then 'brakes' else 'shifting' end
    when said.cat ~ '/ frenos' then 'brakes'
    when said.cat ~ '/ motor' then 'bottom_bracket'
    when said.cat ~ '/ transmision / pinones' then 'sprockets'
    when said.cat ~ '/ transmision / (cadenas|missinglink)' then 'chain'
    when said.cat ~ '/ suspension' then 'suspension'
    when said.cat ~ '/ cambios' then 'shifting'
    when said.cat ~ '/ limpieza' then 'cleaning'
    when said.cat ~ '/ ruedas / mazas' then 'hubs'
    when said.cat ~ '/ ruedas / (neumaticos|camaras|tubeless)' then 'tires'
    when said.cat ~ '/ direccion / (juego|arana|espaciador)' or said.cat = 'servicio / direccion' then 'headset'
    -- Sin ficha, por cómo se llama.
    when said.name ~ '(manten|ajust|regul|servic|reempl|cambio de).*fren|pastilla|\mpatin' then 'brakes'
    when said.name ~ '(manten|ajust|servic).*direccion' then 'headset'
    when said.name ~ '(manten|ajust|servic).*motor' then 'bottom_bracket'
    when said.name ~ '(manten|ajust|servic).*maza' then 'hubs'
    when said.name ~ '(manten|ajust|regul).*cambio' then 'shifting'
    when said.name ~ 'centrado' then 'truing'
    when said.name ~ 'limpieza|oxido|lavado|lubricacion' then 'cleaning'
    when said.name ~ '\mcadena' then 'chain'
  end
  from (select translate(lower(coalesce(p_category, '')), 'áéíóúüñ', 'aeiouun') as cat,
               translate(lower(coalesce(p_name, '')), 'áéíóúüñ', 'aeiouun') as name) said
$$;

-- Lo que la hoja del diagnóstico anotó de una pieza, en las palabras del taller. Nulo
-- si está bien o nadie la miró. `p_seen` es una parte de la hoja (un freno, una rueda).
create function public.job_sheet_piece_reason_internal(p_piece text, p_seen jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  with seen as (
    select case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end as pads,
           case when p_seen->>'rotor_thickness_mm' ~ '^[0-9.]+$' then (p_seen->>'rotor_thickness_mm')::numeric end as rotor,
           case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric end as chain,
           case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]'::jsonb end as signs,
           coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition') as bearing
  )
  select case p_piece
    when 'pads' then case
      when p_seen->>'pad_contamination_status' = 'replace' then 'Para cambiar'
      when seen.pads >= 60 then 'Gastadas al ' || round(seen.pads) || ' %'
      when p_seen->>'pad_contamination_status' = 'contaminated' then 'Contaminadas' end
    when 'rotor' then case
      when p_seen->>'rotor_trueness_status' = 'replace' then 'Para cambiar'
      when seen.rotor between 0.5 and 1.55 then 'Delgado, ' || replace(seen.rotor::text, '.', ',') || ' mm'
      when p_seen->>'rotor_trueness_status' = 'attention' then 'Doblado'
      when p_seen->>'rotor_contamination_status' = 'contaminated' then 'Contaminado' end
    when 'brake' then case
      when seen.signs ? 'low_power' then 'Frena poco'
      when seen.signs ? 'spongy_lever' then 'Manilla esponjosa'
      when seen.signs ? 'rubbing' then 'Roza'
      when seen.signs ? 'vibration' then 'Vibra'
      when seen.signs ? 'noise' then 'Suena' end
    when 'bearing' then case seen.bearing
      when 'replace' then 'Para cambiar'
      when 'play' then 'Con juego'
      when 'rough' then 'Gira áspero'
      when 'service' then 'Pide mantención' end
    when 'wheel' then case
      when p_seen->>'rim_condition' = 'bent' then 'Llanta doblada'
      when p_seen->>'spoke_condition' = 'loose' then 'Rayos sueltos'
      when p_seen->>'spoke_condition' = 'uneven' then 'Descentrada' end
    when 'tire' then case p_seen->>'tire_condition' when 'damaged' then 'Dañado' when 'worn' then 'Gastado' end
    -- Menos de 2 es la elongación medida, no el desgaste.
    when 'chain' then case when seen.chain between 50 and 100 then 'Gastada al ' || round(seen.chain) || ' %' end
    when 'sprockets' then case p_seen->>'cassette_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'chainrings' then case p_seen->>'chainring_condition' when 'replace' then 'Para cambiar' end
    when 'derailleur' then case p_seen->>'rear_derailleur_condition' when 'bent' then 'Doblado' end
    when 'front_derailleur' then case p_seen->>'front_derailleur_condition' when 'bent' then 'Doblado' end
    when 'shifter' then case p_seen->>'shifter_condition' when 'replace' then 'Para cambiar' when 'sticky' then 'Pegado' end
    when 'cables' then case
      when p_seen->>'cable_condition' = 'frayed' then 'Piola deshilachada'
      when p_seen->>'cable_condition' = 'housing_damaged' then 'Funda dañada'
      when p_seen->>'cable_condition' = 'corroded' then 'Piola oxidada'
      when p_seen->>'rear_derailleur_condition' = 'bent' then 'Desviador doblado'
      when p_seen->>'cable_condition' = 'high_friction' then 'Cable duro' end
    when 'dirt' then case p_seen->>'chain_lubrication_status'
      when 'contaminated' then 'Transmisión sucia' when 'dirty' then 'Transmisión sucia' when 'dry' then 'Transmisión seca' end
    when 'fork' then case p_seen->>'fork_condition'
      when 'play' then 'Con juego' when 'sticky' then 'Pegada' when 'rough' then 'Áspera' when 'service' then 'Pide mantención' end
  end
  from seen
$$;

-- Por qué hacía falta esa línea, según la hoja. De dos ruedas o dos frenos dice cuál,
-- salvo que la línea ya lo diga o estén los dos igual.
create function public.job_line_sheet_reason_internal(p_part text, p_path text, p_service boolean, p_side text, p_sheet jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with piece as (
    select case
        when p_part = 'brakes' then case
          when not p_service and said.path ~ '/ (pastillas|v-brake)' then 'pads'
          when not p_service and said.path ~ '/ rotores' then 'rotor'
          else 'brake' end
        when p_part in ('hubs', 'headset', 'bottom_bracket') then 'bearing'
        when p_part = 'truing' then 'wheel'
        when p_part = 'tires' then 'tire'
        when p_part in ('chain', 'sprockets') then p_part
        when p_part = 'shifting' then case
          when not p_service and said.path ~ '/ desviadores delanteros' then 'front_derailleur'
          when not p_service and said.path ~ '/ desviador' then 'derailleur'
          when not p_service and said.path ~ '/ shifters' then 'shifter'
          else 'cables' end
        when p_part = 'cleaning' then 'dirt'
        when p_part = 'suspension' then 'fork'
        when said.path ~ '/ volantes' then 'chainrings' end as name,
      case
        when p_part = 'brakes' then array['front_brake', 'rear_brake']
        when p_part in ('hubs', 'truing', 'tires') then array['front_wheel', 'rear_wheel']
        when p_part = 'headset' then array['cockpit']
        when p_part = 'bottom_bracket' then array['bottom_bracket']
        when p_part = 'suspension' then array['suspension']
        else array['drivetrain'] end as seats
      from (select translate(lower(coalesce(p_path, '')), 'áéíóúüñ', 'aeiouun') as path) said
     where jsonb_typeof(p_sheet) = 'object'
  ), found as (
    select cardinality(piece.seats) = 2 as two_sides, seat.ord = 1 as front,
           public.job_sheet_piece_reason_internal(piece.name, p_sheet->seat.name) as reason
      from piece
      cross join lateral unnest(piece.seats) with ordinality seat(name, ord)
     where jsonb_typeof(p_sheet->seat.name) = 'object'
       and (cardinality(piece.seats) = 1 or coalesce(p_side, 'none') not in ('front', 'rear')
         or (p_side = 'front') = (seat.ord = 1))
  )
  select case
    when bool_and(not found.two_sides) or coalesce(p_side, 'none') in ('front', 'rear') then max(found.reason)
    when count(found.reason) = 2 and min(found.reason) = max(found.reason) then max(found.reason)
    else nullif(string_agg(found.reason || case when found.front then ' adelante' else ' atrás' end, ' · ' order by not found.front), '')
  end
  from found
$$;

-- Qué es una línea: servicio o repuesto, su categoría, de qué parte es y si es una
-- mantención completa, que trae adentro los servicios sueltos.
create function public.job_line_kind_internal(
  p_tenant_id uuid, p_product_id uuid, p_item_type text, p_system_key text, p_name text
)
returns table (is_service boolean, path text, part text, whole boolean)
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  select coalesce(product.is_service, false) or coalesce(p_item_type, '') = 'service',
         category.full_path,
         public.job_line_part_internal(profile.key, category.full_path, p_system_key, p_name),
         coalesce(category.full_path ~* '/ (mantenciones|packs)', false)
    from (select 1) one
    left join public.products product
      on product.id = p_product_id and product.tenant_id = p_tenant_id
    left join public.product_categories category on category.id = product.category_id
    left join lateral (
      select service_profile.key
        from public.service_product_profile_mappings mapping
        join public.service_profiles service_profile on service_profile.id = mapping.service_profile_id
       where mapping.product_id = product.id
         and mapping.status = 'active'
       limit 1
    ) profile on true
$$;

-- Si la otra línea hace lo mismo que ésta: otra cadena, otro servicio de la misma
-- parte, o una mantención completa en vez del servicio suelto. La delantera no hace lo
-- de la trasera.
create function public.job_line_same_work_internal(
  p_product uuid, p_service boolean, p_path text, p_part text, p_side text,
  o_product uuid, o_service boolean, o_path text, o_part text, o_side text, o_whole boolean
)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select (coalesce(p_side, 'none') = 'none' or coalesce(o_side, 'none') = 'none' or p_side = o_side)
     and (coalesce(p_product = o_product, false)
       or (p_service and o_service and (coalesce(o_whole, false) or coalesce(p_part = o_part, false)))
       or (not p_service and not o_service and (
             coalesce(p_path = o_path and p_path like '% / %', false)
             or coalesce(o_path like '% / % / %' and p_path like o_path || ' / %', false)
             or coalesce(p_path like '% / % / %' and o_path like p_path || ' / %', false))))
$$;

-- Cómo se le dice a esa línea hablando: «Cadena», no «CADENA 1/2 X 3/32 116 E». Un
-- servicio ya se llama como se dice.
create function public.job_line_short_name_internal(p_service boolean, p_path text, p_name text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_service then btrim(regexp_replace(said.name, '\s*\((c/u|por rueda)\)', '', 'gi'))
    when said.path ~ '/ transmision / cadenas' then 'Cadena'
    when said.path ~ '/ transmision / pinones' then 'Piñón'
    when said.path ~ '/ volantes / biela' then 'Biela izquierda'
    when said.path ~ '/ volantes / coronas' then 'Corona'
    when said.path ~ '/ transmision / volantes' then 'Volante'
    when said.path ~ '/ transmision / motores' then 'Motor'
    when said.path ~ '/ ruedas / camaras' then 'Cámara'
    when said.path ~ '/ ruedas / neumaticos' then 'Neumático'
    when said.path ~ '/ ruedas / llantas' then 'Llanta'
    when said.path ~ '/ ruedas / mazas / ejes' then 'Eje'
    when said.path ~ '/ ruedas / mazas' then 'Maza'
    when said.path ~ '/ frenos / pastillas' then case when said.name ~* '^pat[ií]n' then 'Patines de freno' else 'Pastillas de freno' end
    when said.path ~ '/ frenos / rotores' then 'Disco de freno'
    when said.path ~ '/ frenos / calipers' then 'Caliper de freno'
    when said.path ~ '/ frenos / frenos hidraulicos / frenos' then 'Freno hidráulico'
    when said.path ~ '/ frenos / manillas' then 'Manilla de freno'
    when said.path ~ '/ frenos / v-brake / herraduras' then 'Herraduras de freno'
    when said.path ~ '/ desviadores / desviador trasero' then 'Cambio trasero'
    when said.path ~ '/ desviadores / desviadores delanteros' then 'Cambio delantero'
    when said.path ~ '/ cambios / shifters' then 'Manilla de cambio'
    when said.path ~ '/ cambios / postiza' then 'Postiza'
    when said.path ~ '/ direccion / juego' then 'Juego de dirección'
    when said.path ~ '/ direccion / horquillas' then 'Horquilla'
    when said.path ~ '/ direccion / manubrios' then 'Manubrio'
    when said.path ~ '/ punos' then 'Puños'
    when said.path ~ '/ pedales' then 'Pedales'
    when said.path ~ '/ asientos / asiento' then 'Asiento'
    -- Lo demás, con su nombre: sin gritar y sin la ficha entera.
    when said.name = upper(said.name) then upper(left(said.brief, 1)) || lower(substr(said.brief, 2))
    else said.brief
  end
  from (
    select translate(lower(coalesce(p_path, '')), 'áéíóúüñ', 'aeiouun') as path, clean.name,
           case when length(clean.name) <= 40 then clean.name
             else regexp_replace(left(clean.name, 40), '\s+\S*$', '') end as brief
      from (select btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')) as name) clean
  ) said
$$;

-- Una línea que sale de un trabajo queda guardada entera. Se borró, se cambió por otra
-- cosa en la misma fila, o bajó de cantidad: ahí se guarda sólo lo que salió.
create function public.mechanic_job_items_keep_what_left()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_left numeric;
  v_stage text;
  v_bike uuid;
begin
  if tg_op = 'DELETE' then
    v_left := old.quantity;
  elsif coalesce(new.product_id, new.service_product_id) is distinct from coalesce(old.product_id, old.service_product_id) then
    -- Unir dos fichas repetidas o borrar un producto cambia el enlace, no la línea.
    if btrim(new.product_name) = btrim(old.product_name) then
      return null;
    end if;
    v_left := old.quantity;
  else
    v_left := old.quantity - new.quantity;
  end if;
  -- Una nota o algo sin precio no es un trabajo por hacer.
  if coalesce(v_left, 0) <= 0 or coalesce(old.unit_price, 0) <= 0 then
    return null;
  end if;

  select coalesce(status.stage, public.job_status_default_stage(job.status)), job.bike_id
    into v_stage, v_bike
    from public.mechanic_jobs job
    left join public.job_statuses status
      on status.id = job.status_id and status.tenant_id = job.tenant_id
   where job.id = old.job_id
     and job.tenant_id = old.tenant_id;
  if not found then
    -- Se borró el trabajo entero.
    return null;
  end if;
  if old.job_bike_id is not null then
    select coalesce(job_bike.bike_id, v_bike) into v_bike
      from public.mechanic_job_bikes job_bike
     where job_bike.id = old.job_bike_id;
    if not found then
      -- La bici salió del trabajo con sus líneas.
      return null;
    end if;
  end if;
  if exists (
    select 1 from public.mechanic_job_declined_items gone
     where gone.tenant_id = old.tenant_id
       and gone.job_id = old.job_id
       and gone.item_id = old.id
       and gone.origin = 'declined'
       and gone.restored_at is null
  ) then
    -- «No aceptó» ya la guardó.
    return null;
  end if;

  insert into public.mechanic_job_declined_items (
    tenant_id, job_id, item_id, job_bike_id, bike_id, product_id, product_name, product_sku,
    item_type, quantity, unit_price, total_price, item, declined_by, operation_key, origin, job_stage
  ) values (
    old.tenant_id, old.job_id, old.id, old.job_bike_id, v_bike,
    coalesce(old.product_id, old.service_product_id), old.product_name, old.product_sku,
    old.item_type, v_left, old.unit_price, round(v_left * old.unit_price),
    to_jsonb(old) || case when v_left < old.quantity
      then jsonb_build_object('quantity', v_left, 'total_price', round(v_left * old.unit_price),
                              'quantity_before', old.quantity)
      else '{}'::jsonb end,
    auth.uid(), 'left:' || gen_random_uuid()::text, 'left', v_stage
  );
  return null;
exception when others then
  raise warning 'mechanic_job_items_keep_what_left(%): %', old.id, sqlerrm;
  return null;
end;
$$;

create trigger zz_mechanic_job_items_keep_what_left
  after delete or update of quantity, product_id, service_product_id on public.mechanic_job_items
  for each row execute function public.mechanic_job_items_keep_what_left();

-- Lo que quedó pendiente en unas bicis, y lo que quedó fuera del trabajo `p_job_id`.
--
-- Pendiente es lo que el cliente alcanzó a ver (`declined`, dijo que no; `sent`, iba en
-- el presupuesto enviado; `approved`, lo había aprobado) o lo que estuvo más de una hora
-- en el trabajo (`job`): antes de eso es alguien corrigiendo lo que escribió. Deja de
-- estarlo cuando se cambió por otra cosa que hace lo mismo, cuando se hizo en otro
-- trabajo de esa bici, o cuando alguien la descarta. En un trabajo cancelado después de
-- enviar el presupuesto, queda pendiente todo.
create function public.bike_pending_work_internal(p_tenant_id uuid, p_bike_ids uuid[], p_job_id uuid default null)
returns table (
  declined_id uuid, item_id uuid, job_id uuid, job_number text, bike_id uuid, same_job boolean,
  basis text, name text, short_name text, detail text, item_type text, product_id uuid, quantity numeric,
  unit_price numeric, offered_unit_price numeric, total numeric, part text, reason text, note text,
  left_at timestamptz, item jsonb
)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with jobs as materialized (
    select job.id, job.job_number, job.bike_id, job.status_updated_at,
           coalesce(status.stage, public.job_status_default_stage(job.status)) = 'cerrado'
             and not public.mechanic_job_resolves_delivery(job.status, job.status_id) as cancelled
      from public.mechanic_jobs job
      left join public.job_statuses status
        on status.id = job.status_id and status.tenant_id = job.tenant_id
     where job.tenant_id = p_tenant_id
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
       and (job.id = p_job_id
         or job.bike_id = any (p_bike_ids)
         or job.id in (select job_bike.job_id from public.mechanic_job_bikes job_bike
                        where job_bike.tenant_id = p_tenant_id and job_bike.bike_id = any (p_bike_ids)))
  ), now_lines as materialized (
    select line.id, line.job_id, line.job_bike_id, coalesce(job_bike.bike_id, jobs.bike_id) as bike_id,
           line.created_at, line.quantity, line.unit_price, line.product_name, line.item_type,
           line.location_key, coalesce(line.product_id, line.service_product_id) as product_id,
           jobs.cancelled, jobs.status_updated_at, to_jsonb(line) as item,
           kind.is_service, kind.path, kind.part, kind.whole
      from jobs
      join public.mechanic_job_items line on line.job_id = jobs.id and line.tenant_id = p_tenant_id
      left join public.mechanic_job_bikes job_bike on job_bike.id = line.job_bike_id
      cross join lateral public.job_line_kind_internal(
        p_tenant_id, coalesce(line.product_id, line.service_product_id), line.item_type, line.system_key, line.product_name) kind
  ), gone as (
    select line.id as declined_id, line.item_id, line.job_id, line.job_bike_id, line.bike_id, line.product_id,
           line.product_name, line.item_type, line.origin, line.note, line.item, line.unit_price as offered,
           coalesce(nullif(line.item->>'location_key', ''), 'none') as side,
           coalesce(nullif(line.item->>'created_at', '')::timestamptz, line.declined_at) as added_at,
           line.declined_at as left_at,
           line.item ? 'quantity_before' as lowered,
           -- Bajó de cantidad: sólo cuenta lo que hoy sigue faltando.
           case when line.item ? 'quantity_before'
             then least(line.quantity, (line.item->>'quantity_before')::numeric
                    - coalesce((select now_lines.quantity from now_lines where now_lines.id = line.item_id), 0))
             else line.quantity end as quantity
      from jobs
      join public.mechanic_job_declined_items line on line.job_id = jobs.id and line.tenant_id = p_tenant_id
     where line.restored_at is null
       and line.dismissed_at is null
       and line.origin <> 'cancelled'
       -- Lo que se corrige en un trabajo ya cerrado no es del cliente.
       and line.job_stage is distinct from 'cerrado'
    union all
    select null, line.id, line.job_id, line.job_bike_id, line.bike_id, line.product_id,
           line.product_name, line.item_type, 'cancelled', null, line.item, line.unit_price,
           coalesce(line.location_key, 'none'), line.created_at,
           greatest(line.status_updated_at, line.created_at), false, line.quantity
      from now_lines line
     where line.cancelled
       and line.unit_price > 0
       and not exists (
         select 1 from public.mechanic_job_declined_items mark
          where mark.tenant_id = p_tenant_id
            and mark.job_id = line.job_id
            and mark.item_id = line.id
            and mark.origin = 'cancelled'
            and mark.dismissed_at is not null)
  ), judged as materialized (
    select gone.*, kind.is_service, kind.path, kind.part, sent.sent_at,
           case
             when gone.origin = 'declined' then 'declined'
             when sent.sent_at is not null then 'sent'
             when exists (
               select 1 from public.mechanic_job_approvals approval
                where approval.tenant_id = p_tenant_id
                  and approval.job_id = gone.job_id
                  and approval.undone_at is null
                  and approval.approved_at between gone.added_at and gone.left_at) then 'approved'
             when gone.origin <> 'cancelled' and gone.left_at - gone.added_at >= interval '1 hour' then 'job'
           end as basis
      from gone
      cross join lateral public.job_line_kind_internal(
        p_tenant_id, gone.product_id, gone.item_type, gone.item->>'system_key', gone.product_name) kind
      left join lateral (
        -- El último envío que llevaba esa línea.
        select least(version.last_sent_at, gone.left_at) as sent_at
          from public.mechanic_job_quote_versions version
         where version.tenant_id = p_tenant_id
           and version.job_id = gone.job_id
           and version.last_sent_at >= gone.added_at
           and version.first_sent_at <= gone.left_at
         order by version.version desc
         limit 1
      ) sent on true
  ), pending as materialized (
    select judged.*
      from judged
     where judged.basis is not null
       and judged.quantity > 0
       and (judged.bike_id = any (p_bike_ids) or judged.job_id = p_job_id)
       -- Bajar la cantidad de una limpieza es bajarle el precio, no dejarla para después.
       and (not judged.lowered or (judged.basis in ('sent', 'approved') and judged.part is distinct from 'cleaning'))
       -- Se cambió por otra que hace lo mismo, agregada después.
       and not (judged.declined_id is not null and exists (
         select 1 from now_lines line
          where line.job_id = judged.job_id
            and line.bike_id is not distinct from judged.bike_id
            and case when line.id = judged.item_id then not judged.lowered
                  else line.created_at > coalesce(judged.sent_at, judged.added_at) end
            and public.job_line_same_work_internal(
                  judged.product_id, judged.is_service, judged.path, judged.part, judged.side,
                  line.product_id, line.is_service, line.path, line.part, line.location_key, line.whole)))
       -- Se hizo en otro trabajo de la misma bici.
       and not exists (
         select 1 from now_lines line
          where line.job_id <> judged.job_id
            and not line.cancelled
            and line.bike_id = judged.bike_id
            and line.created_at > judged.added_at
            and public.job_line_same_work_internal(
                  judged.product_id, judged.is_service, judged.path, judged.part, judged.side,
                  line.product_id, line.is_service, line.path, line.part, line.location_key, line.whole))
  )
  select pending.declined_id, pending.item_id, pending.job_id, jobs.job_number, pending.bike_id,
         pending.job_id is not distinct from p_job_id,
         pending.basis, btrim(regexp_replace(pending.product_name, '\s+', ' ', 'g')),
         public.job_line_short_name_internal(pending.is_service, pending.path, pending.product_name),
         public.job_line_customer_detail_internal(pending.item_type, pending.side, pending.item->'service_configuration_data', true),
         pending.item_type, pending.product_id, pending.quantity,
         price.today, pending.offered, round(price.today * pending.quantity),
         pending.part,
         public.job_line_sheet_reason_internal(pending.part, pending.path, pending.is_service, pending.side, sheet.data),
         pending.note, pending.left_at, pending.item
    from pending
    join jobs on jobs.id = pending.job_id
    left join public.products product on product.id = pending.product_id and product.tenant_id = p_tenant_id
    -- Un repuesto cuesta lo que dice hoy la lista. Un servicio, lo que se ofreció para esa
    -- bici si fue más: se cobró por cómo venía.
    cross join lateral (
      select case
        when not coalesce(product.is_active and product.price > 0, false) then pending.offered
        when pending.is_service then greatest(product.price, pending.offered)
        else product.price end as today
    ) price
    left join lateral (
      select job_bike.diagnosis_sheet_data as data
        from public.mechanic_job_bikes job_bike
       where job_bike.tenant_id = p_tenant_id
         and job_bike.job_id = pending.job_id
         and (job_bike.id = pending.job_bike_id or (pending.job_bike_id is null and job_bike.bike_id = pending.bike_id))
       limit 1
    ) sheet on true
   -- Si lo mismo quedó pendiente dos veces, vale la última.
   where not exists (
     select 1 from pending newer
      where newer.job_id <> pending.job_id
        and newer.bike_id = pending.bike_id
        and newer.left_at > pending.left_at
        and public.job_line_same_work_internal(
              pending.product_id, pending.is_service, pending.path, pending.part, pending.side,
              newer.product_id, newer.is_service, newer.path, newer.part, newer.side, false))
   order by pending.job_id is not distinct from p_job_id desc, pending.left_at desc,
            round(price.today * pending.quantity) desc, pending.product_name
$$;

-- Lo pendiente para la pantalla: el de unas bicis, o el de un trabajo y sus bicis.
create function public.bike_pending_work_v1(p_bike_ids uuid[] default null, p_job_id uuid default null)
returns table (
  declined_id uuid, item_id uuid, job_id uuid, job_number text, bike_id uuid, same_job boolean,
  basis text, name text, short_name text, detail text, item_type text, product_id uuid, quantity numeric,
  unit_price numeric, offered_unit_price numeric, total numeric, part text, reason text, note text,
  left_at timestamptz, item jsonb
)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select pending.*
    from (select public.user_tenant_id() as id) tenant
    cross join lateral public.bike_pending_work_internal(
      tenant.id,
      array(
        select distinct asked.bike_id from (
          select unnest(p_bike_ids[1:50]) as bike_id
          union all
          select job.bike_id from public.mechanic_jobs job
           where job.id = p_job_id and job.tenant_id = tenant.id
          union all
          select job_bike.bike_id from public.mechanic_job_bikes job_bike
           where job_bike.job_id = p_job_id and job_bike.tenant_id = tenant.id
        ) asked where asked.bike_id is not null),
      p_job_id) pending
   where tenant.id is not null
$$;

-- «Ya no corre», y su vuelta atrás. Una línea de un trabajo cancelado sigue en su
-- trabajo: ahí se guarda sólo la marca.
create function public.dismiss_bike_pending_work_v1(
  p_item_id uuid, p_declined_id uuid default null, p_dismissed boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_line public.mechanic_job_items%rowtype;
  v_bike uuid;
  v_at timestamptz := case when p_dismissed then clock_timestamp() end;
  v_by uuid := case when p_dismissed then auth.uid() end;
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  if p_declined_id is not null then
    update public.mechanic_job_declined_items
       set dismissed_at = v_at, dismissed_by = v_by
     where id = p_declined_id
       and tenant_id = v_tenant;
    if not found then
      raise exception 'Eso ya no está pendiente.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('dismissed', p_dismissed);
  end if;

  select line.* into v_line
    from public.mechanic_job_items line
   where line.id = p_item_id
     and line.tenant_id = v_tenant;
  if not found then
    raise exception 'Eso ya no está pendiente.' using errcode = 'P0002';
  end if;
  select coalesce(job_bike.bike_id, job.bike_id) into v_bike
    from public.mechanic_jobs job
    left join public.mechanic_job_bikes job_bike on job_bike.id = v_line.job_bike_id
   where job.id = v_line.job_id;

  insert into public.mechanic_job_declined_items as mark (
    tenant_id, job_id, item_id, job_bike_id, bike_id, product_id, product_name, product_sku,
    item_type, quantity, unit_price, total_price, item, operation_key, origin, dismissed_at, dismissed_by
  ) values (
    v_tenant, v_line.job_id, v_line.id, v_line.job_bike_id, v_bike,
    coalesce(v_line.product_id, v_line.service_product_id), v_line.product_name, v_line.product_sku,
    v_line.item_type, v_line.quantity, v_line.unit_price, v_line.total_price, to_jsonb(v_line),
    'dismissed:' || v_line.id::text, 'cancelled', v_at, v_by
  )
  on conflict (tenant_id, operation_key) do update
    set dismissed_at = excluded.dismissed_at, dismissed_by = excluded.dismissed_by;
  return jsonb_build_object('dismissed', p_dismissed);
end;
$$;

-- Lo que salió solo no es un «No aceptó»: las aprobaciones por línea y la memoria de la
-- bici siguen leyendo sólo lo que marcó una persona.
CREATE OR REPLACE FUNCTION public.mechanic_job_line_approvals_v1(p_job_id uuid)
 RETURNS TABLE(item_id uuid, state text, product_name text, quantity numeric, unit_price numeric, total_price numeric, approved_quantity numeric, approved_unit_price numeric, approved_total_price numeric, approved_product_id uuid, approval_id uuid, basis text, declined_id uuid, declined_at timestamp with time zone, note text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with job as (
    select j.id, j.tenant_id
    from public.mechanic_jobs j
    where j.id = p_job_id
      and j.tenant_id = public.user_tenant_id()
      and j.deleted_at is null
  ),
  approval as (
    select a.id, a.approved_at, a.snapshot
    from public.mechanic_job_approvals a
    join job on job.tenant_id = a.tenant_id and job.id = a.job_id
    where a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ),
  basis as (
    select
      approval.id as approval_id,
      approval.approved_at,
      case
        when jsonb_typeof(approval.snapshot->'items') = 'array' then 'snapshot'
        else 'time'
      end as kind
    from approval
  ),
  approved_items as (
    select (elem->>'id')::uuid as id, elem
    from approval
    cross join lateral jsonb_array_elements(
      case
        when jsonb_typeof(approval.snapshot->'items') = 'array'
          then approval.snapshot->'items'
        else '[]'::jsonb
      end
    ) elem
    where elem->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  current_items as (
    select i.*
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id and job.id = i.job_id
  ),
  declined as (
    select d.*
    from public.mechanic_job_declined_items d
    join job on job.tenant_id = d.tenant_id and job.id = d.job_id
    where d.restored_at is null
      and d.origin = 'declined'
  )
  select
    i.id,
    case
      when basis.approval_id is null then 'none'
      when basis.kind = 'time' then
        case when i.created_at <= basis.approved_at then 'approved' else 'pending' end
      when ai.id is null then 'pending'
      when (ai.elem->>'quantity')::numeric is distinct from i.quantity
        or (ai.elem->>'unit_price')::numeric is distinct from i.unit_price
        or nullif(ai.elem->>'product_id', '')::uuid is distinct from i.product_id
        or nullif(ai.elem->>'service_product_id', '')::uuid
             is distinct from i.service_product_id
        then 'changed'
      else 'approved'
    end,
    i.product_name,
    i.quantity,
    i.unit_price,
    i.total_price,
    (ai.elem->>'quantity')::numeric,
    (ai.elem->>'unit_price')::numeric,
    (ai.elem->>'total_price')::numeric,
    coalesce(nullif(ai.elem->>'product_id', '')::uuid,
             nullif(ai.elem->>'service_product_id', '')::uuid),
    basis.approval_id,
    basis.kind,
    null::uuid,
    null::timestamptz,
    null::text
  from current_items i
  left join basis on true
  left join approved_items ai on ai.id = i.id
  union all
  select
    ai.id,
    'removed',
    ai.elem->>'product_name',
    null::numeric,
    null::numeric,
    null::numeric,
    (ai.elem->>'quantity')::numeric,
    (ai.elem->>'unit_price')::numeric,
    (ai.elem->>'total_price')::numeric,
    coalesce(nullif(ai.elem->>'product_id', '')::uuid,
             nullif(ai.elem->>'service_product_id', '')::uuid),
    basis.approval_id,
    basis.kind,
    null::uuid,
    null::timestamptz,
    null::text
  from approved_items ai
  cross join basis
  where not exists (select 1 from current_items i where i.id = ai.id)
    and not exists (select 1 from declined d where d.item_id = ai.id)
  union all
  select
    d.item_id,
    'declined',
    d.product_name,
    d.quantity,
    d.unit_price,
    d.total_price,
    null::numeric,
    null::numeric,
    null::numeric,
    null::uuid,
    d.approval_id,
    null::text,
    d.id,
    d.declined_at,
    d.note
  from declined d
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_declined_items_bike_memory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item jsonb;
  v_system text;
  v_location text;
  v_job_number text;
begin
  if new.origin <> 'declined' then
    return null;
  end if;
  if tg_op = 'INSERT' then
    if new.bike_id is null or new.restored_at is not null then
      return null;
    end if;
    v_item := coalesce(new.item, '{}'::jsonb);
    v_system := nullif(btrim(coalesce(v_item ->> 'system_key', '')), '');
    v_location := coalesce(nullif(btrim(coalesce(v_item ->> 'location_key', '')), ''), 'none');
    if v_location not in ('none', 'front', 'rear', 'left', 'right', 'center') then
      v_location := 'none';
    end if;
    select job.job_number into v_job_number
      from public.mechanic_jobs job
     where job.id = new.job_id
       and job.tenant_id = new.tenant_id;

    insert into public.bike_observations (
      tenant_id, bike_id, job_id, job_bike_id, product_id,
      system_key, component_slot_key, location_key,
      observation_kind, observation_key, title, summary, severity,
      observed_at, source, payload, created_by
    ) values (
      new.tenant_id, new.bike_id, new.job_id, new.job_bike_id, new.product_id,
      coalesce(v_system, 'general'),
      nullif(btrim(coalesce(v_item ->> 'component_slot_key', '')), ''),
      v_location,
      'condition_assessment', 'declined_item', 'Recomendado, no aceptó',
      'No aceptó: ' || coalesce(nullif(btrim(new.product_name), ''), 'una línea')
        || coalesce(' · ' || v_job_number, ''),
      'warning',
      coalesce(new.declined_at, clock_timestamp()),
      'job_declined_item',
      jsonb_build_object(
        'declined_item_id', new.id,
        'job_number', v_job_number,
        'total_price', new.total_price,
        'channel', new.channel
      ),
      new.declined_by
    );
  elsif tg_op = 'UPDATE' and old.restored_at is null and new.restored_at is not null then
    delete from public.bike_observations observation
     where observation.tenant_id = new.tenant_id
       and observation.source = 'job_declined_item'
       and observation.payload ->> 'declined_item_id' = new.id::text;
  end if;
  return null;
exception when others then
  raise warning 'mechanic_job_declined_items_bike_memory(%): %', coalesce(new.id, old.id), sqlerrm;
  return null;
end;
$function$;

-- Lo que salió antes de hoy, de los presupuestos que se enviaron: el historial dice qué
-- entró y cuándo. Si el total enviado calza con todo, iba en ese envío; si calza con lo
-- que quedó, salió antes de enviar. El precio es el de hoy: el de entonces no quedó.
with quoted as (
  select version.tenant_id, version.job_id, min(version.first_sent_at) as sent_at,
         (array_agg(version.total order by version.version))[1] as total,
         (array_agg(version.first_sent_at order by version.version))[2] as again_at
    from public.mechanic_job_quote_versions version
    join public.mechanic_jobs job on job.id = version.job_id and job.deleted_at is null
   group by version.tenant_id, version.job_id
), entered as (
  select quoted.tenant_id, quoted.job_id, quoted.sent_at, quoted.total, quoted.again_at, said.name,
         min(event.created_at) as added_at, sum(said.quantity) as quantity
    from quoted
    join public.mechanic_job_timeline event
      on event.job_id = quoted.job_id and event.event_type = 'parts_added' and event.created_at <= quoted.sent_at
    cross join lateral (
      select btrim(regexp_replace(regexp_replace(event.description, '^Added part: ', ''), ' \(Qty: [0-9.]+\)\s*$', '')) as name,
             coalesce((regexp_match(event.description, '\(Qty: ([0-9.]+)\)\s*$'))[1]::numeric, 1) as quantity
    ) said
   group by quoted.tenant_id, quoted.job_id, quoted.sent_at, quoted.total, quoted.again_at, said.name
), known as (
  select entered.*, product.id as product_id, product.sku, product.price, product.is_service,
         coalesce((select sum(line.quantity) from public.mechanic_job_items line
                    where line.job_id = entered.job_id and btrim(line.product_name) = entered.name), 0) as still
    from entered
    join lateral (
      select candidate.id, candidate.sku, candidate.price, candidate.is_service
        from public.products candidate
       where candidate.tenant_id = entered.tenant_id
         and btrim(candidate.name) = entered.name
       order by candidate.is_active desc, candidate.created_at desc
       limit 1
    ) product on true
), weighed as (
  select known.*,
         abs(known.total - sum(known.quantity * known.price) over by_job)
           <= abs(known.total - sum(least(known.still, known.quantity) * known.price) over by_job) as was_in
    from known
  window by_job as (partition by known.job_id)
)
insert into public.mechanic_job_declined_items (
  tenant_id, job_id, item_id, job_bike_id, bike_id, product_id, product_name, product_sku,
  item_type, quantity, unit_price, total_price, item, declined_at, operation_key, origin, job_stage
)
select weighed.tenant_id, weighed.job_id, made.id, only_bike.id, coalesce(only_bike.bike_id, job.bike_id),
       weighed.product_id, weighed.name, weighed.sku, made.item_type, weighed.quantity, weighed.price,
       round(weighed.quantity * weighed.price),
       jsonb_build_object(
         'product_id', weighed.product_id, 'product_name', weighed.name, 'product_sku', weighed.sku,
         'service_product_id', case when weighed.is_service then weighed.product_id end,
         'item_type', made.item_type, 'quantity', weighed.quantity, 'unit_price', weighed.price,
         'total_price', round(weighed.quantity * weighed.price), 'location_key', 'none',
         'created_at', weighed.added_at),
       case when weighed.was_in
         then coalesce(weighed.again_at, (
           select min(event.created_at) from public.mechanic_job_timeline event
            where event.job_id = weighed.job_id
              and event.event_type in ('approved', 'status_changed')
              and event.created_at > weighed.sent_at + interval '1 minute'), weighed.sent_at + interval '1 minute')
         else weighed.sent_at - interval '1 second' end,
       'history:' || weighed.job_id::text || ':' || md5(weighed.name), 'history',
       case when weighed.was_in then 'con_cliente' else 'recepcion' end
  from weighed
  join public.mechanic_jobs job on job.id = weighed.job_id
  cross join lateral (
    select gen_random_uuid() as id, case when weighed.is_service then 'service' else 'product' end as item_type
  ) made
  left join lateral (
    select (array_agg(job_bike.id))[1] as id, (array_agg(job_bike.bike_id))[1] as bike_id
      from public.mechanic_job_bikes job_bike
     where job_bike.job_id = weighed.job_id
    having count(*) = 1
  ) only_bike on true
 where weighed.still = 0
   and weighed.price > 0
   -- Si terminó costando lo mismo, esa línea se fue adentro de otra.
   and not (weighed.was_in and job.total_cost >= weighed.total)
on conflict (tenant_id, operation_key) do nothing;

revoke all on function public.job_line_part_internal(text, text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_sheet_piece_reason_internal(text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_line_sheet_reason_internal(text, text, boolean, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_line_short_name_internal(boolean, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_line_kind_internal(uuid, uuid, text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_line_same_work_internal(uuid, boolean, text, text, text, uuid, boolean, text, text, text, boolean) from public, anon, authenticated, service_role;
revoke all on function public.mechanic_job_items_keep_what_left() from public, anon, authenticated, service_role;
revoke all on function public.bike_pending_work_internal(uuid, uuid[], uuid) from public, anon, authenticated, service_role;
revoke all on function public.bike_pending_work_v1(uuid[], uuid) from public, anon, service_role;
revoke all on function public.dismiss_bike_pending_work_v1(uuid, uuid, boolean) from public, anon, service_role;
grant execute on function public.bike_pending_work_v1(uuid[], uuid) to authenticated;
grant execute on function public.dismiss_bike_pending_work_v1(uuid, uuid, boolean) to authenticated;

notify pgrst, 'reload schema';

commit;
