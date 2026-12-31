-- «Dale, espero sus novedades» no es una pregunta.
--
-- El taller le dijo al cliente «le aviso» y él contestó que espera. «Hoy» lo ponía primero como un mensaje por contestar, porque «novedades» es
-- palabra de pregunta («¿hay novedades?»). Desde 20261231460000 una pregunta sigue en la lista aunque Claude ya la haya leído, así que además no
-- se iba. Lo encontró the_table_follows_the_chat.sql en la vuelta nocturna del 2026-12-31. En 180 días hubo un mensaje así.
--
-- Ahora pesa como cualquier «quedo atento». «Todavía espero novedades» y «sigo esperando» son reclamos: siguen pidiendo respuesta, igual que
-- cualquier frase que además traiga una pregunta.
--
-- No escribe datos ni manda mensajes. Prueba: supabase/tests/reading_a_chat_does_not_answer_it.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231540000_waiting_for_news_is_not_a_question.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.agent_today_asks_internal(text)', jsonb_build_array(
  jsonb_build_array($a$from (select public.mail_fold_internal(coalesce(p_text, '')) as t) f$a$, $b$from (select case when said.t ~ '\m(aun|todavia|sigo|seguimos|llevo|llevamos)\M' then said.t
                      -- «Dale, espero sus novedades»: el taller quedó de avisar y no hay nada que contestar (20261231540000).
                      else regexp_replace(said.t, '\m(espero|esperamos|(quedo|quedamos) (atent[oa]s?|a la espera))( (a|de|por))?( (sus|tus|las|los|alguna|mas))? (novedad(es)?|noticias?)\M', 'quedo atento', 'g') end as t
             from (select public.mail_fold_internal(coalesce(p_text, '')) as t) said) f$b$)));

commit;
