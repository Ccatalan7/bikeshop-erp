-- Vuelta atrás de 20261231161000: se deja de firmar. Las firmas ya escritas quedan (la columna no se saca).
-- Si ya están 20261231170000 o 20261231180000, van antes sus propias vueltas atrás.
begin;
set local lock_timeout = '3s';
do $$
declare v_table text;
begin
  for v_table in select c.relname from pg_trigger t join pg_class c on c.oid = t.tgrelid
                  where t.tgname = 'zz_sign_change' and not t.tgisinternal
  loop
    execute format('drop trigger zz_sign_change on public.%I', v_table);
  end loop;
end $$;
do $$
declare
  v_source text := pg_get_functiondef('public.mark_whatsapp_conversation_quote_sent(uuid,uuid,uuid,text,jsonb)'::regprocedure);
  v_new text;
begin
  v_new := replace(v_source, '  perform public.change_sign_internal(''person'', ''app'', p_message_id::text,
    (select message.sender_id from public.messages message where message.id = p_message_id));
', '');
  if position('change_sign_internal' in v_new) > 0 then raise exception 'no calza'; end if;
  execute v_new;
end $$;
drop function if exists public.sign_change();
commit;
-- change_actor_internal, change_door_internal y change_sign_internal quedan: otras funciones pueden llamarlas.
