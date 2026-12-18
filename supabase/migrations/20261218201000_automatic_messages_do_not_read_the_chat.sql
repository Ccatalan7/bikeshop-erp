-- Un mensaje automático no marca el chat como leído (R-127, 2026-12-18).
--
-- La regla de mayo (20260518135000, reescrita en 20260719210000): si alguien
-- del equipo le contesta al cliente, lo anterior deja de contar como no leído
-- para todos. El disparador lo decidía por el remitente: una persona con perfil
-- activo en el taller. Desde noviembre los avisos del taller, la petición de
-- reseña, la respuesta al tocar un botón, la confirmación y el ajuste del
-- presupuesto y la IA fuera de horario salen a nombre de quien atiende el
-- trabajo. El disparador los tomaba por una respuesta: adelantaba el cursor del
-- equipo por encima de lo que el cliente había escrito, y el push silencioso de
-- 20261008160000 borraba esa notificación en todos los teléfonos.
--
-- Medido en producción el 2026-12-18: en 30 días, 88 mensajes de clientes
-- (38 chats) tuvieron como siguiente salida un mensaje automático, y 34 de ellos
-- nunca recibieron una respuesta humana después; ese día había 3 escondidos en
-- 2 chats, uno de las 17:28.
--
-- La etiqueta `metadata.source` no sirve para decidirlo: la bandeja de salida
-- de WhatsApp (20260903233000) no la copia en la primera fila, la agrega el
-- despachador después con un UPDATE, y el disparador corre en el INSERT. Lo
-- encontró GPT al revisar el arreglo antes de construirlo. Lo que sí está en el
-- INSERT es la llave del mensaje (`client_message_id`): el compositor del chat
-- de la app la arma siempre con `temp-` (texto, plantilla, archivo, foto,
-- Instagram), y cada automatización con la suya (`workshop-notice:`,
-- `review-request:`, `card-reply:`, `quote-review:`, `after-hours:`,
-- `supplier-order:`). Mandar una factura o un comprobante desde otra pantalla
-- tampoco es leer el chat.
--
-- Arreglo:
-- 1. `chat_message_written_by_a_person_internal(metadata)`: lo escribió una
--    persona en el chat sólo si trae la llave del compositor. Es evidencia
--    positiva: una automatización nueva, con cualquier llave, no lee el chat. Si
--    un día el compositor cambia su llave, la falla se ve (el chat queda sin
--    leer después de contestar), en vez de esconder mensajes.
-- 2. El disparador de los mensajes la exige para mover el cursor del equipo.
-- 3. Las dos mediciones del mesón de este mismo día (20261218100000 y
--    20261218112000) contaban cualquier saliente con remitente como trabajo de
--    una persona y como respuesta a una espera, y un aviso en medio partía una
--    espera en dos: ahora sólo cuenta lo que escribió una persona.
-- 4. Lo que un mensaje automático escondió en los últimos 7 días vuelve a contar:
--    el cursor del equipo baja hasta justo antes del primer mensaje del cliente
--    que ninguna persona leyó ni contestó. Bajar el cursor no manda push. Más
--    atrás sería ruido: la historia se deja como está.
--
-- Prueba: supabase/tests/automatic_messages_do_not_read_the_chat.sql y
-- supabase/tests/messaging_access_hardening.sql (#44: la respuesta real a un
-- botón, por la bandeja de salida, escondía el mensaje del cliente).

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

do $guard$
begin
  -- El cuerpo que se reemplaza es el de 20260719210000. Si alguien lo cambió,
  -- se revisa antes de pisarlo.
  if (select md5(p.prosrc)
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
       where n.nspname = 'public'
         and p.proname = 'update_conversation_timestamp')
     is distinct from '4dea3f80040cc17b5805a4f2f3c6c54d' then
    raise exception 'update_conversation_timestamp cambió desde 20260719210000; revisarla antes de reemplazarla';
  end if;
end
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Lo escribió una persona en el chat
-- ---------------------------------------------------------------------------

create or replace function public.chat_message_written_by_a_person_internal(p_metadata jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- La llave que arma el compositor del chat de la app: `temp-…` (texto,
  -- `temp-wa-…`, `temp-wa-template-…`, `temp-file-…`, `temp-meta-…`). Todo lo
  -- demás saliente lo mandó el ERP solo o salió de otra pantalla.
  select coalesce(p_metadata ->> 'client_message_id', '') like 'temp-%';
$$;

revoke all on function public.chat_message_written_by_a_person_internal(jsonb)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Sólo una persona lee el chat
-- ---------------------------------------------------------------------------

create or replace function public.update_conversation_timestamp()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_sender_is_staff boolean := false;
  v_message_direction text := to_jsonb(new)->>'message_direction';
  v_staff_reply boolean := false;
begin
  if new.sender_id is not null then
    select exists (
      select 1
      from public.user_profiles profile
      where profile.user_id = new.sender_id
        and profile.tenant_id = new.tenant_id
        and coalesce(profile.is_active, true)
    ) into v_sender_is_staff;
  end if;

  -- Sólo lo que escribe una persona en el chat lo lee (R-127, 2026-12-18):
  -- un aviso, una reseña, la respuesta a un botón o la IA salen a nombre de
  -- quien atiende el trabajo y no leyeron nada.
  v_staff_reply := v_sender_is_staff
    and coalesce(new.type, 'text') <> 'system'
    and coalesce(v_message_direction, 'outbound') <> 'inbound'
    and public.chat_message_written_by_a_person_internal(new.metadata);

  update public.conversations conversation
  set last_message_at = greatest(
        coalesce(conversation.last_message_at, new.created_at),
        new.created_at
      ),
      updated_at = greatest(
        coalesce(conversation.updated_at, new.created_at),
        new.created_at
      ),
      staff_last_read_at = case
        when conversation.type = 'support'
          and v_staff_reply
          and new.message_sequence > coalesce(
            conversation.staff_last_read_message_sequence,
            0
          )
        then new.created_at
        else conversation.staff_last_read_at
      end,
      staff_last_read_message_sequence = case
        when conversation.type = 'support' and v_staff_reply
        then greatest(
          coalesce(conversation.staff_last_read_message_sequence, 0),
          new.message_sequence
        )
        else conversation.staff_last_read_message_sequence
      end
  where conversation.id = new.conversation_id
    and conversation.tenant_id = new.tenant_id;

  if not found then
    raise exception 'Message tenant does not match its parent conversation'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Las mediciones del mesón cuentan sólo lo que escribió una persona
-- ---------------------------------------------------------------------------

do $share$
declare
  v_function regprocedure := 'public.counter_work_share_internal(uuid,timestamptz,timestamptz)'::regprocedure;
  v_line text := $l$       and m.message_direction = 'outbound' and m.sender_id is not null$l$;
  v_new text := $l$       and m.message_direction = 'outbound' and m.sender_id is not null
       and public.chat_message_written_by_a_person_internal(m.metadata)$l$;
  v_body text := pg_get_functiondef(v_function);
begin
  if (length(v_body) - length(replace(v_body, v_line, ''))) / length(v_line) <> 1
     or position('chat_message_written_by_a_person_internal' in v_body) > 0 then
    raise exception 'counter_work_share_internal no es la que se revisó';
  end if;
  execute replace(v_body, v_line, v_new);
end;
$share$;

do $cover$
declare
  v_function regprocedure := 'public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)'::regprocedure;
  v_line text := $l$               and o.sender_id is not null and o.created_at > m.created_at)$l$;
  v_new text := $l$               and o.sender_id is not null and o.created_at > m.created_at
               and public.chat_message_written_by_a_person_internal(o.metadata))$l$;
  -- Una espera nace con el primer mensaje del cliente después de una respuesta.
  -- Un aviso automático en medio no es respuesta: no parte una espera en dos
  -- (lo encontró GPT en la segunda revisión).
  v_previous text := $l$                      where p.conversation_id = m.conversation_id and p.created_at < m.created_at$l$;
  v_previous_new text := $l$                      where p.conversation_id = m.conversation_id and p.created_at < m.created_at
                        and (p.message_direction = 'inbound'
                             or public.chat_message_written_by_a_person_internal(p.metadata))$l$;
  v_body text := pg_get_functiondef(v_function);
begin
  if (length(v_body) - length(replace(v_body, v_line, ''))) / length(v_line) <> 1
     or (length(v_body) - length(replace(v_body, v_previous, ''))) / length(v_previous) <> 1
     or position('chat_message_written_by_a_person_internal' in v_body) > 0 then
    raise exception 'counter_cover_waits_internal no es la que se revisó';
  end if;
  execute replace(replace(v_body, v_line, v_new), v_previous, v_previous_new);
end;
$cover$;

-- ---------------------------------------------------------------------------
-- 4. Lo que un mensaje automático escondió en los últimos 7 días vuelve a contar
-- ---------------------------------------------------------------------------

do $repair$
declare
  v_rows integer;
begin
  -- Se toman los chats de atención con candado: nadie lee ni contesta entre la
  -- medición y el cambio.
  perform 1 from public.conversations c
   where c.type = 'support' and c.staff_last_read_message_sequence is not null
     and exists (select 1 from public.messages m
                  where m.conversation_id = c.id and m.tenant_id = c.tenant_id
                    and m.created_at > now() - interval '7 days'
                    and m.message_sequence <= c.staff_last_read_message_sequence)
   for update of c;

  with human as (
    -- Hasta dónde leyó o contestó una persona del equipo: lo leído por cada
    -- persona (`mark_conversation_read`) y lo último que escribió una persona.
    select c.id,
           c.tenant_id,
           c.staff_last_read_message_sequence as cursor_now,
           greatest(
             (select max(p.last_read_message_sequence)
                from public.conversation_participants p
                join public.user_profiles up
                  on up.user_id = p.user_id and up.tenant_id = c.tenant_id
               where p.conversation_id = c.id and p.tenant_id = c.tenant_id),
             (select max(m.message_sequence)
                from public.messages m
               where m.conversation_id = c.id and m.tenant_id = c.tenant_id
                 and coalesce(m.type, 'text') <> 'system'
                 and coalesce(m.message_direction, 'outbound') <> 'inbound'
                 and public.chat_message_written_by_a_person_internal(m.metadata)
                 and exists (select 1 from public.user_profiles up
                              where up.user_id = m.sender_id and up.tenant_id = m.tenant_id))
           ) as human_cursor
      from public.conversations c
     where c.type = 'support'
       and c.staff_last_read_message_sequence is not null
  ),
  hidden as (
    select h.id, h.tenant_id, min(m.message_sequence) as first_hidden
      from human h
      join public.messages m on m.conversation_id = h.id and m.tenant_id = h.tenant_id
     where m.message_sequence > coalesce(h.human_cursor, 0)
       and m.message_sequence <= h.cursor_now
       and coalesce(m.type, 'text') <> 'system'
       and (m.message_direction = 'inbound'
            or (m.message_direction is null and m.sender_id is null))
       and m.created_at > now() - interval '7 days'
     group by h.id, h.tenant_id
  ),
  target as (
    select hd.id, hd.tenant_id, before_hidden.message_sequence, before_hidden.created_at
      from hidden hd
      left join lateral (
        select m.message_sequence, m.created_at
          from public.messages m
         where m.conversation_id = hd.id and m.tenant_id = hd.tenant_id
           and m.message_sequence < hd.first_hidden
         order by m.message_sequence desc
         limit 1
      ) before_hidden on true
  )
  update public.conversations c
     set staff_last_read_message_sequence = t.message_sequence,
         staff_last_read_at = t.created_at
    from target t
   where c.id = t.id and c.tenant_id = t.tenant_id;
  get diagnostics v_rows = row_count;
  raise notice 'R-127: % chats vuelven a mostrar lo que un mensaje automático escondió', v_rows;
end
$repair$;

notify pgrst, 'reload schema';

commit;
