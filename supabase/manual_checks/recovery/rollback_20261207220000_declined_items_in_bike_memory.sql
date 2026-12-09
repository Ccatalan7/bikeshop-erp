-- Vuelta atrás de 20261207220000 (B6.4): quita el disparador y su función.
-- Las observaciones ya escritas («No aceptó: …», fuente `job_declined_item`)
-- se quedan: dicen algo que pasó. Para sacarlas también:
--   delete from public.bike_observations where source = 'job_declined_item';
drop trigger if exists zz_mechanic_job_declined_items_bike_memory on public.mechanic_job_declined_items;
drop function if exists public.mechanic_job_declined_items_bike_memory();
