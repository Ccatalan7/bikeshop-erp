-- Los datos que van por rueda llegan también como «{side}BrakeFluidType»: el nombre de taller no los reconocía y salía «Aceite Mineral».
begin;
set local lock_timeout = '4s';

do $words$
declare
  v_source text := pg_get_functiondef('public.fit_phrase_internal(text,jsonb,jsonb)'::regprocedure);
  v_old constant text := $old$regexp_replace(p_key, '^(front|rear)(?=[A-Z])', '')$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'La frase no es la esperada'; end if;
  execute replace(v_source, v_old, $new$regexp_replace(p_key, '^(\{side\}|front|rear)(?=[A-Z])', '')$new$);
end $words$;

commit;
