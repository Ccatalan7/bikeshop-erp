-- Las notas del chat y el resumen del taller arman la ficha de cada acción y buscan
-- el mensaje que la acredita. Se conservan los planes de esas dos lecturas por conexión.
-- Los permisos y el cierre de propuestas siguen en sus RPC originales.
-- Prueba: supabase/tests/chat_review_reads_keep_their_plans.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219071000_chat_review_reads_keep_their_plans.sql
-- Sólo cambia código. Sin cambios de datos, políticas ni concesiones.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- Admitir únicamente el cuerpo previo o el ya instalado por esta migración.
do $guard$
declare
  changed text;
begin
  select string_agg(e.fn, ', ') into changed
    from (values
      ('public.chat_review_action_json_internal(public.chat_review_actions)', '17497a1fa10eec412b4dd6fe78e1a5db', '24c6ddcc8073daad0f5208bb33ca3d35'),
      ('public.chat_review_quoted_message_internal(uuid,uuid[],text)', '3387a973d23313676702ade6af3f72fa', 'c28ce1ba4ac7ae1bf43d5bbea7068bb3')
    ) e(fn, previous, installed)
    left join pg_proc p on p.oid=to_regprocedure(e.fn)
    left join pg_language l on l.oid=p.prolang
   where p.oid is null or not (
        (l.lanname='sql' and md5(p.prosrc)=e.previous)
     or (l.lanname='plpgsql' and md5(p.prosrc)=e.installed));
  if changed is not null then
    raise exception 'Cambió la definición de %', changed;
  end if;
end;
$guard$;

CREATE OR REPLACE FUNCTION public.chat_review_action_json_internal(p_action public.chat_review_actions)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select jsonb_strip_nulls(jsonb_build_object(
      'id', p_action.id,
      'kind', p_action.kind,
      'confidence', p_action.confidence,
      'state', p_action.state,
      'quote', p_action.quote,
      'reason', p_action.reason,
      'payload', p_action.payload,
      'result', p_action.result,
      'before', p_action.before,
      'conversation_id', p_action.conversation_id,
      'created_at', p_action.created_at,
      'applied_at', p_action.applied_at,
      'applied_auto', p_action.applied_auto,
      'applied_by_name', case when p_action.applied_by is not null then
        public.erp_actor_display_name(p_action.applied_by, p_action.tenant_id)
      end,
      'undone_at', p_action.undone_at,
      'dismissed_at', p_action.dismissed_at,
      'apply_error', p_action.apply_error,
      'job', (
        select jsonb_strip_nulls(jsonb_build_object(
                 'id', job.id,
                 'number', job.job_number,
                 'status', job.status,
                 'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''),
                 'deadline', job.deadline,
                 'quotation_status', job.quotation_status,
                 'total', public.workshop_notice_quote_total_internal(job)
               ))
          from public.mechanic_jobs job
          left join public.bikes bike
            on bike.id = job.bike_id
           and bike.tenant_id = job.tenant_id
         where job.tenant_id = p_action.tenant_id
           and job.id = p_action.job_id
      ),
      'customer', (
        select jsonb_build_object('id', customer.id, 'name', customer.name)
          from public.whatsapp_conversation_bindings binding
          join public.customers customer
            on customer.id = binding.customer_id
           and customer.tenant_id = binding.tenant_id
         where binding.tenant_id = p_action.tenant_id
           and binding.conversation_id = p_action.conversation_id
         order by binding.last_inbound_at desc nulls last
         limit 1
      ),
      'evidence', (
        select jsonb_build_object(
                 'message_id', message.id,
                 'at', message.created_at,
                 'from', case message.message_direction
                   when 'inbound' then 'cliente' else 'taller' end
               )
          from public.messages message
         where message.tenant_id = p_action.tenant_id
           and message.id = public.chat_review_quoted_message_internal(
                 p_action.tenant_id, p_action.evidence_message_ids, p_action.quote)
      ),
      'task', (
        select jsonb_build_object('id', task.id, 'status', task.status)
          from public.smart_tasks task
         where task.tenant_id = p_action.tenant_id
           and p_action.kind = 'task'
           and task.id::text = p_action.result->>'task_id'
      )
    ))
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_quoted_message_internal(p_tenant_id uuid, p_message_ids uuid[], p_quote text)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
begin
  return (
    select message.id
      from public.messages message
     where message.tenant_id = p_tenant_id and message.id = any (p_message_ids)
     order by position(btrim(regexp_replace(public.unaccent(lower(coalesce(p_quote, ''))), '[^a-z0-9$]+', ' ', 'g'))
                    in btrim(regexp_replace(public.unaccent(lower(coalesce(message.content, ''))), '[^a-z0-9$]+', ' ', 'g'))) > 0 desc,
              array_position(p_message_ids, message.id) desc
     limit 1
  );
end;
$function$;

commit;
