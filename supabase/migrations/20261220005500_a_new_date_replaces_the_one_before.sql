-- Una fecha nueva reemplaza a la anterior (2026-12-19).
--
-- `save_chat_review_visits` sólo reemplazaba las citas cuya hora todavía no
-- pasaba. Con eso quedaban dos vigentes en dos casos reales:
--   - el cliente no llegó a su hora y minutos después avisó que venía otro día:
--     «Hoy» siguió diciendo la cita perdida y el cierre del día lo contaba como
--     «no retiró su bici»;
--   - el chat se volvió a leer pasada la hora: la misma cita se guardó de nuevo
--     al lado de la que ya había.
-- Ahora cada cita que se guarda deja sin efecto las que esa conversación había
-- dado antes, o en el mismo mensaje, para lo mismo. Lo demás no cambia.
begin;
set local lock_timeout = '5s';

create or replace function public.save_chat_review_visits(p_review_id uuid, p_visits jsonb)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_review public.chat_reviews%rowtype;
  v_customer uuid;
  v_item jsonb;
  v_from timestamptz;
  v_to timestamptz;
  v_said_at timestamptz;
  v_message uuid;
  v_job uuid;
  v_purpose text;
  v_saved integer := 0;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'chat-review requiere service role' using errcode = '42501';
  end if;
  select * into v_review from public.chat_reviews review
   where review.id = p_review_id and review.state = 'done'
     and review.finished_at > clock_timestamp() - interval '10 minutes'
   for update;
  if not found then
    return 0;
  end if;
  select binding.customer_id into v_customer
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  update public.customer_visits visit
     set replaced_at = clock_timestamp()
   where visit.tenant_id = v_review.tenant_id and visit.conversation_id = v_review.conversation_id
     and visit.replaced_at is null and visit.expected_to > clock_timestamp();

  for v_item in
    select value from jsonb_array_elements(
      case when jsonb_typeof(p_visits) = 'array' then p_visits else '[]'::jsonb end) limit 4
  loop
    v_from := public.chat_review_local_time_internal(v_item->>'desde');
    v_to := coalesce(public.chat_review_local_time_internal(v_item->>'hasta'), v_from);
    -- La prueba es un mensaje de esta conversación, de lo leído.
    select m.id, m.created_at into v_message, v_said_at
      from public.messages m
     where m.tenant_id = v_review.tenant_id and m.conversation_id = v_review.conversation_id
       and m.message_sequence <= v_review.to_sequence and m.id::text = v_item->>'mensaje';
    if v_from is null or v_message is null or coalesce(v_item->>'motivo', '') not in ('retirar', 'dejar', 'otro')
       or v_to < v_from or v_to >= v_from + interval '24 hours'
       or v_to < clock_timestamp() - interval '1 hour' or v_from > clock_timestamp() + interval '60 days' then
      continue;
    end if;
    v_purpose := case v_item->>'motivo' when 'retirar' then 'pickup' when 'dejar' then 'dropoff' else 'other' end;
    v_job := (select job.id from public.mechanic_jobs job
               where job.tenant_id = v_review.tenant_id and job.customer_id = v_customer and job.deleted_at is null
                 and job.job_number = btrim(v_item->>'trabajo'));
    -- Quien no llegó a las dos y avisa que viene el lunes no faltó, y el mismo
    -- mensaje leído otra vez es la misma cita. Una bici distinta tiene la suya.
    update public.customer_visits visit
       set replaced_at = clock_timestamp()
     where visit.tenant_id = v_review.tenant_id and visit.conversation_id = v_review.conversation_id
       and visit.replaced_at is null and visit.review_id is distinct from v_review.id
       and visit.purpose = v_purpose and visit.said_at <= v_said_at
       and (v_job is null or visit.job_id is null or visit.job_id = v_job);
    insert into public.customer_visits (tenant_id, conversation_id, customer_id, job_id, purpose,
      expected_from, expected_to, said, message_id, said_at, review_id)
    values (v_review.tenant_id, v_review.conversation_id, v_customer, v_job, v_purpose,
      v_from, v_to, left(nullif(btrim(v_item->>'cita'), ''), 300), v_message, v_said_at, v_review.id);
    v_saved := v_saved + 1;
  end loop;
  return v_saved;
end;
$function$;

revoke all on function public.save_chat_review_visits(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.save_chat_review_visits(uuid, jsonb) to service_role;

-- Las que ya quedaron dobles: vale la última que dijo.
update public.customer_visits old
   set replaced_at = newer.created_at
  from (
    select distinct on (o.id) o.id, n.created_at
      from public.customer_visits o
      join public.customer_visits n
        on n.tenant_id = o.tenant_id and n.conversation_id = o.conversation_id and n.purpose = o.purpose
       and n.id <> o.id and n.review_id is distinct from o.review_id
       and (o.job_id is null or n.job_id is null or n.job_id = o.job_id)
       and n.said_at >= o.said_at and n.created_at > o.created_at
     where o.replaced_at is null
     order by o.id, n.created_at
  ) newer
 where newer.id = old.id and old.replaced_at is null;

commit;
