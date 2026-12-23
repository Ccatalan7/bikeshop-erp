-- Cuánto esperó el cliente (2026-12-23, R-185): la lista de respuestas con el taller abierto dice desde cuándo
-- esperaba, y el mensaje que salga guarda que fue de día.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  overview text := pg_get_functiondef('public.chat_after_hours_overview_internal(uuid,boolean)'::regprocedure);
  finish text := pg_get_functiondef('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)'::regprocedure);
  open_at constant text := $a$                   'while_open', case when reply.while_open then true end,$a$;
  meta_at constant text := $a$          'after_hours_reply_id', v_reply.id)));$a$;
begin
  if strpos(overview, 'waiting_since') = 0 then
    if cardinality(string_to_array(overview, open_at)) <> 2 then raise exception 'Revisar chat_after_hours_overview_internal'; end if;
    execute replace(overview, open_at, open_at || $b$
                   'waiting_since', case when reply.while_open then reply.closed_from end,$b$);
  end if;
  if strpos(finish, 'while_open'', v_reply') = 0 then
    if cardinality(string_to_array(finish, meta_at)) <> 2 then raise exception 'Revisar chat_after_hours_finish_internal'; end if;
    execute replace(finish, meta_at, $b$          'after_hours_reply_id', v_reply.id, 'while_open', v_reply.while_open)));$b$);
  end if;
end
$patch$;

commit;
