-- Lo que espera a que vuelva quien más sabe (2026-12-18).
--
-- La cifra que dice si el traspaso avanza: de lo que nace mientras lo cubren
-- (él sin marcar y otra persona marcada), cuánto se resuelve antes de que él
-- vuelva a marcar. Medido el 18-dic en 60 días: los 8 presupuestos de trabajos
-- recibidos así salieron recién cuando volvió; de 69 esperas de chat, 16 lo
-- esperaron. Se cuenta:
--   * presupuestos: trabajos recibidos en la cobertura que tuvieron presupuesto;
--     si el primero salió antes de su vuelta o después;
--   * chats: mensajes que abren una espera (el anterior del chat fue nuestro, o
--     no hay) y si una persona contestó antes de su vuelta, después o nunca.
-- `counter_work_share_v1` lo devuelve en `cover`. Sólo lee.

begin;

set local lock_timeout = '5s';

create or replace function public.counter_cover_waits_internal(p_tenant_id uuid, p_from timestamptz, p_to timestamptz)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with expert as (
    select e.id
      from public.company_settings s
      join public.employees e on e.tenant_id = s.tenant_id
                             and e.id::text = btrim(s.value::text, '"')
     where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher'
     limit 1
  ), shifts as (
    -- Hasta 30 días después: su vuelta puede caer fuera del tramo.
    select x.employee_id = (select id from expert) as is_expert,
           x.check_in as s, coalesce(x.check_out, x.check_in + interval '12 hours') as e
      from public.attendances x
     where x.tenant_id = p_tenant_id
       and x.check_in < p_to + interval '30 days'
       and coalesce(x.check_out, x.check_in + interval '12 hours') > p_from - interval '1 day'
  ), born as (
    select 'quotes' as kind, j.created_at as at,
           (select min(v.first_sent_at) from public.mechanic_job_quote_versions v
             where v.tenant_id = p_tenant_id and v.job_id = j.id and v.first_sent_at is not null) as done_at
      from public.mechanic_jobs j
     where j.tenant_id = p_tenant_id and j.created_at >= p_from and j.created_at < p_to
       and j.deleted_at is null and not public.job_is_test_internal(j)
    union all
    select 'replies', m.created_at,
           (select min(o.created_at) from public.messages o
             where o.conversation_id = m.conversation_id and o.message_direction = 'outbound'
               and o.sender_id is not null and o.created_at > m.created_at)
      from public.messages m
      join public.conversations c on c.id = m.conversation_id and c.tenant_id = p_tenant_id
     where m.created_at >= p_from and m.created_at < p_to and m.message_direction = 'inbound'
       and coalesce((select p.message_direction from public.messages p
                      where p.conversation_id = m.conversation_id and p.created_at < m.created_at
                      order by p.created_at desc limit 1), 'outbound') = 'outbound'
  ), cover as (
    select b.kind, b.done_at, (select min(sh.s) from shifts sh where sh.is_expert and sh.s > b.at) as back
      from born b
     where (select id from expert) is not null
       and not exists (select 1 from shifts sh where sh.is_expert and b.at between sh.s and sh.e)
       and exists (select 1 from shifts sh where not sh.is_expert and b.at between sh.s and sh.e)
  )
  select jsonb_build_object(
    'quotes', jsonb_build_object(
      'total', count(*) filter (where kind = 'quotes' and done_at is not null),
      'before_return', count(*) filter (where kind = 'quotes' and done_at is not null and (back is null or done_at < back)),
      'waited', count(*) filter (where kind = 'quotes' and done_at >= back)),
    'replies', jsonb_build_object(
      'total', count(*) filter (where kind = 'replies'),
      'before_return', count(*) filter (where kind = 'replies' and done_at is not null and (back is null or done_at < back)),
      'waited', count(*) filter (where kind = 'replies' and done_at >= back),
      'unanswered', count(*) filter (where kind = 'replies' and done_at is null)))
    from cover
$function$;

revoke all on function public.counter_cover_waits_internal(uuid, timestamptz, timestamptz) from public, anon, authenticated, service_role;

-- `counter_work_share_internal` la devuelve en `cover`; el resto queda igual.
do $cover$
declare
  v_function regprocedure := 'public.counter_work_share_internal(uuid,timestamptz,timestamptz)'::regprocedure;
  v_line text := $l$'from', p_from, 'to', p_to,$l$;
  v_new text := $l$'from', p_from, 'to', p_to,
    'cover', public.counter_cover_waits_internal(p_tenant_id, p_from, p_to),$l$;
  v_body text := pg_get_functiondef(v_function);
begin
  if position('counter_cover_waits_internal' in v_body) > 0 then
    return;
  end if;
  if (length(v_body) - length(replace(v_body, v_line, ''))) / length(v_line) <> 1 then
    raise exception 'counter_work_share_internal no es la que se revisó';
  end if;
  execute replace(v_body, v_line, v_new);
end;
$cover$;

notify pgrst, 'reload schema';

commit;
