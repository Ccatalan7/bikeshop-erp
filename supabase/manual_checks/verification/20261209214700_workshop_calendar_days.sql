-- Read-back de 20261209214700_workshop_calendar_days.sql (R-48): el
-- calendario del taller. Selects planos: cada 1 / (… )::integer divide por
-- cero cuando su promesa no se cumple. Viñabike es el taller
-- 5443b130-cc28-45af-a420-cd500b288890; su semana es la de Google (lunes a
-- viernes de 10:30 a 19:00, sábado de 10:30 a 15:30).

-- Lo que el operador ve: el calendario de Viñabike de dic-2026 a dic-2027.
select calendar.day, to_char(calendar.day, 'Dy') as dow, calendar.closed, calendar.origin, calendar.name
  from public.workshop_calendar_days calendar
 where calendar.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and calendar.day between date '2026-12-01' and date '2027-12-31'
 order by calendar.day;

select 1 / (count(*) = 1)::integer as calendario_con_rls
  from pg_class relation
 where relation.oid = to_regclass('public.workshop_calendar_days')
   and relation.relrowsecurity;

select 1 / (count(*) = 0)::integer as cada_taller_tiene_cada_feriado
  from public.tenants tenant
  cross join public.chile_public_holidays holiday
 where not exists (
   select 1 from public.workshop_calendar_days calendar
    where calendar.tenant_id = tenant.id
      and calendar.day = holiday.holiday_date);

select 1 / (count(*) = 19)::integer as feriados_dic_2026_a_dic_2027
  from public.workshop_calendar_days calendar
 where calendar.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and calendar.origin = 'holiday'
   and calendar.day between date '2026-12-01' and date '2027-12-31';

select 1 / (count(*) = 1 and bool_and(calendar.day = date '2027-03-27'))::integer as solo_abre_el_sabado_santo
  from public.workshop_calendar_days calendar
 where calendar.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and calendar.day between date '2026-12-01' and date '2027-12-31'
   and not calendar.closed;

select 1 / (count(*) = 6)::integer as irrenunciables_cerrados
  from public.workshop_calendar_days calendar
 where calendar.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and calendar.day between date '2026-12-01' and date '2027-12-31'
   and calendar.closed
   and calendar.day in (date '2026-12-25', date '2027-01-01', date '2027-05-01',
                        date '2027-09-18', date '2027-09-19', date '2027-12-25');

-- Lo medido con los datos de 2026: cerró el 18 y 19-sep, el 12-oct y el
-- 8-dic; trabajó los sábados 4-abr, 15-ago y 31-oct.
select 1 / (count(*) = 7)::integer as calza_con_lo_medido
  from public.workshop_calendar_days calendar
 where calendar.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and ((calendar.day in (date '2026-09-18', date '2026-09-19', date '2026-10-12', date '2026-12-08')
         and calendar.closed)
     or (calendar.day in (date '2026-04-04', date '2026-08-15', date '2026-10-31')
         and not calendar.closed));

select 1 / (
  public.workshop_notice_open_slot_internal('5443b130-cc28-45af-a420-cd500b288890', '2026-12-25 12:00:00-03')
    = '2026-12-26 10:30:00-03'::timestamptz
  and public.workshop_notice_open_slot_internal('5443b130-cc28-45af-a420-cd500b288890', '2026-12-31 20:00:00-03')
    = '2027-01-02 10:30:00-03'::timestamptz
  and public.workshop_notice_open_slot_internal('5443b130-cc28-45af-a420-cd500b288890', '2026-12-12 11:00:00-03')
    = '2026-12-12 11:00:00-03'::timestamptz
  and public.workshop_notice_open_slot_internal('5443b130-cc28-45af-a420-cd500b288890', '2027-03-27 11:00:00-03')
    = '2027-03-27 11:00:00-03'::timestamptz
)::integer as la_pasada_lee_el_calendario;

select 1 / (
  public.workshop_open_hours_internal('5443b130-cc28-45af-a420-cd500b288890',
    '2026-12-14 00:00:00-03', '2026-12-21 00:00:00-03') = 47.5
  and public.workshop_open_hours_internal('5443b130-cc28-45af-a420-cd500b288890',
    '2026-12-21 00:00:00-03', '2026-12-28 00:00:00-03') = 39
)::integer as horas_abiertas_sin_el_feriado;

select 1 / (count(*) = 3)::integer as disparadores_vivos
  from pg_trigger trigger_row
 where not trigger_row.tgisinternal
   and trigger_row.tgenabled = 'O'
   and (trigger_row.tgrelid, trigger_row.tgname) in (
     (to_regclass('public.tenants'), 'trg_seed_workshop_calendar_on_tenant'),
     (to_regclass('public.chile_public_holidays'), 'trg_seed_workshop_calendar_on_holiday'),
     (to_regclass('public.workshop_calendar_days'), 'trg_workshop_calendar_moves_reminders'));

select 1 / (count(*) = 2)::integer as comandos_para_el_equipo
  from (values ('public.workshop_calendar_v1(date,date)'),
               ('public.set_workshop_calendar_day_v1(date,boolean,text)')) as command(signature)
 where to_regprocedure(command.signature) is not null
   and has_function_privilege('authenticated', to_regprocedure(command.signature), 'EXECUTE')
   and not has_function_privilege('anon', to_regprocedure(command.signature), 'EXECUTE');

select 1 / (count(*) = 11)::integer as lo_interno_cerrado
  from (values ('public.chile_holiday_irrenunciable_internal(date)'),
               ('public.workshop_calendar_holiday_closed_internal(date)'),
               ('public.workshop_calendar_seed_internal(uuid,date)'),
               ('public.workshop_calendar_seed_on_tenant_trigger()'),
               ('public.workshop_calendar_seed_on_holiday_trigger()'),
               ('public.workshop_time_zone_internal(uuid)'),
               ('public.workshop_week_hours_internal(uuid)'),
               ('public.workshop_open_periods_internal(uuid,date,date)'),
               ('public.workshop_open_hours_internal(uuid,timestamptz,timestamptz)'),
               ('public.workshop_notice_open_slot_internal(uuid,timestamptz)'),
               ('public.workshop_calendar_moves_reminders_trigger()')) as internal(signature)
 where to_regprocedure(internal.signature) is not null
   and not has_function_privilege('anon', to_regprocedure(internal.signature), 'EXECUTE')
   and not has_function_privilege('authenticated', to_regprocedure(internal.signature), 'EXECUTE');
