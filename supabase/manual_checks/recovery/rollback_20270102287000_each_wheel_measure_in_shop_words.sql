-- Deshace 20270102287000_each_wheel_measure_in_shop_words.
begin;
do $words$
declare v_source text := pg_get_functiondef('public.fit_phrase_internal(text,jsonb,jsonb)'::regprocedure);
begin
  execute replace(v_source, $old$regexp_replace(p_key, '^(\{side\}|front|rear)(?=[A-Z])', '')$old$, $new$regexp_replace(p_key, '^(front|rear)(?=[A-Z])', '')$new$);
end $words$;
commit;
