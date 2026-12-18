-- Quién hace el trabajo del mesón, semana a semana (2026-12-18).
--
-- El traspaso de quien más sabe del taller se mide por cuánto del trabajo sigue
-- pasando por él. El ERP no lo sabía: casi todo se hace con una sola cuenta, que
-- también usa quien lo cubre. Las marcas de entrada y salida (`attendances`) sí lo
-- dicen, y el dueño lo confirmó: cuando él está, lo hace él; cuando no, lo hace quien
-- está de turno.
--
-- Cada acción va a uno de tres lados:
--   * hecha con la cuenta propia de otra persona del taller: «otro»;
--   * con la de quien más sabe (o sin cuenta): «él» si estaba marcado; «otro» si no
--     estaba pero había otra persona marcada; «fuera de turno» si no había nadie.
-- Quien más sabe es `company_settings.shop_manual_teacher` (un empleado), el mismo a
-- quien «Así se hace aquí» le pregunta primero. Vacío, todo cuenta como «otro».
--
-- Se cuentan los trabajos recibidos, los presupuestos enviados, las ventas, las
-- compras anotadas y los mensajes de WhatsApp escritos por una persona. Sólo lee.

begin;

set local lock_timeout = '5s';

create or replace function public.counter_work_share_internal(p_tenant_id uuid, p_from timestamptz, p_to timestamptz)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with expert as (
    select e.id, e.user_id, nullif(btrim(e.first_name), '') as name
      from public.company_settings s
      join public.employees e on e.tenant_id = s.tenant_id
                             and e.id::text = btrim(s.value::text, '"')
     where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher'
     limit 1
  ), acts as (
    select 'jobs' as task, j.created_at as at, j.created_by as actor
      from public.mechanic_jobs j
     where j.tenant_id = p_tenant_id and j.created_at >= p_from and j.created_at < p_to
       and j.deleted_at is null and not public.job_is_test_internal(j)
    union all
    select 'quotes', q.first_sent_at, q.sent_by
      from public.mechanic_job_quote_versions q
     where q.tenant_id = p_tenant_id and q.first_sent_at >= p_from and q.first_sent_at < p_to
    union all
    select 'sales', s.created_at, s.created_by
      from public.sales_invoices s
     where s.tenant_id = p_tenant_id and s.created_at >= p_from and s.created_at < p_to
       and public.sales_invoice_is_sale_internal(s.status, s.voided_at)
    union all
    select 'purchases', p.created_at, p.created_by
      from public.purchase_invoices p
     where p.tenant_id = p_tenant_id and p.created_at >= p_from and p.created_at < p_to
    union all
    select 'messages', m.created_at, m.sender_id
      from public.messages m
      join public.conversations c on c.id = m.conversation_id and c.tenant_id = p_tenant_id
     where m.created_at >= p_from and m.created_at < p_to
       and m.message_direction = 'outbound' and m.sender_id is not null
  ), judged as (
    select a.task, a.at,
           case
             when own.id is not null and own.id is distinct from (select id from expert) then 'others'
             when exists (select 1 from public.attendances x
                           where x.tenant_id = p_tenant_id and x.employee_id = (select id from expert)
                             and a.at between x.check_in and coalesce(x.check_out, x.check_in + interval '12 hours')) then 'expert'
             when exists (select 1 from public.attendances x
                           where x.tenant_id = p_tenant_id and x.employee_id is distinct from (select id from expert)
                             and a.at between x.check_in and coalesce(x.check_out, x.check_in + interval '12 hours')) then 'others'
             else 'off_shift' end as who
      from acts a
      left join public.employees own on own.tenant_id = p_tenant_id and own.user_id = a.actor and a.actor is not null
  ), weeks as (
    select date_trunc('week', at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as week, who
      from judged
  )
  select jsonb_build_object(
    'expert', (select jsonb_build_object('employee_id', id, 'name', name) from expert),
    'from', p_from, 'to', p_to,
    'tasks', coalesce((
      select jsonb_agg(jsonb_build_object(
               'task', t.task, 'total', t.total, 'expert', t.expert, 'others', t.others, 'off_shift', t.off_shift)
               order by array_position(array['jobs', 'quotes', 'sales', 'purchases', 'messages'], t.task))
        from (select task, count(*) as total,
                     count(*) filter (where who = 'expert') as expert,
                     count(*) filter (where who = 'others') as others,
                     count(*) filter (where who = 'off_shift') as off_shift
                from judged group by task) t), '[]'::jsonb),
    'weeks', coalesce((
      select jsonb_agg(jsonb_build_object(
               'week', w.week, 'total', w.total, 'expert', w.expert,
               'expert_share', case when w.total > 0 then round(w.expert::numeric / w.total, 3) end)
               order by w.week)
        from (select week, count(*) as total, count(*) filter (where who = 'expert') as expert
                from weeks group by week) w), '[]'::jsonb));
$function$;

create or replace function public.counter_work_share_v1(p_from date default null, p_to date default null)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_zone text;
  v_to date;
  v_from date;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'counter_work_share_forbidden';
  end if;
  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_to := coalesce(p_to, public.tenant_business_date(v_tenant, clock_timestamp()) + 1);
  v_from := coalesce(p_from, v_to - 56);
  return public.counter_work_share_internal(v_tenant, (v_from::timestamp at time zone v_zone), (v_to::timestamp at time zone v_zone));
end;
$function$;

revoke all on function public.counter_work_share_internal(uuid, timestamptz, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.counter_work_share_v1(date, date) from public, anon;
grant execute on function public.counter_work_share_v1(date, date) to authenticated;

comment on function public.counter_work_share_v1(date, date) is
  'Cuánto del trabajo del mesón hace quien más sabe y cuánto los demás, por las marcas de entrada y salida. Por defecto, las últimas ocho semanas. Sólo para quien lleva la contabilidad.';

notify pgrst, 'reload schema';

commit;
