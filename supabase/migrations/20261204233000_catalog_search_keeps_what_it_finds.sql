-- 20261204233000: the correction leaves alone a word the search finds as it
-- is typed, and parts two store words typed together.
--
-- 2026-12-04, the owner on vinabike.cl: «rock shox» answered «No encontramos
-- «lock shoe»», and «rock-shox» and «rock shox lyrik» the same. The store
-- writes the brand together (RockShox), so «rock» and «shox» alone are not
-- words of the store (catalog_search_words). The correction took each for a
-- typo and changed it to the most listed word one letter away: «lock» and
-- «shoe», which no product has together. The search itself would have found
-- the 24 RockShox products: a word matches where a word of the product starts
-- with it or, from four letters, ends with it (catalog_search_has_word_v1),
-- and «rockshox» starts with «rock» and ends with «shox». The correction
-- judged a word by a stricter rule than the one the search finds it by: the
-- same as a store word, or, only the last one, its start.
--
-- What changes, in catalog_search_correct_v1:
--   1. A word is a typo only when the search would not find it: no store
--      word starts with it, none ends with it (alone or with a plural «s» or
--      «es»), and none starts with its singular (catalog_search_alt_v1), the
--      rules of catalog_search_has_word_v1. «rock shox» stays «rock shox»,
--      «weinman» finds Weinmann.
--   2. A typo that is two store words typed together is parted: the first
--      part is a store word, the second starts one, three letters or more
--      each, and the most listed pair wins. «royalbaby» is «royal baby»,
--      «radicalmountain» «radical mountain», «frenodisco» «freno disco».
--   3. Otherwise the correction is the one before: the same sound, then one
--      letter (two from eight letters), never to a word under four letters.
--
-- Rehearsed read-only against production's 1.898 store words with 74
-- customer searches: only «rock shox», «rock-shox», «rock shox lyrik»,
-- «royalbaby», «radicalmountain», «pedalesmtb» and «frenodisco» changed;
-- «kasco» is still «casco», «pastiyas» «pastillas», «maxis» «maxxis».

create or replace function public.catalog_search_correct_v1(p_tenant_id uuid, p_term text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $function$
  with t as (
    select w.token, w.n, w.n = max(w.n) over () as is_last,
      public.catalog_search_phonetic_v1(w.token) as sound
    from regexp_split_to_table(coalesce(p_term, ''), ' ') with ordinality as w(token, n)
    where w.token <> ''
  ), typo as (
    -- A word the search would not find as it is typed.
    select t.*
    from t
    where t.token ~ '^[a-z]{4,}$'
      and t.token <> all (array[
        'para', 'unos', 'unas', 'servicio', 'servicios', 'mantencion',
        'mantenciones', 'reparacion', 'reparaciones', 'reparar', 'ajuste',
        'ajustes', 'instalacion', 'instalaciones', 'limpieza', 'lavado',
        'engrase', 'sangrado', 'sangrar', 'purga', 'purgado', 'purgar',
        'centrado', 'enrayado', 'diagnostico', 'revision', 'taller',
        'arreglo', 'arreglos', 'arreglar', 'armado', 'armar', 'regulacion'
      ])
      and not exists (
        select 1 from public.catalog_search_words k
        where k.tenant_id = p_tenant_id
          and (
            k.word like t.token || '%'
            or k.word like '%' || t.token
            or k.word like '%' || t.token || 's'
            or k.word like '%' || t.token || 'es'
            or k.word ~ ('^(' || public.catalog_search_alt_v1(t.token) || ')')
          )
      )
  )
  select coalesce(string_agg(coalesce(apart.words, fix.word, t.token), ' ' order by t.n), '')
  from t
  left join typo on typo.n = t.n
  -- Two store words typed together: «royalbaby».
  left join lateral (
    select left(typo.token, cut.at) || ' ' || substr(typo.token, cut.at + 1) as words
    from generate_series(3, length(typo.token) - 3) as cut(at)
    join public.catalog_search_words head
      on head.tenant_id = p_tenant_id
     and head.word = left(typo.token, cut.at)
    cross join lateral (
      select max(tail.docs) as docs
      from public.catalog_search_words tail
      where tail.tenant_id = p_tenant_id
        and tail.word like substr(typo.token, cut.at + 1) || '%'
    ) tail
    where tail.docs is not null
    order by least(head.docs, tail.docs) desc, cut.at
    limit 1
  ) apart on typo.n is not null
  left join lateral (
    select d.word
    from public.catalog_search_words d
    where d.tenant_id = p_tenant_id
      -- Never to a short word: «cono» became «con» (20261028040000).
      and length(d.word) >= 4
      and d.word <> all (array['para', 'unos', 'unas'])
      and (
        d.phonetic = typo.sound
        or (typo.is_last and d.phonetic like typo.sound || '%')
        or levenshtein(d.word, typo.token) <= case when length(typo.token) >= 8 then 2 else 1 end
        or (
          typo.is_last
          and length(d.word) > length(typo.token)
          and levenshtein(left(d.word, length(typo.token)), typo.token) <= 1
        )
      )
    order by
      (d.phonetic = typo.sound) desc,
      least(
        levenshtein(d.word, typo.token),
        case when typo.is_last then levenshtein(left(d.word, length(typo.token)), typo.token) + 1 else 99 end
      ),
      d.docs desc,
      length(d.word),
      d.word
    limit 1
  ) fix on typo.n is not null and apart.words is null
$function$;

revoke all on function public.catalog_search_correct_v1(uuid, text) from public, anon, authenticated;
