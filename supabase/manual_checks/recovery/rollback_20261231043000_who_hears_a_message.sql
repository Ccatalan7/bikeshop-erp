-- Vuelta atrás de 20261231043000. La app sigue: sin esto no dice a quién le suena ni vuelve a ofrecer los avisos.
begin;
drop function if exists public.team_people_v1();
drop function if exists public.prove_web_push_device_v1(uuid);
drop function if exists public.tell_browser_notices_v1(uuid, text, text);
alter table public.web_push_devices drop column if exists proved_at;
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(source, $more$
    ('Cada teléfono lo dice de nuevo al abrir el ERP.',
       array['staff_browser_notices']),$more$, '');
end
$policy$;
drop table if exists public.staff_browser_notices;
commit;
