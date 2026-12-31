-- Vuelta atrás de 20261231480000_a_chat_is_answered_from_its_notice.sql.
--
-- Antes: subir la push-notification anterior, que no pone la clave en el aviso. Un aviso que ya está en un teléfono con sus botones
-- contesta «No se envió» y deja escrito lo que se quiso mandar. Los mensajes que salieron por aquí son mensajes como cualquiera: se quedan.
begin;
set local lock_timeout = '3s';
drop function if exists public.chat_notice_reply_v1(text, uuid, text);
drop function if exists public.chat_notice_read_v1(text);
drop function if exists public.chat_notice_use_internal(text, boolean);
drop function if exists public.chat_notice_key_v1(uuid, uuid, text);
drop table if exists public.chat_notice_keys;
commit;
