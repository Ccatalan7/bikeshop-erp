-- Read-back for 20261205030000_customer_never_sees_suppliers.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.
select 1 / count(*)::integer as suppliers_say_when_their_name_is_a_brand
from information_schema.columns
where table_schema = 'public'
  and table_name = 'suppliers'
  and column_name = 'is_also_brand'
  and is_nullable = 'NO'
  and column_default = 'false';

select 1 / count(*)::integer as products_are_cleaned_when_saved
from pg_trigger t
where t.tgname = 'trg_products_keep_suppliers_private'
  and t.tgrelid = 'public.products'::regclass
  and not t.tgisinternal
  and t.tgfoid = 'private.keep_suppliers_private_v1()'::regprocedure;

select 1 / count(*)::integer as suppliers_reclean_what_names_them
from pg_trigger t
where t.tgname = 'trg_suppliers_keep_names_private'
  and t.tgrelid = 'public.suppliers'::regclass
  and not t.tgisinternal
  and t.tgfoid = 'private.reclean_products_for_suppliers_v1()'::regprocedure
  -- name, aliases and is_also_brand: the three that change the words.
  and cardinality(t.tgattr::int2[]) = 3;

-- Nobody outside the database can ask which suppliers are hidden.
select 1 / count(*)::integer as the_words_stay_inside
from pg_proc p
where p.oid = 'private.supplier_words_v1(uuid,uuid)'::regprocedure
  and p.prosecdef
  and not has_function_privilege('anon', p.oid, 'execute')
  and not has_function_privilege('authenticated', p.oid, 'execute')
  and not has_table_privilege('anon', 'private.products_supplier_text_archive_20261205', 'select')
  and not has_table_privilege('authenticated', 'private.products_supplier_text_archive_20261205', 'select');

-- The store has suppliers with products: the words exist, and a text without
-- them comes back untouched.
select 1 / count(*)::integer as the_rule_has_words
from (
  select private.supplier_words_v1('5443b130-cc28-45af-a420-cd500b288890'::uuid) as rx
) w
-- (`like` would read the backslashes as escapes: compare the ends instead.)
where left(w.rx, 3) = '\m(' and right(w.rx, 3) = ')\M'
  and private.without_supplier_words_v1('CADENA  8 VEL.  KMC  C/U', w.rx)
        = 'CADENA  8 VEL.  KMC  C/U';

-- What the products said before is kept, for every product the rule touches.
select 1 / count(*)::integer as the_archive_holds_what_will_change
from private.products_supplier_text_archive_20261205
where tenant_id = '5443b130-cc28-45af-a420-cd500b288890';

-- The cleanup is a function the deploy calls once the suppliers that are
-- also brands are marked; only the database runs it.
select 1 / count(*)::integer as the_cleanup_stays_inside
from pg_proc p
where p.oid = 'private.clean_supplier_words_v1(uuid)'::regprocedure
  and p.prosecdef
  and not has_function_privilege('authenticated', p.oid, 'execute')
  and not has_function_privilege('anon', p.oid, 'execute');

-- The switch of the supplier's profile: the app moves it and reads it with
-- the rest of the profile; a visitor does neither.
select 1 / count(*)::integer as the_switch_is_a_narrow_command
from pg_proc p
where p.oid = 'public.update_supplier_is_also_brand(uuid,uuid,boolean)'::regprocedure
  and p.prosecdef
  and has_function_privilege('authenticated', p.oid, 'execute')
  and not has_function_privilege('anon', p.oid, 'execute')
  and has_column_privilege('authenticated', 'public.suppliers', 'is_also_brand', 'select');

select 1 / count(*)::integer as the_profile_reads_the_switch
from pg_class c
join pg_attribute a on a.attrelid = c.oid
where c.oid = 'public.supplier_profile_read_model'::regclass
  and a.attname = 'is_also_brand'
  and not a.attisdropped
  and c.reloptions @> array['security_invoker=true'];
