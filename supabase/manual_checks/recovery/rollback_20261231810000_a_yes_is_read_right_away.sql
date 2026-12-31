-- Vuelve a la espera de diez minutos para todos los chats.
begin;
set local lock_timeout = '3s';
create function pg_temp.patch_function(p_function regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare v_source text := pg_get_functiondef(p_function);
begin
  if position(p_old in v_source) = 0 then raise exception '%: no está: %', p_function, left(p_old, 60); end if;
  execute replace(v_source, p_old, p_new);
end;
$$;
drop trigger if exists work_wake_chat_moves on public.messages;
select pg_temp.patch_function('public.work_workers_internal()'::regprocedure, E'    \'chat_moves\',\n', '');
select pg_temp.patch_function('public.work_run_internal(text)'::regprocedure, $old$    when 'chat_moves' then
      return public.chat_moves_run_internal(clock_timestamp());
$old$, '');
select pg_temp.patch_function('public.work_next_due_internal(text,timestamptz)'::regprocedure, $old$    when 'chat_moves' then
      return public.chat_moves_next_due_internal(p_now);
$old$, '');
select pg_temp.patch_function('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure, $old$
            -- Un sí o un «ya está lista» mueven la tabla: se leen al minuto (20261231810000).
            or (last_message.last_at < clock_timestamp() - interval '1 minute'
                and public.chat_moves_a_job_internal(
                      binding.tenant_id, binding.conversation_id, binding.customer_id)))$old$, ')');
drop function public.chat_moves_next_due_internal(timestamptz);
drop function public.chat_moves_run_internal(timestamptz);
drop function public.chat_moves_pending_internal(timestamptz);
drop function public.chat_moves_a_job_internal(uuid, uuid, uuid);
delete from public.work_wakeups where worker = 'chat_moves';
commit;
