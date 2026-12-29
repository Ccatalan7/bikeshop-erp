-- «Hoy» se entera de todo lo que la cambia, y dice quién tiene abierta cada cosa.
--
-- El dueño (2026-12-29): «qué tan en vivo es consciente de las acciones que se van generando… cuando se hacen en
-- paralelo, qué tanto se demoran en desaparecer de ahí». Dos fallas de raíz:
--
-- 1. Ocho tablas cambiaban la lista sin avisar. Si alguien dejaba una fila para después o decía que no corresponde, el
--    otro equipo la seguía mostrando hasta su próxima lectura, que podía ser quince minutos después. Lo mismo con lo que
--    Claude lee en un chat, las visitas, los pedidos a proveedores, los repuestos de un trabajo, las cotizaciones de la
--    web y los conteos. Ahora avisan como las demás: el id, nunca el contenido.
-- 2. Dos personas podían tomar la misma cosa. `doing` dice quién la abrió o apretó su botón en los últimos quince
--    minutos. No cambia el orden, no la reserva ni la esconde: mirar no es reservar. Sale sola a los quince minutos.
--    El nombre es de quien está: en el computador del taller queda abierta la cuenta de una persona aunque esté otra.
--
-- La marca nueva es `opened`: abrir la fila en «Hoy». No cuenta como tocada: quien la mira todos los días y no la hace
-- tampoco la hizo.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Hoy».
-- Prueba: supabase/tests/today_hears_everything.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231004000_today_hears_everything.sql

begin;

set local lock_timeout = '3s';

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

-- 1. Las que faltaban por avisar ------------------------------------------------------------------------------

create trigger table_changes_broadcast_insert after insert on public.agent_today_marks
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_insert after insert on public.chat_review_actions
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.chat_review_actions
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_insert after insert on public.customer_visits
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.customer_visits
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_insert after insert on public.supplier_orders
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.supplier_orders
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
-- Recuperar un trabajo de un respaldo la escribe, y ahí no se avisa.
create trigger table_changes_broadcast_insert after insert on public.supply_needs
  referencing new table as changed_rows for each statement
  when (not public.workshop_restore_effect_suppressed('public.supply_needs'::regclass, 'table_changes_broadcast_insert'::name))
  execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.supply_needs
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_insert after insert on public.supply_need_links
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.supply_need_links
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_insert after insert on public.customer_quotes
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.customer_quotes
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_insert after insert on public.stock_counts
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

-- 2. Quién la tiene abierta -----------------------------------------------------------------------------------

select pg_temp.patch_function('public.agent_today_mark_v1(text, text, text, timestamptz, text)', jsonb_build_array(
  jsonb_build_array($a$p_decision not in ('acted', 'done', 'later', 'dismissed', 'back')$a$, $b$p_decision not in ('opened', 'acted', 'done', 'later', 'dismissed', 'back')$b$)));

-- Quién es la persona detrás de una cuenta ahora: la suya, si marcó su entrada o no marca nunca; si no, la única que
-- está en el taller. Con dos o más, no se dice un nombre.
create function public.agent_today_person_internal(p_tenant_id uuid, p_user_id uuid, p_now timestamptz)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with here as (
    select distinct shift.employee_id
      from public.attendances shift
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now
  ), account as (
    select profile.employee_id,
           not exists (select 1 from public.attendances ever where ever.employee_id = profile.employee_id and ever.check_in > p_now - interval '30 days') as never_clocks
      from public.user_profiles profile
     where profile.user_id = p_user_id and profile.tenant_id = p_tenant_id
  )
  select nullif(split_part(btrim(person.first_name), ' ', 1), '')
    from public.employees person
   where person.tenant_id = p_tenant_id and person.id = coalesce(
     (select account.employee_id from account where account.never_clocks or account.employee_id in (select here.employee_id from here)),
     (select (array_agg(here.employee_id))[1] from here having count(*) = 1))
$$;

-- «Hoy» lee lo último que alguien decidió: ni usar su botón ni abrirla es una decisión.
select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end) as item$a$,
$b$    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)
             -- Quién la abrió o la está haciendo (20261231004000). La propia no se dice.
             || case when busy.at is not null then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || jsonb_build_object('doing', jsonb_strip_nulls(
                  jsonb_build_object('user_id', busy.actor, 'name', public.agent_today_person_internal(p_tenant_id, busy.actor, p_now), 'since', busy.at))))
                else '{}'::jsonb end as item$b$),
  jsonb_build_array($a$and m.decision <> 'acted'
           and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
         order by m.created_at desc limit 1) mark on true$a$,
$b$and m.decision not in ('acted', 'opened')
           and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
         order by m.created_at desc limit 1) mark on true
      left join lateral (
        -- Desde cuándo: el primero de sus toques seguidos.
        select last.actor, (select min(first.created_at) from public.agent_today_marks first
                             where first.tenant_id = p_tenant_id and first.item_key = l.item->>'item_key' and first.actor = last.actor
                               and first.created_at > last.created_at - interval '15 minutes') as at
          from (select m.actor, m.decision, m.created_at from public.agent_today_marks m
                 where m.tenant_id = p_tenant_id and m.item_key = l.item->>'item_key' and m.created_at between p_now - interval '15 minutes' and p_now
                   and m.actor is distinct from p_actor
                 order by m.created_at desc limit 1) last
         where last.decision in ('acted', 'opened')) busy on true$b$)));
select pg_temp.patch_function('public.day_close_agenda_internal(uuid, date, timestamptz, jsonb, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$and m.decision <> 'acted'$a$, $b$and m.decision not in ('acted', 'opened')$b$)));

revoke all on function public.agent_today_person_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

-- Al final: toma la tabla entera hasta el commit, y «Hoy» la lee en cada vuelta.
alter table public.agent_today_marks drop constraint agent_today_marks_decision;
alter table public.agent_today_marks add constraint agent_today_marks_decision
  check (decision in ('opened', 'acted', 'done', 'later', 'dismissed', 'back'));

commit;
