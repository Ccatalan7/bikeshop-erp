-- El estado de un trabajo es uno (2026-12-28, R-45, R-94 y R-102).
--
-- Está escrito dos veces: el elegido (`status_id`, lo que muestra la tabla) y su código en texto (`status`, lo
-- que leen decenas de funciones). El comando de estado escribe los dos, pero nada lo exigía: cinco trabajos
-- decían una cosa en cada uno, entre ellos una garantía entregada en marzo que el texto daba por terminada.
--
-- Desde ahora el texto sale del elegido, en la base y antes que cualquier otra regla de la tabla. Quien
-- escriba sólo el texto mueve también el elegido, si el taller tiene ese estado.
begin;
set local lock_timeout = '5s';

create or replace function public.job_status_says_one_thing_internal()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  chosen_id uuid;
  chosen_code text;
begin
  -- Sólo cambió el texto (o nació sin elegido): se busca su estado.
  if new.status_id is null
     or tg_op = 'UPDATE' and new.status_id is not distinct from old.status_id
        and new.status is distinct from old.status then
    select status.id into chosen_id from public.job_statuses status
     where status.tenant_id = new.tenant_id and status.code = upper(btrim(new.status));
    new.status_id := coalesce(chosen_id, new.status_id);
    return new;
  end if;
  select upper(btrim(status.code)) into chosen_code from public.job_statuses status
   where status.id = new.status_id and status.tenant_id = new.tenant_id;
  new.status := coalesce(nullif(chosen_code, ''), new.status);
  return new;
end
$$;
revoke all on function public.job_status_says_one_thing_internal() from public, anon, authenticated, service_role;

-- El nombre la pone primera: las demás ya leen el estado de acuerdo consigo mismo.
drop trigger if exists trg_a_job_has_one_status on public.mechanic_jobs;
create trigger trg_a_job_has_one_status before insert or update of status, status_id on public.mechanic_jobs
  for each row when (not public.workshop_restore_effect_suppressed('public.mechanic_jobs'::regclass, 'trg_a_job_has_one_status'::name))
  execute function public.job_status_says_one_thing_internal();

-- Los que ya estaban distintos. Es corregir un dato, no mover el trabajo: con los disparadores despiertos
-- partiría un plazo de garantía, saldría un aviso o se confirmaría una factura.
set local session_replication_role = replica;

create temp table job_two_statuses on commit drop as
select job.id, job.tenant_id, job.status as said, status.code as chosen,
       coalesce(delivered.id, job.status_id) as right_id, coalesce(delivered.code, status.code) as right_code
  from public.mechanic_jobs job
  join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
  -- Vale el elegido, salvo que el historial diga que el último paso fue la entrega.
  left join public.job_statuses delivered
    on delivered.tenant_id = job.tenant_id and delivered.code = 'ENTREGADO'
   and job.status = 'ENTREGADO' and job.delivered_at is not null
   and (select line.new_value from public.mechanic_job_timeline line
         where line.job_id = job.id and line.tenant_id = job.tenant_id and line.event_type = 'status_changed'
         order by line.created_at desc limit 1) = 'ENTREGADO'
 where job.status is distinct from upper(btrim(status.code));

update public.mechanic_jobs job set status = two.right_code, status_id = two.right_id
  from job_two_statuses two where two.id = job.id and two.tenant_id = job.tenant_id;

insert into public.mechanic_job_timeline (tenant_id, job_id, event_type, old_value, new_value, description)
select two.tenant_id, two.id, 'note_added', two.said || ' / ' || two.chosen, two.right_code,
       'El trabajo tenía dos estados distintos y quedó con uno'
  from job_two_statuses two;

set local session_replication_role = origin;
commit;
