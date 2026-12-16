-- Vuelta atrás de «Hoy» (20261216150000). Primero se vuelve a publicar la
-- función `chat-review` anterior (la nueva llama a `save_chat_review_visits` y,
-- sin ella, sólo deja de guardar visitas) y una app sin la pestaña «Hoy».
--
-- Las tablas guardan lo que hicieron las personas: se borran sólo si nadie
-- alcanzó a usarlas. Con datos, se quedan; las funciones se van igual.
begin;
drop function if exists public.agent_today_v1();
drop function if exists public.agent_today_mark_v1(text, text, text, timestamptz, text);
drop function if exists public.agent_today_list_internal(uuid, uuid, timestamptz);
drop function if exists public.agent_today_tasks_internal(uuid, uuid, timestamptz);
drop function if exists public.agent_today_orders_internal(uuid, uuid, timestamptz);
drop function if exists public.agent_today_work_internal(uuid, uuid, timestamptz);
drop function if exists public.agent_today_chats_internal(uuid, timestamptz);
drop function if exists public.agent_today_rhythm_internal(uuid, timestamptz);
drop function if exists public.agent_today_owner_internal(uuid);
drop function if exists public.agent_today_title_internal(text, jsonb);
drop function if exists public.agent_today_is_question_internal(text);
drop function if exists public.save_chat_review_visits(uuid, jsonb);
do $$
declare
  v_table text;
  v_used boolean;
begin
  foreach v_table in array array['agent_today_marks', 'agent_today_items', 'customer_visits'] loop
    if to_regclass('public.' || v_table) is null then continue; end if;
    execute format('select exists (select 1 from public.%I)', v_table) into v_used;
    if v_used then
      raise notice 'public.% tiene datos: se conserva', v_table;
    else
      execute format('drop table public.%I', v_table);
    end if;
  end loop;
end;
$$;
delete from public.company_settings where key = 'agent_today_owner';
commit;
