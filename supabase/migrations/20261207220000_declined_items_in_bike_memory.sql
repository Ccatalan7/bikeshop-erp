-- B6.4 del ciclo del trabajo: la ficha de la bici muestra lo recomendado que
-- el cliente no aceptó (docs/architecture/ciclo-del-trabajo-por-etapas.md).
--
-- B3.1 guarda cada línea no aceptada en `mechanic_job_declined_items`, con
-- su bici y la copia entera de la línea (sistema, posición y parte). Desde
-- aquí ese mismo hecho deja una observación en la memoria de la bici: «No
-- aceptó: Eje trasero · PG-00760», en el sistema de la línea, con severidad
-- de aviso. Así la próxima vez que llegue, la ficha lo dice sin que nadie lo
-- anote. Si la línea vuelve al trabajo (marcada por error), la observación se
-- va con ella.
--
--   - Un disparador sobre el hecho, no un paso del comando: lo cubren el
--     «No aceptó…» del ERP y el «No, gracias» de WhatsApp, que pasan por
--     `decline_mechanic_job_line_internal`.
--   - Su fuente es `job_declined_item`. `apply_job_bike_memory_v1` sólo borra
--     lo que deriva de sus propias fuentes, así que un guardado del trabajo
--     no la pisa.
--   - No frena nada: si la observación no se puede escribir, el «no aceptó»
--     queda igual y sólo se avisa en el registro de la base.
--   - Al 2026-12-07 no hay ninguna línea no aceptada en producción: no hay
--     nada que rellenar.

create or replace function public.mechanic_job_declined_items_bike_memory()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_item jsonb;
  v_system text;
  v_location text;
  v_job_number text;
begin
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
$$;

revoke all on function public.mechanic_job_declined_items_bike_memory()
  from public, anon, authenticated;

drop trigger if exists zz_mechanic_job_declined_items_bike_memory on public.mechanic_job_declined_items;
create trigger zz_mechanic_job_declined_items_bike_memory
  after insert or update of restored_at on public.mechanic_job_declined_items
  for each row
  -- Off while recovering a job from a backup (R-31): the observation comes
  -- back with the bike's memory.
  when (not public.workshop_restore_effect_suppressed(
    'public.mechanic_job_declined_items'::regclass, 'zz_mechanic_job_declined_items_bike_memory'::name))
  execute function public.mechanic_job_declined_items_bike_memory();
