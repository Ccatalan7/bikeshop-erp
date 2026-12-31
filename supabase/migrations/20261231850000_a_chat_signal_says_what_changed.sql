-- Candados: ninguno sobre tablas; reemplaza una función y crea otra. Dura menos de 0,1 s y no espera a nadie.
--
-- El aviso de un chat dice si sólo lo leyeron, y no se repite por la hora del último mensaje (R-392).
--
-- Un WhatsApp que entra o sale mueve su chat varias veces: el mensaje le pone la hora, el envío vuelve a escribir la
-- misma fila (`ensure_whatsapp_conversation_binding`) y quien lo abre avanza hasta dónde se leyó. Cada una avisaba
-- «cambió este chat» sin decir qué, y cada aparato con el ERP abierto volvía a pedirlo: el 2026-12-31 fueron de 7 a 21
-- lecturas por mensaje en cada uno.
--
-- 1. Un chat al que sólo se le movió la hora ya no avisa: de eso avisó el mensaje.
-- 2. Si sólo se leyó, el aviso trae hasta qué mensaje (`read_through`), y el «sin leer» se borra sin preguntar.
--    Una versión anterior de la app no mira estos datos y sigue como antes: pregunta con cada aviso.
-- 3. El de un mensaje trae su número: si es más nuevo que el último de la lista, se perdió un aviso y se pregunta.
-- 4. Lo que la lista pide de un chat que cambió sale en una sola pregunta (`inbox_changes_v1`): eran tres, en dos
--    viajes. Contesta lo mismo que esas tres, con los permisos de cada una.
--
-- Ningún vínculo se anuncia tocando sólo la hora: al vincular un chat con un trabajo, una factura o un proveedor
-- cambian `context_type`, `context_id` o `counterparty_type`, y eso sigue avisando como cambio.
--
-- Prueba: supabase/tests/a_chat_signal_says_what_changed.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231850000_a_chat_signal_says_what_changed.sql
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

select pg_temp.patch_function('public.broadcast_messaging_change()', jsonb_build_array(
  jsonb_build_array($a$declare
  v_record jsonb;
$a$, $b$declare
  -- Lo que se mueve en un chat con cada mensaje y con cada lectura.
  c_quiet constant text[] := array['last_message_at', 'updated_at',
                                   'staff_last_read_at', 'staff_last_read_message_sequence'];
  v_before jsonb;
  v_record jsonb;
$b$),
  jsonb_build_array($a$      'external_status', v_record ->> 'external_status'
$a$, $b$      'external_status', v_record ->> 'external_status',
      'message_sequence', v_record -> 'message_sequence'
$b$),
  jsonb_build_array($a$    v_payload := v_payload || jsonb_build_object(
      'conversation_id', v_record ->> 'id'
    );
$a$, $b$    v_payload := v_payload || jsonb_build_object(
      'conversation_id', v_record ->> 'id'
    );
    if tg_op = 'UPDATE' then
      v_before := to_jsonb(old);
      if v_record - c_quiet = v_before - c_quiet then
        -- La hora del último mensaje: de eso ya avisó el mensaje.
        if v_record -> 'staff_last_read_at' = v_before -> 'staff_last_read_at'
           and v_record -> 'staff_last_read_message_sequence' = v_before -> 'staff_last_read_message_sequence' then
          return new;
        end if;
        v_payload := v_payload || jsonb_build_object(
          'read_through', v_record -> 'staff_last_read_message_sequence'
        );
      end if;
    end if;
$b$)));

create function public.inbox_changes_v1(p_conversation_ids uuid[], p_type text default null)
returns jsonb
language sql
stable
security invoker
set search_path to 'pg_catalog', 'public'
as $$
  select jsonb_build_object(
    'conversations', coalesce((select jsonb_agg(chat.value)
                                 from public.inbox_conversations_by_ids_v1(p_conversation_ids, p_type) as chat(value)), '[]'::jsonb),
    'unread', coalesce((select jsonb_agg(to_jsonb(counted))
                          from public.inbox_unread_counts_by_ids_v1(p_conversation_ids) counted), '[]'::jsonb),
    'latest', coalesce((select jsonb_agg(to_jsonb(newest))
                          from public.inbox_latest_messages_v1(p_conversation_ids) newest), '[]'::jsonb));
$$;
revoke all on function public.inbox_changes_v1(uuid[], text) from public, anon;
grant execute on function public.inbox_changes_v1(uuid[], text) to authenticated, service_role;
comment on function public.inbox_changes_v1(uuid[], text) is
  'Lo que la bandeja muestra de los chats que cambiaron, en una pregunta: la fila, lo sin leer y lo último. Los permisos son los de las tres funciones que junta.';

commit;
