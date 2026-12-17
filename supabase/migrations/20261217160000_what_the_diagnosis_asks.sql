-- Lo que el diagnóstico pide y nadie puso (2026-12-17).
--
-- El servicio guiado pregunta «Estado de las pastillas» y «¿Incluir cambio de
-- pastillas?», guarda la respuesta en la hoja y no agrega nada: salían trabajos con algo
-- marcado para cambiar y sin cobrarlo, frenos entre ellos. A uno se le había dejado una
-- tarea aparte («agregar los patines antes de enviarlo»), y el presupuesto salió igual: el
-- aviso tiene que estar donde se arma.
--
--   - Una sola regla compara la hoja con las líneas (`job_sheet_gaps_internal`). Un
--     repuesto por cambiar pide su repuesto; lo demás, cualquier línea de esa parte o una
--     mantención completa. Lo que se sacó del trabajo ya está en «Quedó fuera».
--   - La pantalla la usa con lo que se está escribiendo (`job_diagnosis_gaps_v1`), y
--     «Hoy» y el asistente con lo guardado.
--   - Lo que nadie puso y la bici se llevó sin hacer queda en lo que le falta, con lo
--     que se sacó (`bike_pending_work_internal`, base `sheet`).
--   - Avisa y nada más: no frena un envío, un cambio de estado ni una entrega. «No hace
--     falta» lo apaga para esa bici, mientras el diagnóstico diga lo mismo.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217160000_what_the_diagnosis_asks.sql

begin;

set local lock_timeout = '5s';

-- «No hace falta» se guarda con lo que salió de los trabajos: no es una línea, y nadie
-- más lo lee.
alter table public.mechanic_job_declined_items
  drop constraint mechanic_job_declined_items_origin_check,
  add constraint mechanic_job_declined_items_origin_check
    check (origin in ('declined', 'left', 'cancelled', 'history', 'sheet'));

comment on column public.mechanic_job_declined_items.origin is
  'declined: alguien marcó «No aceptó». left: salió de las líneas. cancelled: descartada en un trabajo cancelado. history: reconstruida del historial. sheet: lo pide el diagnóstico y alguien dijo que no hace falta.';

-- Cambiar la cinta del manillar está en «Dirección» y no es de los rodamientos.
create or replace function public.job_line_part_internal(p_profile text, p_category text, p_system_key text, p_name text)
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
    when said.cat ~ '/ direccion / (juego|arana|espaciador)' or said.cat = 'servicio / direccion' and said.name !~ 'cinta' then 'headset'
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

-- Lo que la hoja dice de cada pieza y con qué se resuelve. `covers` es la categoría que
-- la resuelve y `said`, cómo se llama una línea escrita a mano. `seen`: la hoja dice algo
-- de esa pieza, aunque esté buena.
create function public.job_sheet_asks_internal(p_sheet jsonb, p_rim boolean)
returns table (ord integer, key text, part text, side text, service boolean, covers text, said text,
  name text, search text, reason text, seen boolean)
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select p.ord, p.piece || ':' || p.part, p.part, p.side, p.service, p.covers, p.said,
         case when p.piece <> 'pads' then p.name when p_rim then 'Patines de freno'
              when not p_rim then 'Pastillas de freno' else 'Pastillas o patines' end,
         case when p.piece <> 'pads' then p.search when p_rim then 'patin freno'
              when not p_rim then 'pastilla freno' else 'freno' end,
         -- Un repuesto se pide cuando hay que cambiarlo: lo sucio o lo desviado es un servicio.
         case when p.piece = 'pads' and said.reason = 'Contaminadas' then null
              when p.piece = 'rotor' and said.reason !~ '^(Para cambiar|Delgado)' then null
              when p.piece in ('derailleur', 'shifter') and said.reason <> 'Para cambiar' then null
              when p.piece = 'pads' and p_rim then replace(said.reason, 'adas', 'ados')
              else said.reason end,
         said.seen
    from (values
      (1, 'pads', 'brakes', 'front', 'front_brake', false, '/ frenos / (pastillas|calipers|v-brake / (gomas|herraduras)|frenos hidraulicos / frenos)', '(pastilla|\mpatin|zapata)', null, null, array['pad_wear_percent', 'pad_contamination_status']),
      (2, 'pads', 'brakes', 'rear', 'rear_brake', false, '/ frenos / (pastillas|calipers|v-brake / (gomas|herraduras)|frenos hidraulicos / frenos)', '(pastilla|\mpatin|zapata)', null, null, array['pad_wear_percent', 'pad_contamination_status']),
      (3, 'rotor', 'brakes', 'front', 'front_brake', false, '/ frenos / rotor', '(\mdisco|\mrotor)', 'Disco de freno', 'disco freno', array['rotor_thickness_mm', 'rotor_trueness_status', 'rotor_contamination_status']),
      (4, 'rotor', 'brakes', 'rear', 'rear_brake', false, '/ frenos / rotor', '(\mdisco|\mrotor)', 'Disco de freno', 'disco freno', array['rotor_thickness_mm', 'rotor_trueness_status', 'rotor_contamination_status']),
      (5, 'brake', 'brakes', 'front', 'front_brake', true, null, null, 'Freno', 'freno', array['symptom_keys']),
      (6, 'brake', 'brakes', 'rear', 'rear_brake', true, null, null, 'Freno', 'freno', array['symptom_keys']),
      (7, 'chain', 'chain', 'none', 'drivetrain', false, '/ transmision / (cadenas$|kits)', '\mcadena', 'Cadena', 'cadena', array['chain_wear_percent']),
      (8, 'sprockets', 'sprockets', 'none', 'drivetrain', false, '/ transmision / (pinones(?! / espaciadores)|kits)', '(\mpinon|cassette)', 'Piñón', 'piñon', array['cassette_condition']),
      (9, 'chainrings', 'chainrings', 'none', 'drivetrain', false, '/ transmision / volantes', '(\mvolante|\mcorona|\mplato)', 'Volante', 'volante', array['chainring_condition']),
      (10, 'tire', 'tires', 'front', 'front_wheel', false, '/ ruedas / neumaticos', '(\mneumatico|\mcubierta)', 'Neumático', 'neumatico', array['tire_condition']),
      (11, 'tire', 'tires', 'rear', 'rear_wheel', false, '/ ruedas / neumaticos', '(\mneumatico|\mcubierta)', 'Neumático', 'neumatico', array['tire_condition']),
      (12, 'wheel', 'truing', 'front', 'front_wheel', true, '(/ ruedas / llantas|componentes / ruedas$)', null, 'Rueda', 'centrado', array['rim_condition', 'spoke_condition']),
      (13, 'wheel', 'truing', 'rear', 'rear_wheel', true, '(/ ruedas / llantas|componentes / ruedas$)', null, 'Rueda', 'centrado', array['rim_condition', 'spoke_condition']),
      (14, 'bearing', 'hubs', 'front', 'front_wheel', true, null, null, 'Maza', 'maza', array['hub_bearing_condition']),
      (15, 'bearing', 'hubs', 'rear', 'rear_wheel', true, null, null, 'Maza', 'maza', array['hub_bearing_condition']),
      (16, 'bearing', 'headset', 'none', 'cockpit', true, null, null, 'Dirección', 'direccion', array['headset_bearing_condition', 'headset_noise_status']),
      (17, 'bearing', 'bottom_bracket', 'none', 'bottom_bracket', true, null, null, 'Motor', 'motor', array['bearing_condition', 'noise_status']),
      (18, 'shifter', 'shifting', 'none', 'drivetrain', false, '(/ cambios / shifters|/ frenos / manillas)', '(\mshifter|\mmanilla)', 'Manilla de cambio', 'shifter', array['shifter_condition']),
      (19, 'derailleur', 'shifting', 'none', 'drivetrain', false, '/ desviadores / desviador trasero', '(\mdesviador|cambio trasero)', 'Cambio trasero', 'desviador trasero', array['rear_derailleur_condition']),
      (20, 'cables', 'shifting', 'none', 'drivetrain', true, null, null, 'Cambios', 'cambio', array['cable_condition', 'rear_derailleur_condition']),
      (21, 'fork', 'suspension', 'none', 'suspension', true, '/ direccion / horquillas', null, 'Horquilla', 'horquilla', array['fork_condition']),
      (22, 'dirt', 'cleaning', 'none', 'drivetrain', true, null, null, 'Transmisión', 'limpieza', array['chain_lubrication_status'])
    ) p(ord, piece, part, side, seat, service, covers, said, name, search, says)
    cross join lateral (
      -- La mayoría de las piezas está buena o sin mirar: ahí no hay nada que leer.
      select bool_or(field.value not in ('', 'unknown', '[]')) as seen,
             case when bool_or(field.value not in ('', 'unknown', '[]', 'ok'))
               then public.job_sheet_piece_reason_internal(p.piece, p_sheet->p.seat) end as reason
        from (select coalesce(p_sheet->p.seat->>key.name, '') as value from unnest(p.says) key(name)) field
    ) said
   where jsonb_typeof(p_sheet) = 'object'
     and jsonb_typeof(p_sheet->p.seat) = 'object'
$$;

-- Lo que la hoja pide y ninguna línea resuelve, junto por cosa: los dos frenos, una fila.
-- `p_lines` son las líneas ya clasificadas por job_gap_lines_internal.
create function public.job_sheet_gaps_internal(p_sheet jsonb, p_rim boolean, p_lines jsonb)
returns table (ord integer, key text, name text, detail text, reason text, side text, quantity integer,
  service boolean, search text, part text)
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with missing as (
    select ask.*
      from public.job_sheet_asks_internal(p_sheet, p_rim) ask
     where ask.reason is not null
       and not exists (
         select 1
           from jsonb_to_recordset(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end)
                  as line(path text, part text, whole boolean, service boolean, side text, name text)
          where (ask.side = 'none' or coalesce(line.side, 'none') not in ('front', 'rear') or line.side = ask.side)
            and case when ask.service
                  then coalesce(line.whole, false) or coalesce(line.part = ask.part, false) or coalesce(line.path ~ ask.covers, false)
                  else coalesce(line.path ~ ask.covers, false)
                    -- Una línea escrita a mano no tiene categoría: dice lo que es.
                    or (line.path is null and not coalesce(line.service, false) and coalesce(line.name ~ ask.said, false)) end)
  )
  select min(missing.ord), missing.key, min(missing.name),
         case when count(*) = 2 and min(missing.reason) = max(missing.reason) then 'Adelante y atrás'
              when count(*) = 1 and min(missing.side) = 'front' then 'Adelante'
              when count(*) = 1 and min(missing.side) = 'rear' then 'Atrás' end,
         case when count(*) = 2 and min(missing.reason) <> max(missing.reason)
              then string_agg(missing.reason || case missing.side when 'front' then ' adelante' else ' atrás' end, ' · ' order by missing.ord)
              else min(missing.reason) end,
         case when count(*) = 1 then min(missing.side) else 'none' end,
         count(*)::integer, bool_or(missing.service), min(missing.search), min(missing.part)
    from missing
   group by missing.key
   order by 1
$$;

-- Las líneas como las compara la regla: categoría, parte, lado y nombre sin acentos. Las
-- que salieron (`p_gone`) también resuelven, porque ya se ven en «Quedó fuera»; salvo que
-- en el trabajo haya otra que hace lo mismo: dos pares de pastillas que se cambiaron por
-- uno de patines atrás no dejan resuelto el freno de adelante.
create function public.job_gap_lines_internal(p_tenant_id uuid, p_lines jsonb, p_gone jsonb default '[]')
returns jsonb
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  with said as (
    select line.product_id, line.side, kind.is_service, kind.part, kind.whole, raw.gone,
           translate(lower(kind.path), 'áéíóúüñ', 'aeiouun') as path,
           translate(lower(line.name), 'áéíóúüñ', 'aeiouun') as name
      from (values (p_lines, false), (p_gone, true)) raw(list, gone)
      cross join lateral jsonb_to_recordset(case when jsonb_typeof(raw.list) = 'array' then raw.list else '[]'::jsonb end)
             as line(product_id uuid, item_type text, system_key text, name text, side text)
      cross join lateral public.job_line_kind_internal(p_tenant_id, line.product_id, line.item_type, line.system_key, line.name) kind
  )
  select coalesce(jsonb_agg(jsonb_build_object('path', said.path, 'part', said.part, 'whole', said.whole,
           'service', said.is_service, 'side', said.side, 'name', said.name, 'gone', said.gone)), '[]'::jsonb)
    from said
   where not said.gone
      or not exists (
        select 1 from said here
         where not here.gone
           and public.job_line_same_work_internal(
                 said.product_id, said.is_service, said.path, said.part, said.side,
                 here.product_id, here.is_service, here.path, here.part, here.side, here.whole))
$$;

-- Si la bici frena con patines: lo dice lo que el taller le puso; si no, lo que anotó en
-- el diagnóstico; si no, su ficha. Nulo: no se sabe.
create function public.job_bike_has_rim_brakes_internal(p_tenant_id uuid, p_bike_id uuid, p_lines jsonb, p_sheet jsonb)
returns boolean
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  with said as (
    select (select string_agg(line.name, ' | ') from jsonb_to_recordset(p_lines) as line(name text, gone boolean) where not line.gone) as lines,
           translate(lower(concat_ws(' ', p_sheet#>>'{front_brake,notes}', p_sheet#>>'{rear_brake,notes}')), 'áéíóúüñ', 'aeiouun') as notes
  )
  select case
    when said.lines ~ '\m(patin|patines|herradura|herraduras|v-?brake)\M' then true
    when said.lines ~ '(\mpastillas?\M|\mdisco|\mrotor|hidraulic|\mpurgado|\msangrado|\mcaliper)' then false
    when said.notes ~ 'tipo de freno: (v-?brake|cantilever|herradura|caliper|tiro)' then true
    when said.notes ~ 'tipo de freno: (disco|hidraulic|mecanic)' then false
    else (select case profile.technical_profile->'values'->>'brakeType'
                   when 'rim' then true when 'hydraulic_disc' then false when 'mechanical_disc' then false end
            from public.bike_profiles profile
           where profile.tenant_id = p_tenant_id and profile.bike_id = p_bike_id
           limit 1) end
    from said
$$;

-- Si una línea que salió es una decisión y no alguien corrigiendo lo que escribió: lo
-- mismo que mira bike_pending_work_internal para darla por pendiente.
create function public.job_line_left_for_real_internal(p_gone public.mechanic_job_declined_items)
returns boolean
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  select p_gone.origin in ('declined', 'history', 'cancelled')
      or p_gone.dismissed_at is not null
      or (p_gone.origin = 'left' and (
        p_gone.declined_at - came.at >= interval '1 hour'
        or exists (select 1 from public.mechanic_job_quote_versions version
                    where version.tenant_id = p_gone.tenant_id and version.job_id = p_gone.job_id
                      and version.last_sent_at >= came.at and version.first_sent_at <= p_gone.declined_at)
        or exists (select 1 from public.mechanic_job_approvals approval
                    where approval.tenant_id = p_gone.tenant_id and approval.job_id = p_gone.job_id
                      and approval.undone_at is null
                      and approval.approved_at between came.at and p_gone.declined_at)))
    from (select coalesce(nullif(p_gone.item->>'created_at', '')::timestamptz, p_gone.declined_at) as at) came
$$;

-- Lo que pide la hoja guardada de unos trabajos y no está en ellos. Con `p_later`, para
-- saber qué se llevó la bici sin hacer: tampoco cuenta lo que se hizo, se ofreció o se
-- volvió a mirar en un trabajo posterior.
create function public.job_gaps_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean default false)
returns table (job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text,
  side text, quantity integer, service boolean, search text, part text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with sheets as materialized (
    select job_bike.id, job_bike.job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id,
           job_bike.diagnosis_sheet_data as data, job.created_at
      from public.mechanic_job_bikes job_bike
      join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = job_bike.tenant_id
     where job_bike.tenant_id = p_tenant_id
       and job_bike.job_id = any (p_job_ids)
       and jsonb_typeof(job_bike.diagnosis_sheet_data) = 'object'
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
  ), after as materialized (
    -- Los trabajos que vinieron después, para la misma bici.
    select sheets.id as sheet_id, job.id as job_id, job_bike.id as job_bike_id, job_bike.diagnosis_sheet_data as data
      from sheets
      join public.mechanic_job_bikes job_bike
        on p_later and job_bike.tenant_id = p_tenant_id and job_bike.bike_id = sheets.bike_id and job_bike.job_id <> sheets.job_id
      join public.mechanic_jobs job
        on job.id = job_bike.job_id and job.deleted_at is null and job.created_at > sheets.created_at
  ), lines as materialized (
    select sheets.id as sheet_id, public.job_gap_lines_internal(p_tenant_id, (
             select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                      'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
               from public.mechanic_job_items item
              where item.tenant_id = p_tenant_id
                and (item.job_id = sheets.job_id and (item.job_bike_id is null or item.job_bike_id = sheets.id)
                  or exists (select 1 from after where after.sheet_id = sheets.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
                and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_id = sheets.job_id and (gone.job_bike_id is null or gone.job_bike_id = sheets.id)
                  or exists (select 1 from after where after.sheet_id = sheets.id and after.job_id = gone.job_id
                              and (gone.job_bike_id is null or gone.job_bike_id = after.job_bike_id))))) as list
      from sheets
  )
  select sheets.job_id, sheets.id, sheets.bike_id, gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity,
         gap.service, gap.search, gap.part
    from sheets
    join lines on lines.sheet_id = sheets.id
    cross join lateral public.job_sheet_gaps_internal(
      sheets.data, public.job_bike_has_rim_brakes_internal(p_tenant_id, sheets.bike_id, lines.list, sheets.data), lines.list) gap
   where not exists (
           select 1 from public.mechanic_job_declined_items mark
            where mark.tenant_id = p_tenant_id
              and mark.operation_key = 'gap:' || sheets.id || ':' || gap.key
              and mark.dismissed_at is not null
              and mark.note = gap.reason)
     -- La hoja más nueva que dice algo de esa pieza es la que vale.
     and not exists (
           select 1 from after cross join lateral public.job_sheet_asks_internal(after.data, null) newer
            where after.sheet_id = sheets.id and newer.key = gap.key and newer.seen)
$$;

-- Para el formulario del trabajo: con la hoja y las líneas como están en la pantalla,
-- guardadas o no, y lo que ya salió de ese trabajo.
create function public.job_diagnosis_gaps_v1(p_sheet jsonb, p_lines jsonb, p_job_id uuid default null, p_bike_id uuid default null)
returns table (key text, name text, detail text, reason text, side text, quantity integer, service boolean,
  search text, part text, job_bike_id uuid)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with tenant as (
    select public.user_tenant_id() as id
  ), here as (
    select job_bike.id
      from tenant
      join public.mechanic_job_bikes job_bike
        on job_bike.tenant_id = tenant.id and job_bike.job_id = p_job_id and job_bike.bike_id is not distinct from p_bike_id
     limit 1
  ), lines as materialized (
    select public.job_gap_lines_internal(tenant.id, p_lines, (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = tenant.id and gone.job_id = p_job_id and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_bike_id is null or gone.job_bike_id = (select here.id from here)))) as list
      from tenant
  )
  select gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity, gap.service, gap.search, gap.part, (select here.id from here)
    from tenant
    cross join lines
    cross join lateral public.job_sheet_gaps_internal(
      p_sheet, public.job_bike_has_rim_brakes_internal(tenant.id, p_bike_id, lines.list, p_sheet), lines.list) gap
   where tenant.id is not null
     and not exists (
       select 1 from public.mechanic_job_declined_items mark
        where mark.tenant_id = tenant.id
          and mark.operation_key = 'gap:' || (select here.id from here) || ':' || gap.key
          and mark.dismissed_at is not null
          and mark.note = gap.reason)
   order by gap.ord
$$;

-- Si una opción calza con la bici, por la medida que dice su nombre: las velocidades, el
-- aro, el disco o si es de ruta. Nulo cuando la ficha o el nombre no lo dicen.
create function public.job_option_fits_internal(p_key text, p_name text, p_bike jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  with said as (
    select translate(lower(p_name), 'áéíóúüñ,', 'aeiouun.') as name,
           (p_bike->>'speeds')::integer as speeds, (p_bike->>'rotor')::integer as rotor,
           p_bike->>'wheel' as wheel, (p_bike->>'road')::boolean as road
  ), read as (
    select said.*,
           -- «7 SPEED», «6-7Veloc», «7/8V.», «11s».
           regexp_match(said.name, '\m(\d{1,2})(?:[ ]?[-/][ ]?(\d{1,2}))?[ -]?(?:v|vel|veloc|velocidades|speed|speeds|s|sp)\M') as gears,
           (regexp_match(said.name, '\m(12|16|18|20|24|26|27\.5|28|29|650|700)(?:"|c|b)?[ ]?x'))[1] as tire,
           (regexp_match(said.name, '\m(140|160|180|203)'))[1]::integer as disc
      from said
  )
  select case
    when p_key = 'pads:brakes' then case when read.road is null then null when read.name ~ '\mruta\M' then read.road when read.road then null else true end
    when p_key = 'rotor:brakes' then read.disc = read.rotor
    when p_key = 'tire:tires' then case read.wheel when '700' then read.tire in ('700', '28') else read.tire = read.wheel end
    -- Una cadena angosta no va en un piñón de 7: 6, 7 y 8 usan la misma.
    when p_key = 'chain:chain' then case
      when read.name ~ '(\m1 ?v|hv ?-?410|\m1/8\M|fixie)' then read.speeds = 1
      when read.name ~ '(hv ?-?408|\m[xz] ?8|\m[678] ?(v|s))' then read.speeds between 5 and 8
      when read.name ~ '(\m[xz] ?9|\m9 ?(v|s))' then read.speeds = 9
      when read.name ~ '(\m[xz] ?10|\m10 ?(v|s))' then read.speeds = 10
      when read.name ~ '(\m[xz] ?11|\m11 ?(v|s))' then read.speeds = 11
      when read.name ~ '(\m[xz] ?12|\m12 ?(v|s))' then read.speeds = 12 end
    when p_key in ('sprockets:sprockets', 'shifter:shifting', 'derailleur:shifting') and read.gears[1]::integer between 5 and 13
      then read.speeds between read.gears[1]::integer and greatest(coalesce(read.gears[2], read.gears[1])::integer, read.gears[1]::integer)
  end
  from read
$$;

-- Con qué se resuelve: lo que el taller tiene y más usa para esa pieza. Un repuesto, de su
-- categoría: lo que calza, primero lo que hay en stock y sin lo que dice otra medida. Un
-- servicio, de su parte y sin las mantenciones completas. `p_search` es el de la fila:
-- dice si la bici frena con patines o con pastillas.
create function public.job_diagnosis_gap_options_v1(p_key text, p_search text default null, p_bike_id uuid default null, p_side text default 'none')
returns table (product_id uuid, name text, price numeric, stock integer, used integer, service boolean, fits boolean)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with tenant as (
    select public.user_tenant_id() as id
  ), ask as (
    select ask.part, ask.service, ask.covers
      from public.job_sheet_asks_internal('{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
     where ask.key = p_key
     limit 1
  ), bike as (
    select jsonb_build_object(
             'speeds', coalesce((regexp_match(sheet.data->>'drivetrainConfig', 'x(\d{1,2})$'))[1]::integer,
                         case when sheet.data->>'drivetrainConfig' = 'singlespeed' then 1
                              when sheet.data->>'drivetrainSpeeds' ~ '^([1-9]|1[0-3])$' then (sheet.data->>'drivetrainSpeeds')::integer end),
             'rotor', case when sheet.data->>(case p_side when 'front' then 'frontRotorSizeMm' else 'rearRotorSizeMm' end) ~ '^\d{3}$'
                        then (sheet.data->>(case p_side when 'front' then 'frontRotorSizeMm' else 'rearRotorSizeMm' end))::integer end,
             'road', case when sheet.data->>'rimBrakeFamily' like 'road%' then true when sheet.data->>'rimBrakeFamily' is not null then false end,
             'wheel', (regexp_match(replace(bike.wheel_size, ',', '.'), '(12|16|18|20|24|26|27\.5|28|29|650|700)'))[1]) as said
      from tenant
      join public.bikes bike on bike.id = p_bike_id and bike.tenant_id = tenant.id
      left join public.bike_profiles profile on profile.bike_id = bike.id and profile.tenant_id = tenant.id
      cross join lateral (select case when jsonb_typeof(profile.technical_profile->'values') = 'object' then profile.technical_profile->'values' else '{}'::jsonb end as data) sheet
  ), found as (
    select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')) as name, product.price, false as service,
           greatest(coalesce(product.inventory_qty, 0), 0) as stock
      from tenant
      join ask on not ask.service
      join public.product_categories category on category.tenant_id = tenant.id
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') ~ ask.covers
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') !~ '(/ calipers|/ herraduras|/ frenos hidraulicos|/ kits|/ biela izquierda|/ catalina)'
      join public.products product on product.category_id = category.id and product.tenant_id = tenant.id
     where product.is_active and product.price > 0 and not coalesce(product.is_service, false)
       and case p_key
             when 'pads:brakes' then product.name !~* 'el[eé]ctrico' and case
               when p_search like 'patin%' then product.name ~* '(pat[ií]n|zapata|goma)'
               when p_search like 'pastilla%' then product.name ~* 'pastilla' else true end
             when 'shifter:shifting' then product.name ~* '(cambio|shifter|vel|speed)' else true end
    union all
    select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')), product.price, true, null
      from tenant
      join ask on ask.service
      join public.products product on product.tenant_id = tenant.id and product.is_service
      cross join lateral public.job_line_kind_internal(tenant.id, product.id, 'service', null, product.name) kind
     where product.is_active and product.price > 0 and kind.part = ask.part and not kind.whole
  ), counted as (
    select found.*, (select count(distinct item.job_id)::integer from public.mechanic_job_items item
                      where item.tenant_id = (select tenant.id from tenant)
                        and (item.product_id = found.id or item.service_product_id = found.id)
                        and item.created_at > now() - interval '1 year') as used,
           case when not found.service then public.job_option_fits_internal(p_key, found.name, (select bike.said from bike)) end as fits
      from found
  )
  select counted.id, counted.name, counted.price, counted.stock, counted.used, counted.service, counted.fits
    from counted
   where coalesce(counted.fits, true)
   order by counted.fits desc nulls last, coalesce(counted.stock > 0, true) desc, counted.used desc, counted.price, counted.name
   limit 5
$$;

-- «No hace falta», y su vuelta atrás. Vale mientras el diagnóstico diga lo mismo.
create function public.dismiss_job_diagnosis_gap_v1(p_job_bike_id uuid, p_key text, p_name text, p_reason text, p_dismissed boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_job_bike public.mechanic_job_bikes%rowtype;
  v_key text := 'gap:' || p_job_bike_id || ':' || btrim(coalesce(p_key, ''));
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  select job_bike.* into v_job_bike
    from public.mechanic_job_bikes job_bike
   where job_bike.id = p_job_bike_id and job_bike.tenant_id = v_tenant;
  if not found then
    raise exception 'Esa bicicleta ya no está en el trabajo.' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.job_sheet_asks_internal(
       '{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
      where ask.key = btrim(p_key)) or nullif(btrim(p_reason), '') is null then
    raise exception 'Eso no lo pide el diagnóstico.' using errcode = '22023';
  end if;

  insert into public.mechanic_job_declined_items as mark (
    tenant_id, job_id, item_id, job_bike_id, bike_id, product_name, item_type, quantity, unit_price, total_price,
    item, note, declined_by, operation_key, origin, dismissed_at, dismissed_by
  ) values (
    v_tenant, v_job_bike.job_id, md5(v_key)::uuid, v_job_bike.id, v_job_bike.bike_id,
    left(coalesce(nullif(btrim(p_name), ''), 'Lo que pide el diagnóstico'), 120), 'service', 1, 0, 0,
    jsonb_build_object('gap', btrim(p_key)), left(btrim(p_reason), 200), auth.uid(), v_key, 'sheet',
    case when p_dismissed then clock_timestamp() end, case when p_dismissed then auth.uid() end
  )
  on conflict (tenant_id, operation_key) do update
    set note = excluded.note, dismissed_at = excluded.dismissed_at, dismissed_by = excluded.dismissed_by;
  return jsonb_build_object('dismissed', p_dismissed);
end;
$$;

-- Lo que les falta a unas bicis: lo que se sacó y, en los trabajos terminados, lo que el
-- diagnóstico pidió y nadie puso (base `sheet`, sin precio).
create or replace function public.bike_pending_work_internal(p_tenant_id uuid, p_bike_ids uuid[], p_job_id uuid default null)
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
             and not public.mechanic_job_resolves_delivery(job.status, job.status_id) as cancelled,
           coalesce(status.stage, public.job_status_default_stage(job.status)) in ('para_retirar', 'cerrado')
             and job.created_at > now() - interval '1 year' as finished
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
       and line.origin not in ('cancelled', 'sheet')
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
  ), listed as (
  select pending.declined_id, pending.item_id, pending.job_id, jobs.job_number, pending.bike_id,
         pending.job_id is not distinct from p_job_id as same_job,
         pending.basis, btrim(regexp_replace(pending.product_name, '\s+', ' ', 'g')) as name,
         public.job_line_short_name_internal(pending.is_service, pending.path, pending.product_name) as short_name,
         public.job_line_customer_detail_internal(pending.item_type, pending.side, pending.item->'service_configuration_data', true) as detail,
         pending.item_type, pending.product_id, pending.quantity,
         price.today as unit_price, pending.offered as offered_unit_price, round(price.today * pending.quantity) as total,
         pending.part,
         public.job_line_sheet_reason_internal(pending.part, pending.path, pending.is_service, pending.side, sheet.data) as reason,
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
  union all
  -- Lo que el diagnóstico pidió en un trabajo terminado y nadie puso ni ofreció.
  select null, null, gap.job_id, jobs.job_number, gap.bike_id, false, 'sheet', gap.name, gap.name, gap.detail,
         case when gap.service then 'service' else 'product' end, null, gap.quantity, null, null, null, gap.part, gap.reason, null,
         coalesce((select max(pending.left_at) from pending where pending.job_id = gap.job_id), jobs.status_updated_at),
         jsonb_build_object('gap', jsonb_build_object('key', gap.key, 'job_bike_id', gap.job_bike_id, 'search', gap.search,
           'service', gap.service, 'side', gap.side))
    from public.job_gaps_internal(p_tenant_id, array(
           select jobs.id from jobs where jobs.finished and jobs.id is distinct from p_job_id), true) gap
    join jobs on jobs.id = gap.job_id
   where gap.bike_id = any (p_bike_ids)
     -- Una cadena sucia o un freno que suena son de ese día; el desgaste no se arregla solo.
     and gap.key not in ('dirt:cleaning', 'brake:brakes')
  )
  select listed.*
    from listed
   order by listed.same_job desc, listed.left_at desc, listed.total desc nulls last, listed.name
$$;

-- Lo que el diagnóstico pide en los trabajos en curso, para «Hoy». Es una ayuda de la
-- tarjeta: si no se puede leer, la tarjeta sale igual.
create function public.agent_today_missing_internal(p_tenant_id uuid, p_job_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  if coalesce(cardinality(p_job_ids), 0) = 0 then
    return '{}'::jsonb;
  end if;
  return coalesce((
    select jsonb_object_agg(per_job.job_id, jsonb_build_object('asks', per_job.asks))
      from (
        select gap.job_id, jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', gap.name, 'detail', gap.detail,
                 'reason', gap.reason, 'quantity', gap.quantity)) order by gap.ord) as asks
          from public.job_gaps_internal(p_tenant_id, p_job_ids) gap
         group by gap.job_id
      ) per_job), '{}'::jsonb);
exception when others then
  raise warning 'agent_today_missing_internal: %', sqlerrm;
  return '{}'::jsonb;
end;
$$;

create or replace function public.agent_today_pending_internal(p_tenant_id uuid, p_job_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  if coalesce(cardinality(p_job_ids), 0) = 0 then
    return '{}'::jsonb;
  end if;
  return coalesce((
    with bikes as (
      select distinct job.id as job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id
        from public.mechanic_jobs job
        left join public.mechanic_job_bikes job_bike on job_bike.job_id = job.id and job_bike.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id
         and job.id = any (p_job_ids)
    ), pending as materialized (
      select * from public.bike_pending_work_internal(
        p_tenant_id, array(select distinct bikes.bike_id from bikes where bikes.bike_id is not null))
    ), named as (
      -- Dos filas de lo mismo, adelante y atrás, se cuentan en una.
      select bikes.job_id, pending.short_name as name, sum(pending.quantity) as quantity, sum(pending.total) as total,
             nullif(string_agg(distinct pending.reason, ' · '), '') as reason, bool_or(pending.basis <> 'job') as told
        from bikes join pending on pending.bike_id = bikes.bike_id and pending.basis <> 'sheet'
       group by bikes.job_id, pending.short_name
    ), offered as (
      select named.job_id, jsonb_build_object('count', count(*), 'total', sum(named.total),
               'lines', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', named.name, 'quantity', named.quantity,
                 'total', named.total, 'reason', named.reason, 'told', named.told)) order by named.reason is null, named.total desc, named.name)) as data
        from named group by named.job_id
    ), asked as (
      -- Lo que pidió el diagnóstico y nadie puso no tiene precio todavía: va aparte.
      select bikes.job_id, jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', pending.name, 'detail', pending.detail,
               'reason', pending.reason, 'quantity', pending.quantity)) order by pending.part, pending.name) as asks
        from bikes join pending on pending.bike_id = bikes.bike_id and pending.basis = 'sheet'
       group by bikes.job_id
    )
    select jsonb_object_agg(coalesce(offered.job_id, asked.job_id),
             coalesce(offered.data, '{"count": 0, "total": 0, "lines": []}'::jsonb)
             || case when asked.asks is null then '{}'::jsonb else jsonb_build_object('asks', asked.asks) end)
      from offered full join asked on asked.job_id = offered.job_id), '{}'::jsonb);
exception when others then
  raise warning 'agent_today_pending_internal: %', sqlerrm;
  return '{}'::jsonb;
end;
$$;

-- «Patines de freno (Gastados adelante y atrás), Cadena (Muy gastada) y 2 más».
create function public.agent_today_asks_text_internal(p_asks jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select string_agg(ask.item->>'name' || coalesce(' (' || (ask.item->>'reason') || coalesce(' ' || lower(ask.item->>'detail'), '') || ')', ''), ', ' order by ask.n)
           filter (where ask.n <= 4)
         || case when count(*) > 4 then ' y ' || (count(*) - 4) || ' más' else '' end
    from jsonb_array_elements(case when jsonb_typeof(p_asks) = 'array' then p_asks else '[]'::jsonb end) with ordinality ask(item, n)
  having count(*) > 0
$$;

-- Lo que le falta a la bici que se retira, en un renglón: primero lo que pidió el
-- diagnóstico y nadie ofreció, que no tiene precio.
create function public.agent_today_undone_text_internal(p_pending jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with parts as (
    select public.agent_today_asks_text_internal(p_pending->'asks') as asked,
           public.agent_today_asks_text_internal(p_pending->'lines') as offered,
           nullif((p_pending->>'total')::numeric, 0) as total,
           (select string_agg(lower(ask.item->>'name'), ' y ' order by ask.n)
              from jsonb_array_elements(case when jsonb_typeof(p_pending->'asks') = 'array' then p_pending->'asks' else '[]'::jsonb end)
                   with ordinality ask(item, n)) as unpriced,
           coalesce((select bool_or((line.item->>'told')::boolean)
              from jsonb_array_elements(case when jsonb_typeof(p_pending->'lines') = 'array' then p_pending->'lines' else '[]'::jsonb end)
                   line(item)), false) as told
  )
  select 'quedó sin hacer: ' || concat_ws(', ', parts.asked, parts.offered)
         || coalesce(', costaría ' || public.agent_money_internal(parts.total) || coalesce(' más ' || parts.unpriced, ''), '')
         || case when parts.told then '' else ', no se le ofreció' end
    from parts
   where coalesce(parts.asked, parts.offered) is not null
$$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_work_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), active as (
    select a.job_id, a.job_number, a.intake_kind, a.deadline
      from public.workshop_active_jobs_internal_v1(p_tenant_id) a
  ), plans as (
    select p.job_id, p.plan
      from public.mechanic_job_step_plans_internal(
             p_tenant_id, coalesce((select array_agg(job_id) from active), '{}'::uuid[])) p
  ), chats as materialized (
    select * from public.agent_today_chats_internal(p_tenant_id, p_now)
  ), asks as materialized (
    -- Lo que Claude leyó en un chat y todavía nadie resolvió.
    select action.id, action.kind, action.job_id, action.conversation_id, action.payload, action.quote, action.created_at,
           jsonb_typeof(coalesce(nullif(action.payload->'lineas', '[]'::jsonb), nullif(action.payload->'cambios', '[]'::jsonb)))
             is not distinct from 'array' as has_lines,
           -- En qué paso está el trabajo según el chat. El sí escrito a un
           -- presupuesto también es un paso.
           case when action.kind = 'quote_approval' then 'approve' else action.payload->>'paso' end as step,
           public.chat_review_task_closes_with_internal(action.payload) as closes_with,
           public.chat_review_is_complaint_internal(action.payload, action.quote) as complaint,
           told.at as told_at, told.item as told,
           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action
      left join lateral (
        select m.created_at as at, jsonb_strip_nulls(jsonb_build_object('at', m.created_at, 'from_customer', m.message_direction = 'inbound',
                 'by', case when m.message_direction = 'outbound'
                   then nullif(split_part(btrim(coalesce(public.erp_actor_display_name(m.sender_id, m.tenant_id), '')), ' ', 1), '') end)) as item
          from public.messages m
         where m.tenant_id = p_tenant_id
           and m.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)) told on true
     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized (
    -- Pasada su hora deja de mandar en la lista: si la bici sigue aquí, vuelve
    -- a su lugar y dice que quedó de venir.
    select visit.*, (visit.expected_from at time zone zone.z)::date = (p_now at time zone zone.z)::date
             and visit.expected_to > p_now - interval '1 hour' as today,
           jsonb_strip_nulls(jsonb_build_object('id', visit.id, 'from', visit.expected_from, 'to', visit.expected_to,
             'purpose', visit.purpose, 'said', visit.said, 'said_at', visit.said_at)) as item
      from public.customer_visits visit cross join zone
     where visit.tenant_id = p_tenant_id and visit.replaced_at is null
       and (visit.expected_to at time zone zone.z)::date >= (p_now at time zone zone.z)::date
       and visit.expected_from < p_now + interval '8 days'
  ), missing as materialized (
    select public.agent_today_missing_internal(p_tenant_id, array(
             select plans.job_id from plans where plans.plan->>'stage' in ('recepcion', 'con_cliente', 'taller'))) as by_job
  ), jobs as materialized (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
           -- Como se llama en la tabla de este taller.
           (select status.name from public.job_statuses status
             where status.id = job.status_id and status.tenant_id = p_tenant_id) as status_name,
           plans.plan#>>'{steps,0,code}' as step,
           coalesce((plans.plan->>'balance')::numeric, 0) as balance,
           coalesce((plans.plan->>'total')::numeric, 0) as total,
           customer.id as customer_id, customer.name as customer_name,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike,
           chat.conversation_id, chat.last_at as chat_at, chat.last_text, chat.last_from_customer, chat.channel,
           chat.answered_sequence, chat.asked_at, chat.asked_text, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(chat.promised, false) as promised, job.status_updated_at,
           (plans.plan#>>'{facts,finished_at}')::timestamptz as finished_at,
           (plans.plan#>>'{facts,received_at}')::timestamptz as received_at,
           (plans.plan#>>'{facts,queued_at}')::timestamptz as queued_at,
           (plans.plan->>'quote_sent_at')::timestamptz as quote_sent_at,
           missing.by_job->(active.job_id::text) as missing,
           lines.id as lines_id, lines.created_at as lines_at,
           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at, lines.messages)
             || jsonb_strip_nulls(jsonb_build_object('total_after', case when lines.id is not null then (
                  select coalesce((plans.plan->>'total')::numeric, 0) + public.chat_review_lines_delta_internal(lines.payload)
                    from public.mechanic_job_items item
                   where item.tenant_id = p_tenant_id and item.job_id = active.job_id
                  having abs(coalesce(sum(item.quantity * item.unit_price), 0) - coalesce((plans.plan->>'total')::numeric, 0)) < 1) end)) as lines_item,
           public.agent_today_ask_internal(reply.id, reply.payload, reply.quote, reply.created_at, reply.messages) as reply_item,
           public.agent_today_ask_internal(quoting.id, quoting.payload, quoting.quote, quoting.created_at, quoting.messages) as quoting_item,
           said.id as said_id, said.step as said_step, said.told_at as said_at,
           public.agent_today_ask_internal(said.id, said.payload, said.quote, said.created_at, said.messages) as said_ask,
           case when said.id is not null then coalesce(said.told, '{}'::jsonb)
             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      cross join missing
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.has_lines order by a.created_at desc limit 1) lines on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and (a.closes_with = 'reply' or a.complaint) order by a.created_at desc limit 1) reply on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and a.closes_with = 'quote' order by a.created_at desc limit 1) quoting on true
      left join lateral (
        -- El chat va más adelante que la tabla, y nadie movió el trabajo desde
        -- que Claude lo leyó.
        select a.* from asks a where a.job_id = active.job_id and a.step is not null
           and public.chat_review_step_pending_internal(job, a.step)
           and coalesce(job.status_updated_at, job.created_at) <= a.created_at
         order by a.created_at desc limit 1) said on true
      left join lateral (
        -- Quien viene a dejar otra bici no viene por este trabajo.
        select v.id, v.expected_from, v.today, v.item from visits v
         where v.job_id = active.job_id
            or (v.job_id is null and v.customer_id = job.customer_id and v.purpose <> 'dropoff')
         order by v.expected_from limit 1) visit on true
  ), picked as materialized (
    select jobs.job_id, pick.place, pick.kind, pick.grp, pick.rank, pick.sort_at
      from jobs
      cross join lateral (
        select v.place, v.kind, v.grp, v.rank, v.sort_at
          from (values
            -- Lo acordado en el chat con líneas que el trabajo no tiene, o con
            -- otro precio.
            (1, 'job_lines', 'first', 10, jobs.lines_at, jobs.lines_id is not null),
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),
            -- El taller ya lo dijo en el chat y falta en la tabla. Va con el tipo
            -- de siempre para las versiones que no conocen `said`.
            (3, case jobs.stage when 'taller' then 'job_workshop' when 'recepcion' then 'job_diagnose' when 'para_retirar' then 'job_pickup'
                  else case when jobs.visit_today then 'visit' else 'ask' end end,
                case when jobs.visit_today then 'pickup' else 'first' end, case when jobs.visit_today then 4 else 12 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.said_at),
                jobs.said_step in ('finish', 'decline', 'deliver', 'approve')),
            (4, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null))),
            -- El presupuesto salió sin algo que pide el diagnóstico: antes de que
            -- conteste es cuando sirve.
            (4.5, 'job_quote', 'first', 35, jobs.quote_sent_at,
                jobs.missing is not null and jobs.stage = 'con_cliente' and jobs.quote_sent_at > p_now - interval '4 days'),
            -- Terminada, y quedó de venir o se conversó hace poco.
            (5, 'job_pickup', 'pickup', case when jobs.visit_today then 5 when jobs.visit_id is null then 10 else 30 end,
                jobs.visit_from,
                jobs.stage = 'para_retirar'
                and (jobs.visit_id is not null or jobs.chat_at > p_now - interval '72 hours')),
            -- Primero la que vienen a buscar hoy, después la prometida, después
            -- la que ya está en curso.
            (6, 'job_workshop', 'workshop', case when jobs.visit_today then 2
                                                 when jobs.deadline < p_now + interval '1 day' then 5
                                                 when jobs.status_code = 'EN_CURSO' then 10 else 20 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.deadline, jobs.queued_at, jobs.received_at),
                jobs.stage = 'taller' and jobs.status_code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS')),
            (7, 'job_diagnose', 'workshop', case when jobs.visit_today then 3 else 60 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.received_at),
                jobs.stage = 'recepcion' and coalesce(jobs.intake_kind, '') in ('bike', 'component')
                and jobs.quote_sent_at is null),
            -- Viene hoy por un trabajo que ninguna regla de arriba muestra.
            (8, 'visit', 'pickup', 5, jobs.visit_from, jobs.visit_today),
            (9, 'job_unclaimed', 'calm', 20, jobs.finished_at, jobs.stage = 'para_retirar'),
            (10, 'job_paused', 'calm', 30, jobs.status_updated_at,
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),
            (11, 'job_no_answer', 'calm', 40, jobs.quote_sent_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at < p_now - interval '4 days'
                and coalesce(jobs.chat_at, jobs.quote_sent_at) < p_now - interval '3 days'),
            (12, 'job_open_quote', 'calm', 50, jobs.received_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at is null
                and jobs.received_at < p_now - interval '10 days')
          ) v(place, kind, grp, rank, sort_at, applies)
         where v.applies
         order by v.place
         limit 1) pick
  )
  select case
           -- Desde que contestó una persona: más mensajes del cliente son la
           -- misma cosa por hacer.
           when picked.place = 2 then 'job:' || jobs.job_id || ':reply:' || jobs.answered_sequence
           when picked.place = 1 then 'ask:' || jobs.lines_id
           when picked.place = 3 then 'ask:' || jobs.said_id
           when picked.place = 8 then 'visit:' || jobs.visit_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case when picked.place = 2 then jobs.asked_at when picked.place in (1, 3) then null
              when picked.place = 8 then (jobs.visit_item->>'said_at')::timestamptz else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
             'stage', jobs.stage, 'status', jobs.status_code, 'status_name', jobs.status_name, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case case when picked.place = 4.5 then 'sent' else picked.kind end
               when 'sent' then jobs.quote_sent_at when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'said', jobs.said_item,
           'missing', jobs.missing || jsonb_strip_nulls(jsonb_build_object('sent', case when picked.place = 4.5 then jobs.quote_sent_at end)),
           'chat', case
             when picked.place = 2 then jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case picked.place when 1 then jobs.lines_item when 2 then jobs.reply_item when 3 then jobs.said_ask
                                    when 4 then coalesce(jobs.quoting_item, jobs.reply_item) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo. Si Claude ya leyó qué pide, va
  -- con ese título.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'ask', (select public.agent_today_ask_internal(a.id, a.payload, a.quote, a.created_at, a.messages) from asks a
                    where a.conversation_id = c.conversation_id and a.kind = 'task' and (a.closes_with = 'reply' or a.complaint)
                    order by a.created_at desc limit 1),
           'chat', jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
   where c.waits_answer
     and not exists (select 1 from jobs where jobs.conversation_id = c.conversation_id)

  union all
  -- Quien quedó de venir hoy y no es por un trabajo que ya está en la lista.
  select 'visit:' || v.id, 'visit', 'pickup', 'shop', 5::numeric, v.expected_from, v.said_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', v.customer_id, 'name', coalesce(customer.name, c.contact_name)),
           'conversation_id', v.conversation_id, 'visit', v.item))
    from visits v
    left join public.customers customer on customer.id = v.customer_id and customer.tenant_id = p_tenant_id
    left join chats c on c.conversation_id = v.conversation_id
   where v.today
     and not exists (select 1 from jobs where jobs.visit_id = v.id or jobs.job_id = v.job_id
                       or (v.purpose <> 'dropoff' and jobs.customer_id = v.customer_id))
     -- Ya vino: su trabajo se abrió o se cerró después de que lo dijo, también
     -- si se llevó la bici sin arreglarla.
     and not exists (
       select 1 from public.mechanic_jobs job
        where job.tenant_id = p_tenant_id and job.customer_id = v.customer_id and job.deleted_at is null
          and greatest(job.created_at, job.delivered_at,
                case when not exists (select 1 from active where active.job_id = job.id) then job.status_updated_at end) > v.said_at)

  union all
  -- Lo que Claude leyó y no es lo que ya dice la fila de su trabajo o de su chat.
  -- Un reclamo no espera a que haya calma.
  select 'ask:' || asks.id, 'ask', case when asks.complaint then 'first' else 'calm' end, 'shop',
         case when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asks.conversation_id,
           'job', (select jsonb_build_object('id', job.id, 'number', job.job_number,
                     'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''))
                     from public.mechanic_jobs job
                     left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
                    where job.id = asks.job_id and job.tenant_id = p_tenant_id),
           'customer', coalesce(
             case when jobs.customer_id is not null then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
             (select jsonb_build_object('id', c.customer_id, 'name', coalesce(customer.name, c.contact_name))
                from chats c
                left join public.customers customer on customer.id = c.customer_id and customer.tenant_id = p_tenant_id
               where c.conversation_id = asks.conversation_id limit 1)),
           'ask', public.agent_today_ask_internal(asks.id, asks.payload, asks.quote, asks.created_at, asks.messages)))
    from asks
    left join jobs on jobs.job_id = asks.job_id
    left join picked on picked.job_id = asks.job_id
   where asks.kind = 'task'
     and not ((asks.closes_with = 'reply' or asks.complaint)
              and exists (select 1 from chats c where c.conversation_id = asks.conversation_id and c.waits_answer)
              and (jobs.job_id is null or picked.place = 2))
     and (jobs.job_id is null
          or (not asks.has_lines and asks.step is null
              -- El presupuesto ya es la fila del trabajo, o lo será.
              and not (asks.closes_with = 'quote' and jobs.step in ('prepare_quote', 'send_quote', 'resend_quote'))
              and not (picked.place = 4 and asks.closes_with = 'reply')))
$function$;

revoke all on function public.job_sheet_asks_internal(jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.job_sheet_gaps_internal(jsonb, boolean, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_gap_lines_internal(uuid, jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_bike_has_rim_brakes_internal(uuid, uuid, jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_line_left_for_real_internal(public.mechanic_job_declined_items) from public, anon, authenticated, service_role;
revoke all on function public.job_option_fits_internal(text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_gaps_internal(uuid, uuid[], boolean) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_missing_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_asks_text_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_undone_text_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) from public, anon, service_role;
revoke all on function public.dismiss_job_diagnosis_gap_v1(uuid, text, text, text, boolean) from public, anon, service_role;
revoke all on function public.job_diagnosis_gap_options_v1(text, text, uuid, text) from public, anon, service_role;
grant execute on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) to authenticated;
grant execute on function public.dismiss_job_diagnosis_gap_v1(uuid, text, text, text, boolean) to authenticated;
grant execute on function public.job_diagnosis_gap_options_v1(text, text, uuid, text) to authenticated;

notify pgrst, 'reload schema';

commit;
