-- Un plural encuentra su singular en todas las búsquedas por palabras (2026-12-20).
--
-- El asistente no vio las luces: buscó «luces» cortando el plural, quedó «luc» y la ficha
-- dice «luz». Las búsquedas de catálogo del chat con clientes tenían el mismo defecto con
-- otra copia de la regla: «motores» encontraba 4 productos de 70 y «ejes» 26 de 72.
-- Había un dueño, el de la tienda (`catalog_search_alt_v1`). Ahora lo usan todas.
begin;

set local lock_timeout = '5s';

-- Tras c, p y t el singular termina en «e» («tope», «poste», «ajuste») o en «z»: cortar
-- «es» dejaba «top» y la tienda respondía Topeak. Una palabra de cuatro letras se acorta
-- sólo entre vocales y calza entera: «ejes» es «eje», «tres» no es «trek».
create or replace function public.catalog_search_alt_v1(p_token text)
 returns text
 language sql
 immutable parallel safe
as $function$
  select case
    when coalesce(p_token, '') !~ '^[a-z]{4,}$' then null
    else nullif(concat_ws('|',
      case when length(p_token) >= 5 and p_token ~ '[^aeioucpt]es$' then left(p_token, -2) end,
      case when p_token ~ 'ces$' then left(p_token, -3) || 'z' end,
      case when length(p_token) >= 5 and p_token ~ 's$' then left(p_token, -1) end,
      case when p_token ~ '^[aeiou][^aeiou][aeo]s$' then left(p_token, -1) || '\M' end,
      case
        when p_token ~ '^[a-z]{3,}(ad|id|er|an|ic|os|iv|in)[oa]s?$'
          or p_token ~ '^(negr|blanc|roj|amarill)[oa]s?$'
          then regexp_replace(p_token, '[oa]s?$', '') || '[oa]'
      end
    ), '')
  end
$function$;

-- La palabra que dijo alguien, como expresión para buscarla en un nombre ya sin tildes ni
-- mayúsculas. Calza tal como la dijo, también dentro de otra, y como palabra entera en su
-- singular, su género y su plural en «ces»: «topes» es «tope» y no «Topeak». Un código o
-- una medida («ds01s», «27.5») no tiene plural: sólo pierde la «s» del final.
create or replace function public.search_word_pattern_internal(p_word text)
 returns text
 language sql
 immutable parallel safe
 set search_path to 'pg_catalog', 'public'
as $function$
  select '(' || concat_ws('|',
    regexp_replace(case when length(p_word) > 4 and public.catalog_search_alt_v1(p_word) is null
                        then regexp_replace(p_word, 's$', '') else p_word end, '([^a-z0-9])', '\\\1', 'g'),
    '\m(' || public.catalog_search_alt_v1(p_word) || ')\M',
    case when p_word ~ '^[a-z]{2,}z$' then '\m' || left(p_word, -1) || 'ces\M' end
  ) || ')'
$function$;
comment on function public.search_word_pattern_internal(text) is
  'Expresión regular de una palabra ya sin tildes ni mayúsculas para buscarla en un nombre: calza también en singular, plural y género. Toda búsqueda por palabras la usa; no se corta el plural a mano.';
revoke all on function public.search_word_pattern_internal(text) from public, anon, authenticated, service_role;

do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.assistant_list_stock_needs_v1(text, text, integer)',
       $a$array_agg(distinct case when length(w) > 4 then regexp_replace(w, 'e?s$', '') else w end)$a$,
       $b$array_agg(distinct public.search_word_pattern_internal(w))$b$),
      ('public.assistant_list_stock_needs_v1(text, text, integer)',
       $a$where position(w in public.stock_need_fold_internal(concat_ws(' ', n.label, n.family, n.buy->>'supplier',
                      (select string_agg(p.name, ' ') from public.stock_need_products m
                         join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                        where m.tenant_id = v_tenant and m.need_key = n.need_key)))) = 0)$a$,
       $b$where public.stock_need_fold_internal(concat_ws(' ', n.label, n.family, n.buy->>'supplier',
                      (select string_agg(p.name, ' ') from public.stock_need_products m
                         join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                        where m.tenant_id = v_tenant and m.need_key = n.need_key))) !~ w)$b$),
      ('public.chat_after_hours_lookup(uuid, text, jsonb)',
       $a$array_agg(distinct case when length(word) > 4 then regexp_replace(word, 's$', '') else word end)$a$,
       $b$array_agg(distinct public.search_word_pattern_internal(word))$b$),
      ('public.chat_after_hours_lookup(uuid, text, jsonb)',
       $a$product.model, product.category_name))) like '%' || token || '%')$a$,
       $b$product.model, product.category_name))) ~ token)$b$),
      ('public.chat_review_lookup(uuid, text, jsonb)',
       $a$array_agg(distinct case when length(word) > 4
                              then regexp_replace(word, 's$', '')
                              else word end)$a$,
       $b$array_agg(distinct public.search_word_pattern_internal(word))$b$),
      ('public.chat_review_lookup(uuid, text, jsonb)',
       $a$product.model, product.category_name)))
                        like '%' || token || '%')$a$,
       $b$product.model, product.category_name))) ~ token)$b$),
      ('public.chat_review_named_line_internal(uuid, uuid, text, uuid[])',
       $a$select distinct case when length(word) > 4 then regexp_replace(word, 's$', '') else word end as token$a$,
       $b$select distinct public.search_word_pattern_internal(word) as token$b$),
      ('public.chat_review_named_line_internal(uuid, uuid, text, uuid[])',
       $a$public.unaccent(lower(item.product_name)) like '%' || words.token || '%'$a$,
       $b$public.unaccent(lower(item.product_name)) ~ words.token$b$),
      ('public.chat_review_task_done_reason_internal(public.chat_review_actions)',
       $a$array_agg(distinct case when length(word) > 4
                                then regexp_replace(word, 's$', '')
                                else word end)$a$,
       $b$array_agg(distinct public.search_word_pattern_internal(word))$b$),
      ('public.chat_review_task_done_reason_internal(public.chat_review_actions)',
       $a$where public.unaccent(lower(item.product_name))
                    like '%' || token || '%'$a$,
       $b$where public.unaccent(lower(item.product_name)) ~ token$b$),
      -- Aquí la palabra queda como se dijo y la regla se aplica donde se busca.
      ('public.agent_open_words_internal(text)',
       $a$select case when length(w) > 4 then regexp_replace(w, 's$', '') else w end as word$a$,
       $b$select w as word$b$),
      ('public.agent_open_evidence_internal(uuid, text)',
       $a$else '(^|[^a-z0-9])' || token end) >= greatest(1, ceil(cardinality(words.w) / 2.0))$a$,
       $b$else '(^|[^a-z0-9])' || public.search_word_pattern_internal(token) end) >= greatest(1, ceil(cardinality(words.w) / 2.0))$b$),
      ('public.agent_open_evidence_internal(uuid, text)',
       $a$where public.mail_fold_internal(coalesce(product.name, '')) ~ ('(^|[^a-z0-9])' || token))$a$,
       $b$where public.mail_fold_internal(coalesce(product.name, '')) ~ ('(^|[^a-z0-9])' || public.search_word_pattern_internal(token)))$b$),
      ('public.agent_open_purchases_internal(uuid, text, timestamptz)',
       $a$else '(^|[^a-z0-9])' || token end) as hits$a$,
       $b$else '(^|[^a-z0-9])' || public.search_word_pattern_internal(token) end) as hits$b$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    -- Aplicada de nuevo, no hay nada que cambiar.
    continue when position(v_change.becomes in v_def) > 0;
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

commit;
