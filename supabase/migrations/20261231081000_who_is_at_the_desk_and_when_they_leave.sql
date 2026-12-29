-- «Hoy» sabe quién está frente al computador del taller y a qué hora suele irse.
--
-- - `team.person {employee_id?, sure, away}`: quién mira. En el computador del taller queda abierta la sesión de una persona aunque esté otra
--   (221 de 836 cambios de 60 días); «Para ti» tiene que ser de quien está. La regla es la de quién firma los cambios
--   (20261231160000, shop_person_at_internal): aquí no se inventa otra. En un teléfono manda la cuenta.
-- - `people[].leaves`: la hora en que suele irse un día como hoy, también después de que pasó. `until` salta al cierre
--   apenas alguien se queda de más, y la línea que ofrece repartir desaparecía justo cuando se iba.
--
-- Sólo agrega dos datos a `team`, que sigue apagado con `today_handoff_mode`.
--
-- Contrato: docs/architecture/repartir-y-traspaso.md.
-- Prueba: supabase/tests/who_has_each_thing_in_today.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231081000_who_is_at_the_desk_and_when_they_leave.sql

begin;

set local lock_timeout = '3s';
-- La función de quién está nació con un número mayor (20261231160000): una base armada desde cero la crea después.
set local check_function_bodies = off;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.agent_today_team_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$                when today_open.closes_at > p_now then today_open.closes_at end as until,$a$,
    $b$                when today_open.closes_at > p_now then today_open.closes_at end as until,
           case when marks.inside_since is not null then leaves.at end as leaves_at,$b$),
  jsonb_build_array($a$           'here', free.here, 'since', free.inside_since, 'until', free.until,$a$,
    $b$           'here', free.here, 'since', free.inside_since, 'until', free.until, 'leaves', free.leaves_at,$b$),
  jsonb_build_array($a$  select jsonb_build_object('day', (select clock.today from clock), 'people',$a$,
    $b$  select jsonb_build_object('day', (select clock.today from clock),
           -- Sin nadie en `employee_id`: hay varias personas y ninguna es la de la cuenta. No se adivina.
           'person', (select jsonb_strip_nulls(jsonb_build_object('employee_id', at_desk.who#>'{person,employee_id}', 'sure', at_desk.who->'sure', 'away', at_desk.who->'away'))
                        from (select public.shop_person_at_internal(p_tenant_id, p_actor, p_now, false) as who) at_desk),
           'people',$b$)));

commit;
