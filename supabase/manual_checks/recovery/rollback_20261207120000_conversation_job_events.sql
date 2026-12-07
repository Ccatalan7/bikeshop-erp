-- Volver atrás de 20261207120000_conversation_job_events.sql (B2.3).
-- La función es nueva: no reemplazó ninguna definición de producción. Si una
-- versión publicada la llama y no está, el chat no muestra las líneas del
-- trabajo y sigue igual; la franja usa otra lectura.
drop function if exists public.conversation_job_events_v1(uuid, timestamptz);
