-- Volver atrás de 20261207110000_conversation_jobs_read.sql (B2.1).
-- La función es nueva: no reemplazó ninguna definición de producción. Antes
-- de quitarla, la app tiene que dejar de llamarla (B2.2 la usa para la franja
-- del chat); si una versión publicada la llama, la franja queda vacía y el
-- chat sigue funcionando igual que antes.
drop function if exists public.conversation_jobs_v1(uuid);
