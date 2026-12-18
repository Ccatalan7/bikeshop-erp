-- Read-back for 20261218203000_the_search_forgives_a_typo.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.

-- The wrapper keeps the public signature; the inner pieces are not callable
-- from a session.
select 1 / (count(*) = 1)::integer as wrapper_is_a_guarded_definer
from pg_proc
where oid = 'public.global_search_v1(uuid,text,integer,text[])'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and prosrc like '%global_search_records_v1%'
  and prosrc like '%global_search_correct_v1%';

select 1 / (count(*) = 1)::integer as records_keep_the_permission_checks
from pg_proc
where oid = 'public.global_search_records_v1(uuid,text,integer,text[])'::regprocedure
  and prosecdef
  and not has_function_privilege('authenticated', oid, 'execute')
  and prosrc like '%can_manage_tenant_accounting%'
  and prosrc like '%messaging_can_access_conversation%';

select 1 / (count(*) = 2)::integer as helpers_are_not_callable_from_a_session
from pg_proc
where oid in (
    'public.global_search_words_v1(uuid,boolean,boolean)'::regprocedure,
    'public.global_search_correct_v1(uuid,jsonb,boolean,boolean)'::regprocedure)
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');

-- Two neighbours swapped count as one edit, as in the client.
select 1 / (
  public.global_search_typo_distance_v1('ejmeplo', 'ejemplo', 1) = 1
  and public.global_search_typo_distance_v1('ejemplo', 'ejemplo', 1) = 0
  and public.global_search_typo_distance_v1('zzzzzzz', 'ejemplo', 1) = 2
)::integer as distance_counts_a_swap_as_one;

-- Read as an active administrator of the shop, as the app does.
select set_config(
         'request.jwt.claims',
         json_build_object('sub', profile.user_id, 'role', 'authenticated')::text,
         false)
from public.user_profiles profile
where profile.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
  and profile.role = 'admin'
  and profile.is_active
order by profile.created_at
limit 1;

-- A supplier name word, with its 4th and 5th letters swapped, finds that
-- supplier again and says what it searched. The word is the most used one
-- whose swap is unambiguous: no shop word contains the swap or sits one edit
-- from it.
with words as materialized (
  select w.word, w.uses
    from public.global_search_words_v1('5443b130-cc28-45af-a420-cd500b288890', true, true) w
), named as (
  select w.word, w.uses,
         left(w.word, 3) || substr(w.word, 5, 1) || substr(w.word, 4, 1)
           || substr(w.word, 6) as typed
    from words w
   where length(w.word) between 6 and 7
     and substr(w.word, 4, 1) <> substr(w.word, 5, 1)
     and exists (
       select 1 from public.suppliers s
        where s.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
          and public.global_search_fold(s.name) ~ ('\m' || w.word || '\M'))
   order by w.uses desc, w.word
   limit 20
), typo as (
  select n.word, n.typed
    from named n
   where not exists (select 1 from words o where strpos(o.word, n.typed) > 0)
     and not exists (
       select 1 from words o
        where o.word <> n.word
          and public.levenshtein_less_equal(n.typed, o.word, 2) <= 2
          and public.global_search_typo_distance_v1(n.typed, o.word, 1) <= 1)
   order by n.uses desc, n.word
   limit 1
)
select 1 / (count(*) = 1)::integer as a_swapped_name_is_found
from typo,
     lateral (select public.global_search_v1(
       '5443b130-cc28-45af-a420-cd500b288890', typo.typed, 8, null) as answer) found
where found.answer->>'corrected' = typo.word
  and found.answer->'kinds' ? 'supplier';

-- An exact search is answered as before, without a correction.
select 1 / (count(*) = 1)::integer as exact_search_is_untouched
from (
  select public.global_search_v1(
           '5443b130-cc28-45af-a420-cd500b288890', s.name, 8, null) as answer
    from public.suppliers s
   where s.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
     and s.is_active is not false
   order by s.updated_at desc nulls last, s.id
   limit 1
) exact
where exact.answer->'kinds' ? 'supplier'
  and not exact.answer ? 'corrected';
