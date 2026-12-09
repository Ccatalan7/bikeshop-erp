-- Read-back for 20261209203700_public_facets_kept_with_search_documents.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.

-- Cada documento del buscador guarda las facetas de su producto.
select 1 / count(*)::integer as documents_keep_facets
from information_schema.columns
where table_schema = 'public'
  and table_name = 'catalog_search_documents'
  and column_name = 'facet_values'
  and data_type = 'jsonb';

-- Las dos funciones nuevas son internas: sólo las llaman las lecturas de la
-- tienda y las pasadas del buscador.
select 1 / (count(*) = 2)::integer as kept_facets_are_internal
from pg_proc
where oid in (
    'public.spec_public_facet_values_stored_internal_v1(uuid,uuid[])'::regprocedure,
    'public.catalog_public_facets_store_internal_v1(uuid,uuid[])'::regprocedure
  )
  and prosecdef
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('service_role', oid, 'execute');

-- Las cuatro lecturas de la tienda leen lo guardado.
select 1 / (count(*) = 4)::integer as store_reads_kept_facets
from pg_proc
where oid in (
    'public.spec_public_facet_values_internal_v1(uuid)'::regprocedure,
    'public.get_public_related_fit_v1(uuid,uuid,uuid[])'::regprocedure,
    'public.get_public_product_facets_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,boolean,boolean)'::regprocedure,
    'public.get_public_related_v2(uuid,uuid,integer)'::regprocedure
  )
  and pg_get_functiondef(oid) like '%spec_public_facet_values_stored_internal_v1(%';

-- Las pasadas de cada minuto y de cada noche guardan las facetas al armar
-- cada documento.
select 1 / (count(*) = 2)::integer as passes_keep_facets
from pg_proc
where oid in (
    'public.catalog_search_documents_refresh_v1(integer)'::regprocedure,
    'public.catalog_search_documents_reconcile_v1(integer,interval)'::regprocedure
  )
  and pg_get_functiondef(oid) like '%catalog_public_facets_store_internal_v1(v_tenant, v_ids)%';

-- Ningún documento de lo que la tienda muestra quedó sin facetas.
select 1 / (count(*) = 0)::integer as no_store_document_without_facets
from public.catalog_search_documents d
join public.products p
  on p.tenant_id = d.tenant_id
 and p.id = d.product_id
where p.is_active = true
  and coalesce(p.is_published, false) = true
  and coalesce(p.show_on_website, false) = true
  and d.facet_values is null;

-- Lo guardado es lo que da calcular, salvo lo que una escritura acaba de
-- anotar como viejo y la pasada del minuto todavía no rearma.
with visible as (
  select d.tenant_id, d.product_id
    from public.catalog_search_documents d
    join public.products p
      on p.tenant_id = d.tenant_id
     and p.id = d.product_id
   where p.is_active = true
     and coalesce(p.is_published, false) = true
     and coalesce(p.show_on_website, false) = true
     and not exists (
       select 1
         from public.catalog_search_documents_pending pending
        where pending.tenant_id = d.tenant_id
          and pending.product_id = d.product_id
     )
), by_tenant as (
  select tenant_id, array_agg(product_id order by product_id) as ids
    from visible
   group by tenant_id
)
select 1 / (count(*) = 0)::integer as kept_equals_computed
from by_tenant t
where (
    select md5(coalesce(string_agg(
             concat_ws(chr(31), d.product_id, f.spec_key, f.spec_label,
                       f.data_type, coalesce(f.unit, '-'), f.value_text),
             chr(30) order by d.product_id, f.spec_key, f.value_text,
             f.spec_label, f.data_type, f.unit), ''))
      from public.catalog_search_documents d
      cross join lateral jsonb_to_recordset(d.facet_values)
        as f(spec_key text, spec_label text, data_type text, unit text, value_text text)
     where d.tenant_id = t.tenant_id
       and d.product_id = any (t.ids)
  ) is distinct from (
    select md5(coalesce(string_agg(
             concat_ws(chr(31), c.product_id, c.spec_key, c.spec_label,
                       c.data_type, coalesce(c.unit, '-'), c.value_text),
             chr(30) order by c.product_id, c.spec_key, c.value_text,
             c.spec_label, c.data_type, c.unit), ''))
      from public.spec_public_facet_values_compute_internal_v1(t.tenant_id, t.ids) c
  );

-- La tienda lee lo mismo que antes: el lector responde lo que da calcular
-- para todo lo que muestra, anotado como viejo o no.
with by_tenant as (
  select d.tenant_id, array_agg(d.product_id order by d.product_id) as ids
    from public.catalog_search_documents d
    join public.products p
      on p.tenant_id = d.tenant_id
     and p.id = d.product_id
   where p.is_active = true
     and coalesce(p.is_published, false) = true
     and coalesce(p.show_on_website, false) = true
   group by d.tenant_id
)
select 1 / (count(*) = 0)::integer as reader_answers_like_computing
from by_tenant t
where (
    select md5(coalesce(string_agg(
             concat_ws(chr(31), r.product_id, r.spec_key, r.spec_label,
                       r.data_type, coalesce(r.unit, '-'), r.value_text),
             chr(30) order by r.product_id, r.spec_key, r.value_text,
             r.spec_label, r.data_type, r.unit), ''))
      from public.spec_public_facet_values_stored_internal_v1(t.tenant_id, t.ids) r
  ) is distinct from (
    select md5(coalesce(string_agg(
             concat_ws(chr(31), c.product_id, c.spec_key, c.spec_label,
                       c.data_type, coalesce(c.unit, '-'), c.value_text),
             chr(30) order by c.product_id, c.spec_key, c.value_text,
             c.spec_label, c.data_type, c.unit), ''))
      from public.spec_public_facet_values_compute_internal_v1(t.tenant_id, t.ids) c
  );
