-- Vuelta atrás de 20261231180000. La app nueva sin estas lecturas no muestra marcas ni historia; lo demás sigue igual.
begin;
drop function if exists public.undo_change_v1(text);
drop function if exists public.change_marks_v1(text, text[], text[]);
drop function if exists public.change_history_v1(text, text, timestamptz, integer);
drop function if exists public.change_row_internal(uuid, text, jsonb, jsonb, boolean);
drop function if exists public.change_events_internal(uuid, text, text[]);
drop function if exists public.change_events_order_internal(uuid, uuid[]);
drop function if exists public.change_events_task_internal(uuid, uuid[]);
drop function if exists public.change_events_product_internal(uuid, uuid[]);
drop function if exists public.change_events_invoice_internal(uuid, uuid[]);
drop function if exists public.change_events_job_internal(uuid, uuid[]);
drop function if exists public.change_actor_shown_internal(jsonb, jsonb);
drop function if exists public.change_viewer_internal(uuid);
drop function if exists public.change_actor_read_internal(uuid, jsonb, uuid, timestamptz, boolean, uuid);
commit;
