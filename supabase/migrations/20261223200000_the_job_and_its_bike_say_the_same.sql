-- Lo que se escribe en el trabajo llega a su bici (2026-12-22, R-184).
--
-- El pedido, el diagnóstico escrito, lo hecho y las notas están dos veces: en el trabajo y en la bici de ese
-- trabajo. El formulario escribe las dos; la tabla de trabajos y «Recibir», sólo la del trabajo, y el
-- formulario muestra la de la bici. De 613 trabajos, 57 tenían en la bici un pedido viejo o ninguno: 9 de los
-- 19 recibidos desde el 2026-12-15 abrían con «Solicitud del cliente» vacía.
--
-- Desde ahora lo dice la base: la primera bici toma lo que el trabajo ya dice, y un cambio en el trabajo le
-- llega. Con varias bicis, lo del trabajo es copia de la primera: la sigue mientras lo sea, y las demás
-- conservan lo suyo.
begin;
set local lock_timeout = '5s';

-- 1. Un cambio en el trabajo --------------------------------------------------------------------------
-- Corre al terminar la transacción: el formulario guarda el trabajo, después compara la bici con lo que vio
-- y la guarda. Antes de eso, la bici tiene que seguir como estaba.
create or replace function public.job_texts_reach_the_bike_internal()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  job public.mechanic_jobs%rowtype;
  bike public.mechanic_job_bikes%rowtype;
  alone boolean;
begin
  select * into job from public.mechanic_jobs j where j.id = new.id and j.tenant_id = new.tenant_id;
  -- Las bicis de una cotización rechazada o vencida no se cambian.
  if not found or job.workflow_kind = 'quotation' and job.intake_kind = 'bike'
       and coalesce(job.quotation_status, 'pending') in ('rejected', 'expired') then
    return null;
  end if;
  select * into bike from public.mechanic_job_bikes b
   where b.job_id = new.id and b.tenant_id = new.tenant_id order by b.order_index, b.created_at, b.id limit 1;
  if not found then return null; end if;
  alone := not exists (select from public.mechanic_job_bikes b where b.job_id = new.id and b.tenant_id = new.tenant_id and b.id <> bike.id);

  if new.client_request is distinct from old.client_request
     and (alone or coalesce(btrim(bike.work_requested), '') in ('', btrim(old.client_request))) then bike.work_requested := job.client_request; end if;
  if new.diagnosis is distinct from old.diagnosis
     and (alone or coalesce(btrim(bike.diagnosis), '') in ('', btrim(old.diagnosis))) then bike.diagnosis := job.diagnosis; end if;
  if new.work_performed is distinct from old.work_performed
     and (alone or coalesce(btrim(bike.work_performed), '') in ('', btrim(old.work_performed))) then bike.work_performed := job.work_performed; end if;
  if new.notes is distinct from old.notes
     and (alone or coalesce(btrim(bike.technician_notes), '') in ('', btrim(old.notes))) then bike.technician_notes := job.notes; end if;

  update public.mechanic_job_bikes b
     set work_requested = bike.work_requested, diagnosis = bike.diagnosis, work_performed = bike.work_performed,
         technician_notes = bike.technician_notes, updated_at = clock_timestamp()
   where b.id = bike.id and b.tenant_id = new.tenant_id
     and (b.work_requested, b.diagnosis, b.work_performed, b.technician_notes)
         is distinct from (bike.work_requested, bike.diagnosis, bike.work_performed, bike.technician_notes);
  return null;
end
$$;

drop trigger if exists trg_mechanic_jobs_texts_reach_the_bike on public.mechanic_jobs;
create constraint trigger trg_mechanic_jobs_texts_reach_the_bike
  after update of client_request, diagnosis, work_performed, notes on public.mechanic_jobs
  deferrable initially deferred for each row
  when ((old.client_request, old.diagnosis, old.work_performed, old.notes)
        is distinct from (new.client_request, new.diagnosis, new.work_performed, new.notes))
  execute function public.job_texts_reach_the_bike_internal();

-- 2. La primera bici de un trabajo ----------------------------------------------------------------------
create or replace function public.first_bike_takes_the_job_texts_internal()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  job public.mechanic_jobs%rowtype;
begin
  if exists (select from public.mechanic_job_bikes b where b.job_id = new.job_id and b.tenant_id = new.tenant_id) then
    return new;
  end if;
  select * into job from public.mechanic_jobs j where j.id = new.job_id and j.tenant_id = new.tenant_id;
  if found then
    if coalesce(btrim(new.work_requested), '') = '' then new.work_requested := job.client_request; end if;
    if coalesce(btrim(new.diagnosis), '') = '' then new.diagnosis := job.diagnosis; end if;
    if coalesce(btrim(new.work_performed), '') = '' then new.work_performed := job.work_performed; end if;
    if coalesce(btrim(new.technician_notes), '') = '' then new.technician_notes := job.notes; end if;
  end if;
  return new;
end
$$;

drop trigger if exists trg_mechanic_job_bikes_first_takes_texts on public.mechanic_job_bikes;
create trigger trg_mechanic_job_bikes_first_takes_texts before insert on public.mechanic_job_bikes
  for each row when (not public.workshop_restore_effect_suppressed('public.mechanic_job_bikes'::regclass, 'trg_mechanic_job_bikes_first_takes_texts'::name))
  execute function public.first_bike_takes_the_job_texts_internal();

-- 3. Lo que ya estaba distinto --------------------------------------------------------------------------
-- Con una bici, vale lo del trabajo: es lo último que alguien escribió en la tabla. Con varias, sólo se llena
-- lo que la primera no dice.
with first as (
  select b.id, b.tenant_id, b.job_id, count(*) over (partition by b.job_id) = 1 as alone,
         row_number() over (partition by b.job_id order by b.order_index, b.created_at, b.id) as place
    from public.mechanic_job_bikes b
), said as (
  select b.id,
         case when coalesce(btrim(j.client_request), '') <> '' and (first.alone or coalesce(btrim(b.work_requested), '') = '') then j.client_request else b.work_requested end as work_requested,
         case when coalesce(btrim(j.diagnosis), '') <> '' and (first.alone or coalesce(btrim(b.diagnosis), '') = '') then j.diagnosis else b.diagnosis end as diagnosis,
         case when coalesce(btrim(j.work_performed), '') <> '' and (first.alone or coalesce(btrim(b.work_performed), '') = '') then j.work_performed else b.work_performed end as work_performed,
         case when coalesce(btrim(j.notes), '') <> '' and (first.alone or coalesce(btrim(b.technician_notes), '') = '') then j.notes else b.technician_notes end as technician_notes
    from first
    join public.mechanic_job_bikes b on b.id = first.id
    join public.mechanic_jobs j on j.id = first.job_id and j.tenant_id = first.tenant_id
   where first.place = 1
     and not (j.workflow_kind = 'quotation' and j.intake_kind = 'bike' and coalesce(j.quotation_status, 'pending') in ('rejected', 'expired'))
)
update public.mechanic_job_bikes b
   set work_requested = said.work_requested, diagnosis = said.diagnosis, work_performed = said.work_performed, technician_notes = said.technician_notes
  from said
 where b.id = said.id
   and (b.work_requested, b.diagnosis, b.work_performed, b.technician_notes)
       is distinct from (said.work_requested, said.diagnosis, said.work_performed, said.technician_notes);

revoke all on function public.job_texts_reach_the_bike_internal(), public.first_bike_takes_the_job_texts_internal()
  from public, anon, authenticated, service_role;

commit;
