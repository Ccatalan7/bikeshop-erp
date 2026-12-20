-- Una sola regla de plurales, y las búsquedas por palabras la usan (20261220122000).
select 1 / (case when not exists (
  select from (values ('luces', 'luz trasera usb', true), ('motores', 'motor integrado', true), ('ejes', 'eje trasero', true),
                      ('pedales', 'pedal mtb', true), ('pedales', 'pedalier bsa', false), ('topes', 'bolso topeak', false),
                      ('tres', 'trek marlin', false), ('luz', 'juego de luces', true), ('27.5', 'camara 27x5', false)) v(word, name, found)
   where (v.name ~ public.search_word_pattern_internal(v.word)) is distinct from v.found) then 1 else 0 end) as la_regla;
select 1 / (case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
    and p.proname in ('assistant_list_stock_needs_v1', 'chat_after_hours_lookup', 'chat_review_lookup', 'chat_review_named_line_internal',
                      'chat_review_task_done_reason_internal', 'agent_open_evidence_internal', 'agent_open_purchases_internal')
    and position('search_word_pattern_internal' in p.prosrc) > 0 and position('e?s$' in p.prosrc) = 0 and position($q$, 's$', '')$q$ in p.prosrc) = 0) = 7
  then 1 else 0 end) as todas_la_usan;
select 1 / (case when not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, 'public.search_word_pattern_internal(text)', 'execute')) then 1 else 0 end) as es_interna;
