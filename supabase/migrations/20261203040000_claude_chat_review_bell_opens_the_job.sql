-- El aviso de la campana abre el trabajo (dueño, 2026-12-03).
--
-- Cada revisión que registra o deja algo avisa en la campana del ERP. El aviso
-- llevaba a la lista «Claude en los chats»; cuando todo lo que trae es de un
-- solo trabajo, ahora abre ese trabajo: ahí están la nota de Claude con su
-- «Deshacer», las líneas del adicional y el chat. La lista sigue en el menú
-- del taller. De paso, el aviso funciona en una app que todavía no se
-- actualiza y no conoce la lista: el trabajo existe en todas.

create or replace function public.chat_review_notify_internal(p_review_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_review public.chat_reviews%rowtype;
  v_customer text;
  v_applied integer;
  v_pending integer;
  v_lines text;
  v_jobs integer;
  v_job_id uuid;
begin
  select * into v_review
    from public.chat_reviews review
   where review.id = p_review_id;
  if not found then
    return;
  end if;

  select count(*) filter (where action.state = 'applied'),
         count(*) filter (where action.state in ('proposed', 'failed')),
         string_agg(
           case
             when action.state = 'applied' then '' else 'Por revisar: ' end
           || case action.kind
             when 'quote_approval' then
               coalesce(job.job_number || ' · ', '') || 'sí al presupuesto'
               || coalesce(' · ' || public.chat_review_money_internal(
                    (action.result->>'total')::numeric), '')
             when 'deadline' then
               coalesce(job.job_number || ' · ', '') || 'entrega '
               || coalesce(public.chat_review_when_internal(
                    public.chat_review_local_time_internal(
                      action.payload->>'plazo')), '')
             else 'tarea: ' || (action.payload->>'tarea_titulo')
           end,
           E'\n' order by action.created_at, action.id
         ),
         count(distinct coalesce(action.job_id::text, 'sin trabajo')),
         (array_agg(action.job_id))[1]
    into v_applied, v_pending, v_lines, v_jobs, v_job_id
    from public.chat_review_actions action
    left join public.mechanic_jobs job
      on job.id = action.job_id
     and job.tenant_id = action.tenant_id
   where action.review_id = v_review.id
     and action.state in ('applied', 'proposed', 'failed');

  if coalesce(v_applied, 0) + coalesce(v_pending, 0) = 0 then
    return;
  end if;
  -- En sombra todo queda propuesto: avisar cada revisión sería ruido. La
  -- pantalla «Claude en los chats» las junta.
  if v_review.mode <> 'act' then
    return;
  end if;

  select customer.name into v_customer
    from public.whatsapp_conversation_bindings binding
    join public.customers customer
      on customer.id = binding.customer_id
     and customer.tenant_id = binding.tenant_id
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
   order by binding.last_inbound_at desc nulls last
   limit 1;

  insert into public.erp_notifications (
    tenant_id, type, title, body, route, entity_type, entity_id, severity, data
  ) values (
    v_review.tenant_id,
    'chat_review_actions',
    case
      when v_applied = 0 then 'Claude dejó algo por revisar'
      when v_applied = 1 then 'Claude registró algo del chat'
      else 'Claude registró ' || v_applied || ' cosas del chat'
    end || coalesce(' con ' || v_customer, ''),
    left(v_lines, 600),
    -- Todo es de un solo trabajo: el aviso abre ese trabajo, donde están la
    -- nota de Claude, su «Deshacer» y el chat. Si no, la lista.
    case when v_jobs = 1 and v_job_id is not null
      then '/taller/pegas/' || v_job_id::text
      else '/taller/claude' end,
    'chat_review',
    v_review.id,
    case when v_pending > 0 then 'warning' else 'info' end,
    jsonb_build_object('applied', v_applied, 'pending', v_pending)
  )
  on conflict (tenant_id, type, entity_type, entity_id) do nothing;
end;
$$;

revoke all on function public.chat_review_notify_internal(uuid)
  from public, anon, authenticated, service_role;
