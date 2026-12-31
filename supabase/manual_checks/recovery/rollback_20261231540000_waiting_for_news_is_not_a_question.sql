-- Vuelta atrás de 20261231540000: «espero sus novedades» vuelve a contar como pregunta. No toca datos.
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
  jsonb_build_array($a$from (select case when said.t ~ '\m(aun|todavia|sigo|seguimos|llevo|llevamos)\M' then said.t
                      -- «Dale, espero sus novedades»: el taller quedó de avisar y no hay nada que contestar (20261231540000).
                      else regexp_replace(said.t, '\m(espero|esperamos|(quedo|quedamos) (atent[oa]s?|a la espera))( (a|de|por))?( (sus|tus|las|los|alguna|mas))? (novedad(es)?|noticias?)\M', 'quedo atento', 'g') end as t
             from (select public.mail_fold_internal(coalesce(p_text, '')) as t) said) f$a$, $b$from (select public.mail_fold_internal(coalesce(p_text, '')) as t) f$b$)));

commit;
