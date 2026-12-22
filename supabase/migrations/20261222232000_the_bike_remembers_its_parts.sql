-- La memoria de la bici se calcula desde sus trabajos; ya no se guarda aparte (2026-12-22, R-173).
--
-- Hasta hoy la app, al guardar un trabajo, borraba y volvía a escribir en cuatro tablas lo que
-- la bici tenía puesto y cómo estaba. Fallaba de tres maneras:
--   - Decidía qué era cada repuesto leyendo su nombre: «Pastilla Freno Disco» quedaba como
--     disco. De unas 740 piezas puestas había 180, una de cada cinco equivocada, y de las
--     cámaras, ninguna.
--   - Ponía un sistema en «Atención» porque alguien había escrito algo (561 de 1.084 estados), y
--     en «Sin problemas» porque se había cobrado un servicio.
--   - Dependía del orden y del camino: guardar enero después de marzo, archivar o corregir un
--     trabajo dejaban la bici contando otra cosa.
--
-- Ahora es una lectura. `bike_memory_v1` mira los trabajos de la bici y responde qué tiene
-- puesto, cómo está cada sistema, qué se midió y qué se vio. La misma historia da siempre la
-- misma memoria, porque no hay nada guardado que se pueda atrasar.
--   - Qué pieza es un repuesto lo dice su familia técnica.
--   - Cómo está lo dice la hoja de diagnóstico, y cada problema se cierra con lo que lo arregla.
--   - Lo de General no es de ninguna bici (dueño, 2026-10-01).
--
-- Las tablas `bike_component_lifecycles`, `bike_system_states`, `bike_interventions` y
-- `bike_observations`, con `apply_job_bike_memory_v1`, siguen sólo para las versiones de la app
-- anteriores a la 1.4.0. Se retiran cuando no quede ninguna.
--
-- Ver supabase/tests/the_bike_remembers_its_parts.sql.
begin;
set local lock_timeout = '5s';

-- El sistema de una parte del taller («tires», «chain»…), con su lado: las ruedas adelante son
-- la rueda delantera.
create function public.bike_system_internal(p_part text, p_side text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case
    when p_part = 'brakes' then case when p_side in ('front', 'rear') then p_side || '_brake' else 'brakes' end
    when p_part in ('wheels', 'tires', 'tubes', 'truing', 'hubs') then case when p_side in ('front', 'rear') then p_side || '_wheel' else 'wheels' end
    when p_part in ('drivetrain', 'chain', 'sprockets', 'chainrings', 'shifting', 'cleaning') then 'drivetrain'
    when p_part in ('cockpit', 'headset') then 'cockpit'
    when p_part in ('bottom_bracket', 'suspension') then p_part
    else 'general' end
$$;

-- Qué pieza de la bici es una familia: su parte, su lugar y cuántas caben a la vez (dos, si hay
-- una adelante y otra atrás, o una a cada lado). Lo que no está aquí no queda puesto o no es de la
-- bici: un líquido, un parche, una luz, una piola que puede ser de freno o de cambio.
create function public.bike_part_of_family_internal(p_family text)
returns table(part text, slot_key text, places integer)
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select v.part, v.slot_key, v.places
    from (values
      ('chain', 'drivetrain', 'chain', 1),
      ('cassette', 'drivetrain', 'cassette', 1),
      ('freewheel', 'drivetrain', 'cassette', 1),
      ('fixed_cog', 'drivetrain', 'cassette', 1),
      ('chainring', 'drivetrain', 'chainring', 2),
      ('chainring_guard', 'drivetrain', 'chainring_guard', 1),
      ('chain_guide', 'drivetrain', 'chain_guide', 1),
      ('crankset', 'drivetrain', 'crankset', 1),
      ('crank_arm', 'drivetrain', 'crank_arm', 2),
      ('pedal', 'drivetrain', 'pedal', 1),
      ('rear_derailleur', 'drivetrain', 'rear_derailleur', 1),
      ('front_derailleur', 'drivetrain', 'front_derailleur', 1),
      ('derailleur_hanger', 'drivetrain', 'derailleur_hanger', 1),
      ('derailleur_hanger_extender', 'drivetrain', 'derailleur_hanger_extender', 1),
      ('derailleur_pulley', 'drivetrain', 'derailleur_pulley', 1),
      ('shifter', 'drivetrain', 'shifter', 2),
      ('brake_shift_combined_control', 'drivetrain', 'brake_shift_control', 2),
      ('drivetrain_kit', 'drivetrain', 'drivetrain_kit', 1),
      ('bottom_bracket', 'bottom_bracket', 'bottom_bracket', 1),
      ('bottom_bracket_axle', 'bottom_bracket', 'bottom_bracket_axle', 1),
      ('bottom_bracket_bearing', 'bottom_bracket', 'bottom_bracket_bearing', 2),
      ('bottom_bracket_cup', 'bottom_bracket', 'bottom_bracket_cup', 1),
      ('brake_pad', 'brakes', 'brake_pad', 2),
      ('rotor', 'brakes', 'rotor', 2),
      ('brake_caliper', 'brakes', 'brake_caliper', 2),
      ('brake_lever', 'brakes', 'brake_lever', 2),
      ('complete_brake', 'brakes', 'complete_brake', 2),
      ('rim_brake', 'brakes', 'rim_brake', 2),
      ('hub_brake', 'brakes', 'hub_brake', 2),
      ('brake_mount_adapter', 'brakes', 'brake_mount_adapter', 2),
      ('rotor_mount_adapter', 'brakes', 'rotor_mount_adapter', 2),
      ('hydraulic_hose', 'brakes', 'hydraulic_hose', 2),
      ('tire', 'wheels', 'tire', 2),
      ('tube', 'wheels', 'tube', 2),
      ('rim', 'wheels', 'rim', 2),
      ('hub', 'wheels', 'hub', 2),
      ('hub_axle', 'wheels', 'hub_axle', 2),
      ('wheel', 'wheels', 'wheel', 2),
      ('wheel_retention', 'wheels', 'wheel_retention', 2),
      ('rim_strip', 'wheels', 'rim_strip', 2),
      ('tire_liner', 'wheels', 'tire_liner', 2),
      ('tubeless_tape', 'wheels', 'tubeless_tape', 2),
      ('tubeless_valve', 'wheels', 'tubeless_valve', 2),
      ('training_wheel', 'wheels', 'training_wheel', 1),
      ('headset', 'cockpit', 'headset', 1),
      ('stem', 'cockpit', 'stem', 1),
      ('handlebar', 'cockpit', 'handlebar', 1),
      ('handlebar_covering', 'cockpit', 'handlebar_covering', 1),
      ('grip', 'cockpit', 'grip', 1),
      ('fork', 'suspension', 'fork', 1),
      ('rear_shock', 'suspension', 'rear_shock', 1),
      ('frame', 'general', 'frame', 1),
      ('saddle', 'general', 'saddle', 1),
      ('seatpost', 'general', 'seatpost', 1),
      ('seatpost_shim', 'general', 'seatpost_shim', 1),
      ('seat_clamp', 'general', 'seat_clamp', 1)
    ) v(family, part, slot_key, places)
   where v.family = p_family
$$;

-- Los trabajos de unas bicis. Uno antiguo no tiene fila por bici: es de la bici de la cabecera.
-- `done`: terminó, y lo que lleva quedó puesto. `here`: la bici sigue en el taller, también lista y
-- sin retirar. `asked` es lo que pidió el cliente y `wrote`, lo que escribió el taller.
create function public.bike_jobs_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, job_id uuid, job_bike_id uuid, job_number text, sheet jsonb, asked text, wrote text,
  done boolean, here boolean, arrived_at timestamptz, done_at timestamptz, created_at timestamptz)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(own.bike_id, j.bike_id), j.id, own.id, j.job_number,
         case when jsonb_typeof(own.diagnosis_sheet_data) = 'object' then own.diagnosis_sheet_data end,
         coalesce(nullif(btrim(own.work_requested), ''), case when own.id is null then nullif(btrim(j.client_request), '') end),
         nullif(case when own.id is null
           then concat_ws(E'\n', nullif(btrim(j.diagnosis), ''), nullif(btrim(j.work_performed), ''))
           else concat_ws(E'\n', nullif(btrim(own.diagnosis), ''), nullif(btrim(own.work_performed), ''), nullif(btrim(own.technician_notes), '')) end, ''),
         j.status in ('FINALIZADO', 'ENTREGADO'), j.status not in ('ENTREGADO', 'CANCELADO'),
         coalesce(j.arrival_date, j.created_at),
         coalesce(j.completed_at, j.delivered_at, j.status_updated_at, j.arrival_date, j.created_at), j.created_at
    from public.mechanic_jobs j
    left join public.mechanic_job_bikes own on own.job_id = j.id and own.tenant_id = j.tenant_id
   where j.tenant_id = p_tenant_id and j.deleted_at is null and j.workflow_kind is distinct from 'sale'
     and (own.bike_id = any (p_bike_ids) or (own.id is null and j.bike_id = any (p_bike_ids)))
$$;

-- Cada repuesto que se puso en unas bicis y hasta cuándo estuvo. Lo que el trabajo dejó
-- pendiente no se puso.
--
-- Una pieza tiene un lugar (la cadena) o dos (las cámaras: adelante y atrás). `held` dice qué
-- repuesto, por su número de orden, ocupa cada uno. El que llega saca al de su lugar. Si no se
-- anotó de qué lado iba, va en negativo: se supone que salió el más antiguo, y se corre al otro
-- lugar si después llega uno que sí dice el lado. De un par del que se cambió uno, queda el otro.
create function public.bike_parts_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(line_id uuid, bike_id uuid, job_id uuid, job_number text, product_id uuid, name text, quantity numeric,
  system_key text, slot_key text, n integer, put_at timestamptz, gone_at timestamptz, gone_by uuid)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with recursive parts as materialized (
    select i.id as line_id, job.bike_id, job.job_id, job.job_number, i.product_id, i.product_name as name, i.quantity,
           public.bike_system_internal(part.part, side.key) as system_key, part.slot_key, part.places, side.key as side, job.done_at as put_at,
           part.places = 1 or (i.quantity > 1 and side.key = 'none') as fills,
           row_number() over (partition by job.bike_id, part.slot_key
             order by job.done_at, job.created_at, job.job_id, i.created_at, i.id)::integer as n
      from public.bike_jobs_internal(p_tenant_id, p_bike_ids) job
      join public.mechanic_job_items i
        on i.job_id = job.job_id and i.tenant_id = p_tenant_id and i.job_bike_id is not distinct from job.job_bike_id
       and coalesce(i.item_type, '') <> 'service' and i.service_product_id is null
      join public.product_spec_bindings_internal_v1 b on b.product_id = i.product_id and b.tenant_id = i.tenant_id
      cross join lateral public.bike_part_of_family_internal(b.technical_family) part
      cross join lateral (select translate(lower(coalesce(i.product_name, '')), 'áéíóú', 'aeiou') as name) said
      cross join lateral (select case
          when part.part not in ('brakes', 'wheels') then 'none'
          when i.location_key in ('front', 'rear') then i.location_key
          when said.name ~ '\m(delanter|front)' then 'front'
          when said.name ~ '\m(traser|rear)' then 'rear'
          else 'none' end as key) side
     where job.done and not public.job_part_left_pending_v1(p_tenant_id, job.job_id, job.job_bike_id, i.product_id)
  ), moves as (
    select p.bike_id, p.slot_key, 0 as n, array[0, 0] as held from parts p where p.n = 1
    union all
    select p.bike_id, p.slot_key, p.n, case
             when p.fills then array[p.n, p.n]
             when p.side = 'front' then array[p.n, case when m.held[1] < 0 and m.held[2] <= 0 then least(m.held[1], m.held[2]) else m.held[2] end]
             when p.side = 'rear' then array[case when m.held[2] < 0 and m.held[1] <= 0 then least(m.held[1], m.held[2]) else m.held[1] end, p.n]
             when abs(m.held[1]) <= abs(m.held[2]) then array[-p.n, m.held[2]]
             else array[m.held[1], -p.n] end
      from moves m join parts p on p.bike_id = m.bike_id and p.slot_key = m.slot_key and p.n = m.n + 1
  )
  select p.line_id, p.bike_id, p.job_id, p.job_number, p.product_id, p.name,
         case when one_left.side is null then p.quantity else 1 end,
         case when one_left.side is null then p.system_key else public.bike_system_internal(p.system_key, one_left.side) end,
         p.slot_key, p.n, p.put_at, gone.put_at, gone.line_id
    from parts p
    left join lateral (
      select next.put_at, next.line_id
        from moves m join parts next on next.bike_id = m.bike_id and next.slot_key = m.slot_key and next.n = m.n
       where m.bike_id = p.bike_id and m.slot_key = p.slot_key and m.n > p.n and p.n not in (abs(m.held[1]), abs(m.held[2]))
       order by m.n limit 1) gone on true
    left join lateral (
      select case when last.held[2] > 0 and last.held[1] = p.n then 'front' when last.held[1] > 0 and last.held[2] = p.n then 'rear' else 'none' end as side
        from (select m.held from moves m where m.bike_id = p.bike_id and m.slot_key = p.slot_key order by m.n desc limit 1) last
       where p.places = 2 and p.fills and gone.line_id is null and abs(last.held[1]) <> abs(last.held[2])) one_left on true
$$;

-- Lo que escribió una persona en la nota de un sistema. «Configurar» le agrega sus respuestas
-- («[Servicio guiado: Regulación de Freno] Tipo de freno: V-Brake · Observación: …»); ésas ya están en
-- sus campos y de ahí sólo la observación es escrita.
create function public.bike_note_internal(p_note text) returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select string_agg(piece.said, E'\n' order by piece.n)
    from (select part.n, nullif(btrim(case when part.n = 1 then part.said else substring(part.said from 'Observación:(.*)$') end, E' \n\r\t·'), '') as said
            from regexp_split_to_table(p_note, '\[Servicio guiado:[^\]]*\]') with ordinality part(said, n)) piece
   where piece.said is not null
$$;

-- Lo que una hoja de diagnóstico dice de una bici, problema por problema (`q`). Una pieza puede
-- tener varios a la vez, unas pastillas gastadas y además contaminadas, y mirar uno no contesta el
-- otro: ver que el disco está derecho no dice nada de su espesor.
--   - `level`: 0 está bien, 1 pide atención, 2 es crítico. Es la gravedad del formulario.
--   - Qué lo resuelve, además de una hoja posterior que lo vea bien: poner una pieza de `slots`, un
--     servicio que calce con `work` («parte: nombre») y, si `tuned`, una mantención completa.
--   - `passes`: la suciedad es de ese día; deja de contar cuando la bici se va.
--   - `quiet`: está bien por lo que se contestó de otra cosa; no se nombra.
-- El mecánico también puede marcar el sistema más grave que todo lo que anotó. Esa marca va con su
-- nota o, si no escribió nada, «Sin detalle», y la cierra cualquier trabajo en ese sistema.
create function public.bike_findings_internal(p_sheet jsonb, p_rim boolean)
returns table(ord integer, q text, system_key text, side text, piece text, label text, says text, detail text, level integer,
  slots text[], work text, tuned boolean, passes boolean, quiet boolean)
language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  with problem(ord, q, place, piece, label, field, value, says, level, slots, work, tuned, passes) as (values
    (1, 'pads_wear', 'brakes', 'pads', 'Pastillas', 'pad_wear_percent', 'used', 'Con desgaste', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (1, 'pads_wear', 'brakes', 'pads', 'Pastillas', 'pad_wear_percent', 'worn', 'Gastadas', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (1, 'pads_wear', 'brakes', 'pads', 'Pastillas', 'pad_wear_percent', 'replace', 'Cambio urgente', 2, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (2, 'pads_dirt', 'brakes', 'pads', 'Pastillas', 'pad_contamination_status', 'dirty', 'Sucias', 1, '{brake_pad}', '^brakes: ', true, true),
    (2, 'pads_dirt', 'brakes', 'pads', 'Pastillas', 'pad_contamination_status', 'contaminated', 'Contaminadas', 2, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (2, 'pads_dirt', 'brakes', 'pads', 'Pastillas', 'pad_contamination_status', 'replace', 'Para cambiar', 2, '{brake_pad,brake_caliper,rim_brake,complete_brake}', null, false, false),
    (3, 'rotor_thin', 'brakes', 'rotor', 'Disco', 'rotor_thickness_mm', 'used', 'Con desgaste', 1, '{rotor}', null, false, false),
    (3, 'rotor_thin', 'brakes', 'rotor', 'Disco', 'rotor_thickness_mm', 'replace', 'Delgado', 2, '{rotor}', null, false, false),
    (4, 'rotor_true', 'brakes', 'rotor', 'Disco', 'rotor_trueness_status', 'attention', 'Algo desviado', 1, '{rotor}', '(centrado|enderez|rectific|alinea).*(rotor|disco)', false, false),
    (4, 'rotor_true', 'brakes', 'rotor', 'Disco', 'rotor_trueness_status', 'misaligned', 'Desviado', 1, '{rotor}', '(centrado|enderez|rectific|alinea).*(rotor|disco)', false, false),
    (4, 'rotor_true', 'brakes', 'rotor', 'Disco', 'rotor_trueness_status', 'replace', 'Para cambiar', 2, '{rotor}', null, false, false),
    (5, 'rotor_dirt', 'brakes', 'rotor', 'Disco', 'rotor_contamination_status', 'dirty', 'Sucio', 1, '{rotor}', '^brakes: ', true, true),
    (5, 'rotor_dirt', 'brakes', 'rotor', 'Disco', 'rotor_contamination_status', 'contaminated', 'Contaminado', 2, '{rotor}', 'contamin.*(rotor|disco)', false, false),
    (5, 'rotor_dirt', 'brakes', 'rotor', 'Disco', 'rotor_contamination_status', 'replace', 'Para cambiar', 2, '{rotor}', null, false, false),
    (6, 'low_power', 'brakes', 'brake', 'Freno', 'low_power', 'yes', 'Frena poco', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', 'purg|sangr|^brakes: .*(regul|ajust|mantenc|piola|contamin)|(piola|funda).*freno', true, false),
    (7, 'spongy_lever', 'brakes', 'brake', 'Freno', 'spongy_lever', 'yes', 'Manilla esponjosa', 1, '{brake_caliper,brake_lever,complete_brake}', 'purg|sangr|^brakes: .*mantenc', false, false),
    (8, 'intermittent', 'brakes', 'brake', 'Freno', 'intermittent', 'yes', 'Frena a ratos', 1, '{brake_pad,brake_caliper,rim_brake,complete_brake}', 'purg|sangr|^brakes: .*(regul|ajust|mantenc|piola|contamin)|(piola|funda).*freno', true, false),
    (9, 'rubbing', 'brakes', 'brake', 'Freno', 'rubbing', 'yes', 'Roza', 1, '{rotor,complete_brake}', '^brakes: .*(regul|ajust|mantenc)|(centrado|enderez|rectific|alinea).*(rotor|disco)', true, false),
    (10, 'vibration', 'brakes', 'brake', 'Freno', 'vibration', 'yes', 'Vibra', 1, '{brake_pad,rotor,rim_brake,complete_brake}', '^brakes: .*(regul|ajust|mantenc)|(centrado|enderez|rectific|alinea).*(rotor|disco)', true, false),
    (11, 'noise', 'brakes', 'brake', 'Freno', 'noise', 'yes', 'Suena', 1, '{brake_pad,rotor,rim_brake,complete_brake}', '^brakes: .*(regul|ajust|mantenc|contamin|limpi)|(centrado|enderez|rectific|alinea).*(rotor|disco)', true, false),
    (12, 'chain_wear', 'drivetrain', 'chain', 'Cadena', 'chain_wear', 'worn', 'Gastada', 1, '{chain,drivetrain_kit}', null, false, false),
    (12, 'chain_wear', 'drivetrain', 'chain', 'Cadena', 'chain_wear', 'replace', 'Muy gastada', 2, '{chain,drivetrain_kit}', null, false, false),
    (13, 'cassette', 'drivetrain', 'cassette', 'Piñón', 'cassette_condition', 'attention', 'Con desgaste', 1, '{cassette,drivetrain_kit}', null, false, false),
    (13, 'cassette', 'drivetrain', 'cassette', 'Piñón', 'cassette_condition', 'worn', 'Gastado', 1, '{cassette,drivetrain_kit}', null, false, false),
    (13, 'cassette', 'drivetrain', 'cassette', 'Piñón', 'cassette_condition', 'replace', 'Para cambiar', 2, '{cassette,drivetrain_kit}', null, false, false),
    (14, 'chainring', 'drivetrain', 'chainring', 'Volante', 'chainring_condition', 'attention', 'Con desgaste', 1, '{chainring,crankset}', null, false, false),
    (14, 'chainring', 'drivetrain', 'chainring', 'Volante', 'chainring_condition', 'worn', 'Gastado', 1, '{chainring,crankset}', null, false, false),
    (14, 'chainring', 'drivetrain', 'chainring', 'Volante', 'chainring_condition', 'replace', 'Para cambiar', 2, '{chainring,crankset}', null, false, false),
    (15, 'rear_derailleur', 'drivetrain', 'derailleur', 'Cambio trasero', 'rear_derailleur_condition', 'bent', 'Doblado', 2, '{rear_derailleur,derailleur_hanger}', '(postiza|patilla|colgador)', false, false),
    (15, 'rear_derailleur', 'drivetrain', 'derailleur', 'Cambio trasero', 'rear_derailleur_condition', 'replace', 'Para cambiar', 2, '{rear_derailleur}', null, false, false),
    (16, 'rear_derailleur_tune', 'drivetrain', 'derailleur', 'Cambio trasero', 'rear_derailleur_condition', 'attention', 'Requiere ajuste', 1, '{rear_derailleur}', '^shifting: ', true, false),
    (17, 'front_derailleur', 'drivetrain', 'derailleur', 'Cambio delantero', 'front_derailleur_condition', 'bent', 'Doblado', 2, '{front_derailleur}', null, false, false),
    (17, 'front_derailleur', 'drivetrain', 'derailleur', 'Cambio delantero', 'front_derailleur_condition', 'replace', 'Para cambiar', 2, '{front_derailleur}', null, false, false),
    (18, 'front_derailleur_tune', 'drivetrain', 'derailleur', 'Cambio delantero', 'front_derailleur_condition', 'attention', 'Requiere ajuste', 1, '{front_derailleur}', '^shifting: ', true, false),
    (19, 'shifter', 'drivetrain', 'shifter', 'Manilla de cambio', 'shifter_condition', 'replace', 'Para cambiar', 2, '{shifter,brake_shift_control}', null, false, false),
    (20, 'shifter_tune', 'drivetrain', 'shifter', 'Manilla de cambio', 'shifter_condition', 'attention', 'Imprecisa', 1, '{shifter,brake_shift_control}', '^shifting: ', true, false),
    (20, 'shifter_tune', 'drivetrain', 'shifter', 'Manilla de cambio', 'shifter_condition', 'sticky', 'Pegada', 1, '{shifter,brake_shift_control}', '^shifting: .*mantenc|manilla|shifter|mando', true, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'frayed', 'Deshilachadas', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'corroded', 'Oxidadas', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'housing_damaged', 'Funda dañada', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (21, 'cable', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'replace', 'Para cambiar', 2, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (22, 'cable_drag', 'drivetrain', 'cable', 'Piolas de cambio', 'cable_condition', 'high_friction', 'Duras', 1, '{}', '^shifting: .*(piola|funda)|(piola|funda).*cambios', false, false),
    (24, 'lube', 'drivetrain', 'lube', 'Transmisión', 'chain_lubrication_status', 'dry', 'Seca', 1, '{}', '^cleaning: |limpi|lubric', true, true),
    (24, 'lube', 'drivetrain', 'lube', 'Transmisión', 'chain_lubrication_status', 'dirty', 'Sucia', 1, '{}', '^cleaning: |limpi', true, true),
    (24, 'lube', 'drivetrain', 'lube', 'Transmisión', 'chain_lubrication_status', 'contaminated', 'Muy sucia', 2, '{}', '^cleaning: |limpi', true, true),
    (25, 'tire', 'wheels', 'tire', 'Neumático', 'tire_condition', 'worn', 'Gastado', 1, '{tire}', null, false, false),
    (25, 'tire', 'wheels', 'tire', 'Neumático', 'tire_condition', 'damaged', 'Dañado', 2, '{tire}', null, false, false),
    (25, 'tire', 'wheels', 'tire', 'Neumático', 'tire_condition', 'replace', 'Para cambiar', 2, '{tire}', null, false, false),
    (26, 'wheel_true', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'attention', 'Descentrada', 1, '{wheel}', '^truing: (?!.*(rotor|disco))', true, false),
    (26, 'wheel_true', 'wheels', 'wheel', 'Rueda', 'spoke_condition', 'uneven', 'Descentrada', 1, '{wheel}', '^truing: (?!.*(rotor|disco))', true, false),
    (27, 'spokes_loose', 'wheels', 'wheel', 'Rueda', 'spoke_condition', 'loose', 'Rayos sueltos', 1, '{wheel}', '^truing: (?!.*(rotor|disco))', true, false),
    (28, 'spokes_cut', 'wheels', 'wheel', 'Rueda', 'spoke_condition', 'broken', 'Rayos cortados', 2, '{wheel}', 'enray|rayo', false, false),
    (29, 'rim', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'bent', 'Llanta doblada', 2, '{rim,wheel}', 'enderez|cambio de (llanta|aro)', false, false),
    (29, 'rim', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'cracked', 'Llanta trizada', 2, '{rim,wheel}', 'cambio de (llanta|aro)', false, false),
    (29, 'rim', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'replace', 'Llanta para cambiar', 2, '{rim,wheel}', 'cambio de (llanta|aro)', false, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'play', 'Con juego', 1, '{hub,wheel}', '^hubs: ', true, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'rough', 'Gira áspera', 1, '{hub,wheel}', '^hubs: ', true, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'service', 'Pide mantención', 1, '{hub,wheel}', '^hubs: ', true, false),
    (30, 'hub', 'wheels', 'hub', 'Maza', 'hub_bearing_condition', 'replace', 'Para cambiar', 2, '{hub,wheel}', '(cambio|reemplaz).*(rodamient|bolita|maza)', false, false),
    (31, 'tubeless', 'wheels', 'tubeless', 'Tubeless', 'tubeless_status', 'leaking', 'Pierde aire', 1, '{}', 'tubeless|sellante', false, false),
    (31, 'tubeless', 'wheels', 'tubeless', 'Tubeless', 'tubeless_status', 'dry_sealant', 'Líquido seco', 1, '{}', 'tubeless|sellante', false, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'play', 'Con juego', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'rough', 'Gira áspero', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'service', 'Pide mantención', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (32, 'motor', 'bottom_bracket', 'motor', 'Motor', 'bearing_condition', 'replace', 'Para cambiar', 2, '{bottom_bracket,bottom_bracket_bearing}', '(cambio|reemplaz).*(rodamient|motor)', false, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'creaking', 'Cruje', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'clicking', 'Suena', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'knocking', 'Golpea', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (33, 'motor_noise', 'bottom_bracket', 'motor', 'Motor', 'noise_status', 'service', 'Pide revisión', 1, '{bottom_bracket,bottom_bracket_bearing}', '^bottom_bracket: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'play', 'Con juego', 1, '{headset}', '^headset: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'rough', 'Gira áspera', 1, '{headset}', '^headset: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'service', 'Pide mantención', 1, '{headset}', '^headset: ', true, false),
    (34, 'headset', 'cockpit', 'headset', 'Dirección', 'headset_bearing_condition', 'replace', 'Para cambiar', 2, '{headset}', '(cambio|reemplaz).*(rodamient|direccion)', false, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'creaking', 'Cruje', 1, '{headset}', '^headset: ', true, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'clicking', 'Suena', 1, '{headset}', '^headset: ', true, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'knocking', 'Golpea', 1, '{headset}', '^headset: ', true, false),
    (35, 'headset_noise', 'cockpit', 'headset', 'Dirección', 'headset_noise_status', 'service', 'Pide revisión', 1, '{headset}', '^headset: ', true, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'play', 'Con juego', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'rough', 'Recorrido áspero', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'sticky', 'Se pega', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'service', 'Pide mantención', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'leaking', 'Con fuga', 1, '{fork}', 'horquilla', false, false),
    (36, 'fork', 'suspension', 'fork', 'Horquilla', 'fork_condition', 'replace', 'Para cambiar', 2, '{fork}', null, false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'creaking', 'Cruje', 1, '{fork}', 'horquilla', false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'clicking', 'Suena', 1, '{fork}', 'horquilla', false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'knocking', 'Golpea', 1, '{fork}', 'horquilla', false, false),
    (37, 'fork_noise', 'suspension', 'fork', 'Horquilla', 'fork_noise_status', 'service', 'Pide revisión', 1, '{fork}', 'horquilla', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'play', 'Con juego', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'rough', 'Recorrido áspero', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'sticky', 'Se pega', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'service', 'Pide mantención', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'leaking', 'Con fuga', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (38, 'shock', 'suspension', 'shock', 'Amortiguador', 'rear_shock_condition', 'replace', 'Para cambiar', 2, '{rear_shock}', null, false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'creaking', 'Cruje', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'clicking', 'Suena', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'knocking', 'Golpea', 1, '{rear_shock}', 'amortiguador|shock', false, false),
    (39, 'shock_noise', 'suspension', 'shock', 'Amortiguador', 'rear_shock_noise_status', 'service', 'Pide revisión', 1, '{rear_shock}', 'amortiguador|shock', false, false)
  ), topic as (
    select distinct on (problem.q) problem.ord, problem.q, problem.place, problem.piece, problem.label, problem.field from problem
    union all
    select 23, 'shifting', 'drivetrain', 'shifting', 'Cambios', 'shifting_condition'
  ), fine(q, field, value, quiet) as (
    -- Su propio campo en «bien» y, de otro campo, lo que ya lo contesta: una rueda centrada no tiene
    -- los rayos sueltos, y si los cambios pasan bien no están desajustados.
    select topic.q, topic.field, 'ok', topic.q in ('spokes_loose', 'spokes_cut', 'rim', 'rear_derailleur_tune', 'front_derailleur_tune', 'shifter_tune', 'cable_drag') from topic
    union all
    values ('low_power', 'low_power', 'no', false), ('spongy_lever', 'spongy_lever', 'no', false), ('intermittent', 'intermittent', 'no', false),
      ('rubbing', 'rubbing', 'no', false), ('vibration', 'vibration', 'no', false), ('noise', 'noise', 'no', false),
      ('wheel_true', 'spoke_condition', 'ok', false), ('spokes_loose', 'rim_condition', 'ok', true), ('spokes_loose', 'spoke_condition', 'uneven', true),
      ('spokes_cut', 'spoke_condition', 'loose', true), ('spokes_cut', 'spoke_condition', 'uneven', true), ('rim', 'rim_condition', 'attention', true),
      ('rear_derailleur', 'rear_derailleur_condition', 'attention', true), ('front_derailleur', 'front_derailleur_condition', 'attention', true),
      ('shifter', 'shifter_condition', 'attention', true), ('shifter', 'shifter_condition', 'sticky', true),
      ('rear_derailleur_tune', 'shifting_condition', 'ok', true), ('front_derailleur_tune', 'shifting_condition', 'ok', true),
      ('shifter_tune', 'shifting_condition', 'ok', true), ('cable_drag', 'shifting_condition', 'ok', true)
  ), seat as (
    select s.key as system_key, s.value as data,
           case when s.key like 'front\_%' then 'front' when s.key like 'rear\_%' then 'rear' else 'none' end as side,
           case when s.key like '%\_brake' then 'brakes' when s.key like '%\_wheel' then 'wheels' else s.key end as place
      from jsonb_each(case when jsonb_typeof(p_sheet) = 'object' then p_sheet else '{}'::jsonb end) s
     where jsonb_typeof(s.value) = 'object'
  ), measured as (
    -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
    select seat.system_key, gauge.field,
           case when gauge.field <> 'rotor_thickness_mm' and raw.n <= 1 then raw.n * 100 else raw.n end as n
      from seat
      cross join (values ('pad_wear_percent'), ('rotor_thickness_mm'), ('chain_wear_percent')) gauge(field)
      cross join lateral (select case when seat.data ->> gauge.field ~ '^\d+(\.\d+)?$' then (seat.data ->> gauge.field)::numeric end as n) raw
     where raw.n is not null
  ), answer as (
    select seat.system_key, seat.side, seat.place, a.field, a.value, a.detail
      from seat
      cross join lateral (
        select f.key, f.value #>> '{}', null::text from jsonb_each(seat.data) f
         where jsonb_typeof(f.value) = 'string' and f.key not in ('overall_status', 'notes', 'chain_wear_band', 'chain_wear_percent', 'pad_wear_percent', 'rotor_thickness_mm')
        union all
        select sign.key, case when seat.data -> 'symptom_keys' ? sign.key then 'yes' else 'no' end, null
          from unnest(array['low_power', 'spongy_lever', 'intermittent', 'rubbing', 'vibration', 'noise']) sign(key)
         where jsonb_typeof(seat.data -> 'symptom_keys') = 'array' and seat.data -> 'symptom_keys' <> '[]'::jsonb
        union all
        select m.field, case m.field when 'pad_wear_percent' then case when m.n >= 75 then 'replace' when m.n >= 60 then 'worn' when m.n >= 50 then 'used' else 'ok' end
                 else case when m.n < 0.5 then null when m.n <= 1.55 then 'replace' when m.n <= 1.7 then 'used' else 'ok' end end,
               case m.field when 'pad_wear_percent' then round(m.n)::text || ' %' else replace(trim_scale(m.n)::text, '.', ',') || ' mm' end
          from measured m where m.system_key = seat.system_key and m.field <> 'chain_wear_percent'
        union all
        select 'chain_wear', case when chain.n >= 75 then 'replace' when chain.n >= 50 then 'worn' when chain.n is not null then 'ok'
                 else case seat.data ->> 'chain_wear_band' when 'over_75' then 'replace' when '50_to_75' then 'worn' when 'below_50' then 'ok' end end,
               coalesce(replace(round(chain.n / 100, 2)::text, '.', ','),
                 case seat.data ->> 'chain_wear_band' when 'over_75' then 'más de 0,75' when '50_to_75' then 'entre 0,50 y 0,75' when 'below_50' then 'menos de 0,50' end)
          from (select max(m.n) as n from measured m where m.system_key = seat.system_key and m.field = 'chain_wear_percent') chain) a(field, value, detail)
     where a.value is not null
  ), found as (
    select distinct on (topic.q, answer.system_key)
           topic.ord, topic.q, answer.system_key,
           case topic.piece when 'derailleur' then split_part(topic.q, '_', 1) else answer.side end as side, topic.piece,
           case when topic.label <> 'Pastillas' or not coalesce(p_rim, true) then topic.label when p_rim then 'Patines' else 'Pastillas o patines' end as label,
           case when p_rim and topic.label = 'Pastillas' then regexp_replace(problem.says, 'as$', 'os') else problem.says end as says,
           answer.detail, coalesce(problem.level, 0) as level, coalesce(problem.slots, '{}')::text[] as slots, problem.work,
           coalesce(problem.tuned, false) as tuned, coalesce(problem.passes, false) as passes, coalesce(fine.quiet, false) as quiet
      from answer
      join topic on topic.place = answer.place
      left join problem on problem.q = topic.q and problem.field = answer.field and problem.value = answer.value
      left join fine on fine.q = topic.q and fine.field = answer.field and fine.value = answer.value
     where problem.q is not null or fine.q is not null
     order by topic.q, answer.system_key, problem.level desc nulls last, fine.quiet
  )
  select found.* from found
  union all
  -- Vale hasta la próxima hoja que mire el sistema. Lo que ya explican los problemas no es un «bien».
  select 99, 'mark', seat.system_key, seat.side, 'mark', case when seat.wrote is null then 'Sin detalle' else 'Nota del taller' end,
         case when seat.wrote is null then case mark.level when 2 then 'Crítico' when 1 then 'En atención' end end, case when mark.level > 0 then seat.wrote end,
         mark.level, '{}'::text[],
         case seat.place when 'brakes' then '^brakes: |purg|sangr|rotor|(piola|funda).*freno' when 'wheels' then '^(tires|tubes|truing|hubs|wheels): (?!.*(rotor|disco))' when 'cockpit' then '^(headset|cockpit): '
           when 'drivetrain' then '^(chain|sprockets|chainrings|shifting|cleaning|drivetrain): |transmision' when 'suspension' then '^suspension: |horquilla|amortiguador|shock'
           else '^' || seat.place || ': ' end, seat.place <> 'suspension', mark.level = 0 and mark.said > 0, true
    from (select seat.*, left(regexp_replace(public.bike_note_internal(seat.data ->> 'notes'), '\s+', ' ', 'g'), 160) as wrote from seat) seat
    cross join lateral (select case seat.data ->> 'overall_status' when 'critical' then 2 when 'attention' then 1 when 'ok' then 0 end as said) marked
    cross join lateral (select marked.said, case when marked.said > coalesce((select max(found.level) from found where found.system_key = seat.system_key), 0) then marked.said else 0 end as level) mark
   where marked.said is not null
$$;

-- Cómo está cada sistema de unas bicis. De cada problema vale la última hoja que lo miró, y se
-- cierra con lo que lo resuelve, en ese trabajo o en uno posterior ya terminado. Es a propósito más
-- estricta que «Hoy», que sólo pregunta si falta presupuestar: decir «bien» de algo que nadie
-- arregló es peor que dejarlo abierto. Si los dos lados estaban malos, una sola unidad sin lado no
-- dice cuál se arregló y no cierra ninguno. Lo escrito a mano no dice que algo esté malo, ni haber
-- cobrado que esté bueno: un sistema que ninguna hoja miró no tiene estado.
create function public.bike_condition_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, system_key text, status text, note text, job_id uuid, job_number text, seen_at timestamptz)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with jobs as materialized (select * from public.bike_jobs_internal(p_tenant_id, p_bike_ids)),
  findings as materialized (
    select jobs.bike_id, jobs.job_id, jobs.job_number, jobs.arrived_at, jobs.created_at, jobs.here, found.*
      from jobs
      cross join lateral public.bike_findings_internal(jobs.sheet, public.job_bike_has_rim_brakes_internal(p_tenant_id, jobs.bike_id, null, jobs.sheet)) found
     where jobs.sheet is not null
  ), last_seen as materialized (
    select distinct on (findings.bike_id, findings.system_key, findings.q) findings.*
      from findings
     order by findings.bike_id, findings.system_key, findings.q, findings.arrived_at desc, findings.created_at desc, findings.job_id desc
  ), work as materialized (
    select line.*, line.whole or line.says_both
             or sum(line.quantity) over (partition by line.bike_id, line.job_id, line.side, coalesce(line.slot_key, line.name)) > 1 as covers_both
      from (
        select jobs.bike_id, jobs.job_id, jobs.job_number, jobs.arrived_at, jobs.created_at, jobs.done_at, i.quantity,
               kind.is_service, kind.whole or kind.is_service and said.name ~ '^mantencion (full|semi|basica)' as whole, fitted.slot_key, coalesce(kind.part, '') || ': ' || said.name as name,
               -- El lado de la línea, el que se contestó en «Configurar» o el que dice su nombre.
               (select s.key from (values (1, i.location_key), (2, asked.wheel), (3, case when jsonb_array_length(asked.derailleurs) = 1 then asked.derailleurs ->> 0 end),
                                          (4, case when said.name ~ '\mtraser' then 'rear' when said.name ~ '\mdelanter' then 'front' end)) s(n, key)
                 where s.key in ('front', 'rear') order by s.n limit 1) as side,
               coalesce(asked.wheel = 'both', false) or jsonb_array_length(asked.derailleurs) > 1 or said.name ~ 'frenos ?(/|y) ?cambios' as says_both
          from jobs
          join public.mechanic_job_items i
            on i.job_id = jobs.job_id and i.tenant_id = p_tenant_id and i.job_bike_id is not distinct from jobs.job_bike_id
          cross join lateral (select translate(lower(coalesce(i.product_name, '')), 'áéíóúüñ', 'aeiouun') as name) said
          cross join lateral (select i.service_configuration_data ->> 'which_wheel' as wheel,
                                     case when jsonb_typeof(i.service_configuration_data -> 'derailleurs') = 'array' then i.service_configuration_data -> 'derailleurs' else '[]'::jsonb end as derailleurs) asked
          cross join lateral public.job_line_kind_internal(p_tenant_id, coalesce(i.service_product_id, i.product_id), i.item_type, i.system_key, i.product_name) kind
          left join lateral (
            select piece.slot_key
              from public.product_spec_bindings_internal_v1 b cross join lateral public.bike_part_of_family_internal(b.technical_family) piece
             where not kind.is_service and b.product_id = i.product_id and b.tenant_id = i.tenant_id limit 1) fitted on true
         where jobs.done and exists (select from last_seen where last_seen.bike_id = jobs.bike_id and last_seen.level > 0)
           and not public.job_part_left_pending_v1(p_tenant_id, jobs.job_id, jobs.job_bike_id, i.product_id)) line
  ), judged as materialized (
    select seen.bike_id, seen.system_key, seen.ord, seen.label, seen.says, seen.detail,
           case when fix.job_id is null then seen.level else 0 end as level,
           coalesce(fix.job_id, seen.job_id) as job_id, coalesce(fix.job_number, seen.job_number) as job_number,
           coalesce(fix.done_at, seen.arrived_at) as at
      from last_seen seen
      left join lateral (
        select work.job_id, work.job_number, work.done_at
          from work
         where work.bike_id = seen.bike_id
           and (work.job_id = seen.job_id or (work.arrived_at, work.created_at) > (seen.arrived_at, seen.created_at))
           and coalesce(work.slot_key = any (seen.slots) or work.name ~ seen.work and (work.is_service or seen.q = 'mark') or work.whole and seen.tuned, false)
           and case
                 -- Un cambio trasero es trasero sin que la línea diga el lado.
                 when seen.side = 'none' or seen.piece = 'derailleur' and work.slot_key is not null then true
                 when work.side is not null then work.side = seen.side
                 when work.covers_both or seen.q = 'mark' then true
                 -- Sin lado: vale si, por lo que se sabía al hacerlo, el otro lado no tenía nada.
                 else not exists (
                   select from findings other
                    where other.bike_id = seen.bike_id and other.piece = seen.piece and other.side <> seen.side and other.level > 0 and not other.passes
                      and (other.arrived_at, other.created_at) <= (work.arrived_at, work.created_at)
                      and not exists (
                        select from findings later
                         where later.bike_id = other.bike_id and later.system_key = other.system_key and later.q = other.q
                           and (later.arrived_at, later.created_at) > (other.arrived_at, other.created_at)
                           and (later.arrived_at, later.created_at) <= (work.arrived_at, work.created_at))) end
         order by work.arrived_at, work.created_at, work.job_id limit 1) fix on seen.level > 0
     where seen.here or not seen.passes
  ), notes as (
    select judged.bike_id, judged.system_key, judged.label, max(judged.level) as level, min(judged.ord) as ord,
           string_agg(concat_ws(', ', lower(judged.says), judged.detail), ', ' order by judged.level desc, judged.ord) as said
      from judged where judged.level > 0 group by 1, 2, 3
  ), worst as (
    -- Lo peor que sigue así o, si todo está bien, lo último que lo dice.
    select distinct on (judged.bike_id, judged.system_key) judged.*
      from judged
     order by judged.bike_id, judged.system_key, judged.level desc, judged.at desc, judged.job_id
  )
  select worst.bike_id, worst.system_key, case worst.level when 2 then 'critical' when 1 then 'attention' else 'ok' end,
         (select string_agg(notes.label || ': ' || notes.said, ' · ' order by notes.level desc, notes.ord)
            from notes where notes.bike_id = worst.bike_id and notes.system_key = worst.system_key),
         worst.job_id, worst.job_number, worst.at
    from worst
$$;

-- Lo que se vio y se dijo en cada visita, con los sistemas de que habla: la hoja («sheet», con
-- la nota del mecánico aparte), lo que escribió el taller («wrote») y lo que pidió el cliente
-- («asked»). El texto se lee con el vocabulario de los pedidos (`job_request_asks_internal`).
create function public.bike_looks_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, job_id uuid, job_number text, seen_at timestamptz, kind text, systems text[], said text, note text)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with jobs as materialized (select * from public.bike_jobs_internal(p_tenant_id, p_bike_ids)),
  labels as (
    select jobs.job_id, jobs.bike_id, found.system_key, found.label, max(found.level) as level, min(found.ord) as ord,
           coalesce(string_agg(concat_ws(', ', lower(found.says), found.detail), ', ' order by found.level desc, found.ord) filter (where found.level > 0),
                    'bien' || coalesce(', ' || max(found.detail), '')) as said
      from jobs
      cross join lateral public.bike_findings_internal(jobs.sheet, public.job_bike_has_rim_brakes_internal(p_tenant_id, jobs.bike_id, null, jobs.sheet)) found
     where jobs.sheet is not null and case when found.level > 0 then found.label <> 'Nota del taller' else not found.quiet end
     group by 1, 2, 3, 4
  ), pieces as (
    select labels.job_id, labels.bike_id, labels.system_key, string_agg(labels.label || ': ' || labels.said, ' · ' order by labels.level desc, labels.ord) as said
      from labels group by 1, 2, 3
  )
  select jobs.bike_id, jobs.job_id, jobs.job_number, jobs.arrived_at, 'sheet', array[seat.key],
         pieces.said, public.bike_note_internal(seat.value ->> 'notes')
    from jobs
    cross join lateral jsonb_each(jobs.sheet) seat
    left join pieces on pieces.job_id = jobs.job_id and pieces.bike_id = jobs.bike_id and pieces.system_key = seat.key
   where jsonb_typeof(seat.value) = 'object' and (pieces.said is not null or public.bike_note_internal(seat.value ->> 'notes') is not null)
  union all
  select jobs.bike_id, jobs.job_id, jobs.job_number, jobs.arrived_at, text.kind, about.systems, text.said, null
    from jobs
    cross join lateral (values ('wrote', jobs.wrote), ('asked', jobs.asked)) text(kind, said)
    cross join lateral (
      select coalesce(array_agg(distinct public.bike_system_internal(ask.part, side.key)), '{}') as systems
        from public.job_request_asks_internal(text.said) ask
        cross join lateral unnest(case when ask.side = 'both' then array['front', 'rear'] else array[ask.side] end) side(key)) about
   where text.said is not null
$$;

-- La memoria de una bici: lo que tiene puesto, cómo está cada sistema, lo que se midió y lo que
-- se vio en sus visitas.
create function public.bike_memory_v1(p_bike_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if not exists (select from public.bikes b where b.id = p_bike_id and b.tenant_id = v_tenant) then
    raise exception 'Esa bici no es de este taller.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'parts', (
      select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'quantity', trim_scale(p.quantity), 'system', p.system_key, 'slot', p.slot_key,
               'since', p.put_at, 'product_id', p.product_id, 'job_id', p.job_id, 'job_number', p.job_number)
               order by p.put_at desc, p.slot_key, p.n desc), '[]')
        from public.bike_parts_internal(v_tenant, array[p_bike_id]) p where p.gone_by is null),
    'systems', (
      select coalesce(jsonb_agg(jsonb_build_object('system', c.system_key, 'status', c.status, 'note', c.note, 'seen_at', c.seen_at,
               'job_id', c.job_id, 'job_number', c.job_number)
               order by array_position(array['critical', 'attention', 'ok'], c.status), c.seen_at desc, c.system_key), '[]')
        from public.bike_condition_internal(v_tenant, array[p_bike_id]) c),
    'measures', (
      select coalesce(jsonb_agg(jsonb_build_object('key', m.key, 'system', m.seat, 'value', m.value, 'at', m.arrived_at,
               'job_number', m.job_number) order by m.arrived_at, m.job_number, m.seat, m.key), '[]')
        from (select job.arrived_at, job.job_number, gauge.seat, gauge.key,
                     -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
                     case when gauge.key <> 'rotor_thickness_mm' and raw.value <= 1 then raw.value * 100 else raw.value end as value
                from public.bike_jobs_internal(v_tenant, array[p_bike_id]) job
                cross join (values ('drivetrain', 'chain_wear_percent'), ('front_brake', 'pad_wear_percent'), ('rear_brake', 'pad_wear_percent'),
                                   ('front_brake', 'rotor_thickness_mm'), ('rear_brake', 'rotor_thickness_mm')) gauge(seat, key)
                cross join lateral (select case when job.sheet #>> array[gauge.seat, gauge.key] ~ '^\d+(\.\d+)?$'
                                       then (job.sheet #>> array[gauge.seat, gauge.key])::numeric end as value) raw
               where raw.value is not null) m),
    'looks', (
      select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'systems', l.systems, 'said', l.said, 'note', l.note, 'at', l.seen_at,
               'job_id', l.job_id, 'job_number', l.job_number)
               order by l.seen_at desc, l.job_number desc, array_position(array['sheet', 'wrote', 'asked'], l.kind), l.systems), '[]')
        from public.bike_looks_internal(v_tenant, array[p_bike_id]) l));
end
$$;

-- El asistente elige qué leer por estos comentarios (`assistant_explore_data_v1`).
comment on function public.bike_memory_v1(uuid) is
  'La memoria de una bici, calculada desde sus trabajos. Devuelve: parts, lo que tiene puesto (name, quantity, system, slot, since, job_number); systems, cómo está cada sistema (status critical | attention | ok, note, seen_at, job_number); measures, las mediciones (key chain_wear_percent | pad_wear_percent | rotor_thickness_mm, value, at); looks, lo que se vio y se dijo en cada visita (kind sheet: la hoja de diagnóstico | wrote: el taller | asked: el cliente, con systems, said, note, at).';
comment on table public.bike_component_lifecycles is
  'RETIRADA el 2026-12-22, no usar: decía mal qué pieza era cada una. Lo que una bici tiene puesto lo dice bike_memory_v1.';
comment on table public.bike_system_states is
  'RETIRADA el 2026-12-22, no usar: salía del texto libre. Cómo está una bici lo dice bike_memory_v1.';
comment on table public.bike_interventions is
  'RETIRADA el 2026-12-22, no usar. Lo que se le hizo a una bici está en las líneas de sus trabajos, mechanic_job_items.';
comment on table public.bike_observations is
  'RETIRADA el 2026-12-22, no usar. Lo que se vio en una bici está en la hoja de diagnóstico de sus trabajos y lo resume bike_memory_v1.';

revoke all on function public.bike_system_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.bike_part_of_family_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.bike_jobs_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.bike_parts_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.bike_note_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.bike_findings_internal(jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.bike_condition_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.bike_looks_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.bike_memory_v1(uuid) from public, anon, service_role;
grant execute on function public.bike_memory_v1(uuid) to authenticated;

commit;
