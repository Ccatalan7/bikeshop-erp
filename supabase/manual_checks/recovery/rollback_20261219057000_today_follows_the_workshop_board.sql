-- Vuelta atrás de 20261219057000_today_follows_the_workshop_board.sql.
begin;
set local lock_timeout = '5s';

do $sync$
declare
  change record;
  definition text;
begin
  for change in
    select * from (values
      ('public.workshop_board_v1()'::regprocedure,
       $from$coalesce(public.workshop_step_label_internal(plan.code), plan.code)$from$,
       $to$case plan.code
           when 'diagnose' then 'diagnosticar'
           when 'send_quote' then 'enviar el presupuesto'
           when 'resend_quote' then 'reenviar el presupuesto'
           when 'approve' then 'que el cliente apruebe'
           when 'approve_phone' then 'que el cliente apruebe'
           when 'approve_change' then 'que el cliente apruebe el cambio'
           when 'ask_change' then 'preguntarle el cambio al cliente'
           when 'notify_change' then 'avisarle el cambio al cliente'
           when 'start' then 'comenzar'
           when 'finish' then 'terminar'
           when 'collect' then 'cobrar'
           when 'deliver' then 'entregar'
           when 'resume' then 'seguir: está en pausa'
           when 'part_arrived' then 'que llegue el repuesto'
           when 'contacted' then 'contactar al cliente'
           when 'picked_up' then 'que la retiren'
           when 'release' then 'que la retiren'
           else plan.code end$to$),
      ('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure,
       $from$when 'recepcion' then 'job_workshop'$from$,
       $to$when 'recepcion' then 'job_diagnose'$to$),
      ('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure,
       $from$-- Sólo cambia la tarjeta. La llave conserva las postergaciones.
         -- La antigüedad del envío no prueba que siga esperando respuesta.
         case when picked.place = 7 or (jobs.stage = 'recepcion' and (
           (picked.place = 11 and coalesce(jobs.step, '') not in ('approve', 'approve_phone'))
           or (picked.place = 12 and jobs.step is not null))) then
           case jobs.step when 'diagnose' then 'job_diagnose'
                          when 'prepare_quote' then 'job_quote'
                          else 'job_workshop' end
           else picked.kind end, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,$from$,
       $to$picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,$to$),
      ('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure,
       $from$        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      when p_kind = 'job_quote' and p_data#>>'{missing,sent}' is not null
        then 'Completar el presupuesto de ' || coalesce(who, number)
      when p_kind in ('job_quote', 'job_diagnose', 'job_workshop') then case p_data#>>'{job,step}'
        when 'diagnose' then 'Diagnosticar la de ' || coalesce(who, number)
        when 'start' then 'Empezar la de ' || coalesce(who, number)
        when 'finish' then 'Terminar la de ' || coalesce(who, number)
        when 'send_quote' then 'Enviar el presupuesto a ' || coalesce(who, number)
        when 'resend_quote' then 'Reenviar el presupuesto a ' || coalesce(who, number)
        else concat_ws(' · ', 'Falta ' || coalesce(public.workshop_step_label_internal(p_data#>>'{job,step}'),
                                                   'revisar el trabajo'), who) end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end$from$,
       $to$        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)$to$)
    ) as changes(signature, before_sql, after_sql)
  loop
    definition := pg_get_functiondef(change.signature);
    if length(definition) - length(replace(definition, change.before_sql, '')) = length(change.before_sql) then
      execute replace(definition, change.before_sql, change.after_sql);
    elsif strpos(definition, change.before_sql) > 0 or strpos(definition, change.after_sql) = 0 then
      raise exception 'Cambió %, revisar antes de continuar', change.signature;
    end if;
  end loop;
end;
$sync$;

drop function if exists public.workshop_step_label_internal(text);
commit;
