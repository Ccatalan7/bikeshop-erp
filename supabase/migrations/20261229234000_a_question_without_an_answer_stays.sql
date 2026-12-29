-- Una pregunta que se quedó sin respuesta sigue en la conversación (R-238).
--
-- En la pantalla se ve igual, así que lo que la persona escribe después la completa. Al modelo se le
-- escondía: el 2026-12-28 falló «¿hay un pago por…?», siguió «dentro del mes de diciembre» y se
-- contestó de otra cosa. Sólo queda fuera la que el proveedor no aceptó, porque haría fallar también
-- a las que vienen. El gateway junta la pregunta sin respuesta con la que le sigue.

create or replace function public.assistant_question_left_out_internal_v1(p_message_id uuid)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select exists (
    select 1
      from public.assistant_runs run
     where run.request_message_id = p_message_id
       and run.status in ('failed', 'cancelled', 'timed_out')
       and run.error_code ~ '^provider_(rejected|invalid_response)'
  )
$function$;

comment on function public.assistant_question_left_out_internal_v1(uuid) is
  'Si una pregunta sin respuesta no se le muestra al asistente: sólo la que el proveedor no aceptó.';

revoke all on function public.assistant_question_left_out_internal_v1(uuid)
  from public, anon, authenticated, service_role;

do $patch$
declare
  v_def text;
  pair text[];
  edits text[] := array[
    ['public.assistant_run_snapshot_internal_v1(uuid,boolean,uuid,bigint,timestamptz)',
     'and not exists (
            select 1
            from public.assistant_runs terminal_run
            where terminal_run.request_message_id = message.id
              and terminal_run.status in (''failed'', ''cancelled'', ''timed_out'')
          )',
     'and not public.assistant_question_left_out_internal_v1(message.id)'],
    ['public.assistant_turn_references_v1(uuid,jsonb)',
     'and not exists (select 1 from public.assistant_runs failed
               where failed.request_message_id = message.id
                 and failed.status in (''failed'', ''cancelled'', ''timed_out''))',
     'and not public.assistant_question_left_out_internal_v1(message.id)'],
    ['public.assistant_turn_references_v1(uuid,jsonb)',
     '-- ahora. Un turno que falló no se ve en la conversación y no cuenta.',
     '-- ahora. Lo de un turno que falló también cuenta: sigue en la conversación.']
  ];
begin
  foreach pair slice 1 in array edits loop
    v_def := pg_get_functiondef(pair[1]::regprocedure);
    if (length(v_def) - length(replace(v_def, pair[2], ''))) <> length(pair[2]) then
      raise exception 'Revisar %: el texto esperado no está una sola vez', pair[1];
    end if;
    execute replace(v_def, pair[2], pair[3]);
  end loop;
end
$patch$;
