-- Read-back of 20261204080000. All three fail before the migration (there
-- are no notes to read) and pass after. The third is what says the change
-- lost no document: its first half, every listed product with a current
-- document, already held before.
-- * the notes exist and are nobody's from outside, a product and a forgotten
--   document note themselves, the every-minute pass reads the notes and the
--   comparison of everything is the nightly one;
-- * on the live catalog, a minute with no notes goes zero times to the
--   products, the documents or the words (it read all of them every minute);
-- * on the live catalog, every listed product has its document, built from
--   the product as it is now, or is noted to be rebuilt.

select 1 / (case when
  to_regclass('public.catalog_search_documents_pending') is not null
  and (select c.relrowsecurity from pg_class c
        where c.oid = to_regclass('public.catalog_search_documents_pending'))
  and not has_table_privilege('anon', 'public.catalog_search_documents_pending', 'select')
  and not has_table_privilege('authenticated', 'public.catalog_search_documents_pending', 'select')
  and not has_table_privilege('authenticated', 'public.catalog_search_documents_pending', 'insert')
  and (select count(*) = 0 from pg_index i
        where i.indrelid = to_regclass('public.catalog_search_documents_pending')
          and i.indisunique and not i.indisprimary)
  and exists (select 1 from pg_trigger t
               where t.tgrelid = 'public.products'::regclass
                 and t.tgname = 'catalog_search_documents_note'
                 and t.tgenabled = 'O'
                 and t.tgtype & 1 = 1 and t.tgtype & 2 = 0
                 and t.tgtype & 4 = 4 and t.tgtype & 16 = 16)
  and exists (select 1 from pg_trigger t
               where t.tgrelid = 'public.catalog_search_documents'::regclass
                 and t.tgname = 'catalog_search_documents_note_forgotten'
                 and t.tgenabled = 'O'
                 and t.tgtype & 1 = 0 and t.tgtype & 8 = 8)
  and (select l.lanname = 'sql' and p.provolatile = 'i' and p.proconfig is null
              and not p.prosecdef and not p.proisstrict
         from pg_proc p join pg_language l on l.oid = p.prolang
        where p.oid = to_regprocedure('public.catalog_search_document_wanted_internal_v1(public.products)'))
  and (select count(*) = 6
          and bool_and(not has_function_privilege('anon', f.fn, 'EXECUTE'))
          and bool_and(not has_function_privilege('authenticated', f.fn, 'EXECUTE'))
         from (values
           ('public.catalog_search_document_wanted_internal_v1(public.products)'),
           ('public.catalog_search_documents_build_internal_v1(uuid, uuid[])'),
           ('public.catalog_search_documents_note_product_internal_v1()'),
           ('public.catalog_search_documents_note_forgotten_internal_v1()'),
           ('public.catalog_search_documents_refresh_v1(integer)'),
           ('public.catalog_search_documents_reconcile_v1(integer, interval)')
         ) f(fn)
        where to_regprocedure(f.fn) is not null)
  and (select position('catalog_search_documents_pending' in p.prosrc) > 0
          and position('left join public.catalog_search_documents' in p.prosrc) = 0
          and position('catalog_search_source_md5_v1' in p.prosrc) = 0
         from pg_proc p
        where p.oid = to_regprocedure('public.catalog_search_documents_refresh_v1(integer)'))
  and (select position('left join public.catalog_search_documents' in p.prosrc) > 0
          and position('catalog_search_source_md5_v1' in p.prosrc) > 0
         from pg_proc p
        where p.oid = to_regprocedure('public.catalog_search_documents_reconcile_v1(integer, interval)'))
  and (select count(*) = 1 from cron.job j
        where j.jobname = 'catalog_search_documents_refresh'
          and j.schedule = '* * * * *' and j.active
          and j.command ilike '%catalog_search_documents_refresh_v1()%')
  and (select count(*) = 1 from cron.job j
        where j.jobname = 'catalog_search_documents_reconcile'
          and j.schedule = '23 7 * * *' and j.active
          and j.command ilike '%catalog_search_documents_reconcile_v1(2000, interval ''1 hour'')%')
then 1 else 0 end) as cada_cosa_tiene_una_duena;

-- A minute with no notes, on the live catalog. The transaction's own counter
-- of visits to each table is taken right before and right after the pass:
-- each step reads the previous one, so they run in this order. With no notes
-- the pass writes nothing, which is why it can run in this read-only check;
-- if a product was noted this very minute there is nothing to measure and the
-- check says so instead of passing on nothing.
with notes as materialized (
  select count(*) as n from public.catalog_search_documents_pending
), before_pass as materialized (
  select n.n as notes,
         (select coalesce(sum(coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)), 0)
            from pg_stat_xact_all_tables t
           where t.schemaname = 'public'
             and t.relname in ('products', 'catalog_search_documents', 'catalog_search_words')
             and n.n is not null) as visits
    from notes n
), passed as materialized (
  select b.notes, b.visits as visits_before,
         case when b.notes = 0 then public.catalog_search_documents_refresh_v1() end as rebuilt
    from before_pass b
), after_pass as materialized (
  select p.notes, p.visits_before, p.rebuilt,
         (select coalesce(sum(coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)), 0)
            from pg_stat_xact_all_tables t
           where t.schemaname = 'public'
             and t.relname in ('products', 'catalog_search_documents', 'catalog_search_words')
             and (p.rebuilt is not null or p.notes > 0)) as visits_after
    from passed p
)
select 1 / coalesce((
  select case when
    a.notes = 0
    and a.rebuilt = 0
    and a.visits_after - a.visits_before = 0
  then 1 else 0 end
    from after_pass a
), 0) as un_minuto_sin_anotaciones_no_lee_el_catalogo;

-- Every listed product of the shop with the largest public catalog: its
-- document exists, is of the current version and was built from the product
-- as it is now, or the product is noted. Without such a shop the check fails
-- instead of passing on nothing.
with shop as materialized (
  select p.tenant_id
    from public.products p
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   group by p.tenant_id
   order by count(*) desc, p.tenant_id
   limit 1
), listed as (
  select count(*) as n,
         count(*) filter (
           where (d.product_id is null
                  or d.version <> 1
                  or d.source_md5 <> public.catalog_search_source_md5_v1(p))
             and not exists (
               select 1 from public.catalog_search_documents_pending q
                where q.tenant_id = p.tenant_id and q.product_id = p.id)
         ) as out_of_date_and_not_noted
    from shop s
    join public.products p on p.tenant_id = s.tenant_id
    left join public.catalog_search_documents d
      on d.tenant_id = p.tenant_id and d.product_id = p.id
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
)
select 1 / coalesce((
  select case when l.n > 0 and l.out_of_date_and_not_noted = 0 then 1 else 0 end
    from listed l
), 0) as cada_producto_listado_tiene_su_documento_o_esta_anotado;
