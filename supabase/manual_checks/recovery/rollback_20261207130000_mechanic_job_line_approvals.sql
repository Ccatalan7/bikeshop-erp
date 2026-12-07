-- Vuelve atrás 20261207130000 (B3.1): la lectura por línea, «No aceptó» y
-- deshacerlo. Primero se saca la app que los llama (revertir el commit de
-- B3.1 y publicar); después se copia este archivo a una migración nueva y se
-- despliega con su --verify.
--
-- La tabla mechanic_job_declined_items y la regla del historial con
-- line_declined y line_restored se quedan: guardan lo que pasó (cada línea
-- que salió y con qué monto) y sin los comandos nadie las escribe. Si hay
-- líneas sin devolver, se ven con:
--   select job_id, product_name, total_price, declined_at
--   from public.mechanic_job_declined_items where restored_at is null;
-- y se devuelven antes con restore_mechanic_job_declined_line_v1, si
-- corresponde que vuelvan al trabajo.

drop function if exists public.restore_mechanic_job_declined_line_v1(uuid, text);
drop function if exists public.decline_mechanic_job_line_v1(uuid, text, text, text);
drop function if exists public.decline_mechanic_job_line_internal(uuid, text, text, text, uuid, text);
drop function if exists public.mechanic_job_line_approvals_v1(uuid);
