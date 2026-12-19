-- Vuelta atrás de 20261219044000_search_documents_never_keep_an_old_sheet.sql: los cinco cuerpos del 2026-12-18.
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.catalog_search_documents_forget_fact_internal_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op in ('UPDATE', 'DELETE') and old.subject_type = 'product' then
    delete from public.catalog_search_documents d
    where d.tenant_id = old.tenant_id and d.product_id = old.subject_id;
  end if;
  if tg_op in ('INSERT', 'UPDATE') and new.subject_type = 'product' then
    delete from public.catalog_search_documents d
    where d.tenant_id = new.tenant_id and d.product_id = new.subject_id;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_forget_fact_value_internal_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.catalog_search_documents d
  using public.spec_facts f
  where f.id in (
      case when tg_op in ('UPDATE', 'DELETE') then old.fact_id end,
      case when tg_op in ('INSERT', 'UPDATE') then new.fact_id end
    )
    and f.subject_type = 'product'
    and d.tenant_id = f.tenant_id
    and d.product_id = f.subject_id;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_forget_all_internal_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.catalog_search_documents;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_refresh_v1(p_limit integer DEFAULT 2000)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_limit integer := greatest(coalesce(p_limit, 2000), 1);
  v_tenant uuid;
  v_noted uuid[];
  v_ids uuid[];
  v_total integer := 0;
begin
  if not exists (select 1 from public.catalog_search_documents_pending) then
    return 0;
  end if;

  for v_tenant, v_noted in
    with taken as (
      delete from public.catalog_search_documents_pending pending
      returning pending.tenant_id, pending.product_id
    )
    select taken.tenant_id, array_agg(distinct taken.product_id)
      from taken
     group by taken.tenant_id
  loop
    select coalesce(array_agg(p.id order by p.id), '{}'::uuid[])
      into v_ids
      from public.products p
     where p.tenant_id = v_tenant
       and p.id = any (v_noted)
       and public.catalog_search_document_wanted_internal_v1(p);
    continue when cardinality(v_ids) = 0;
    if cardinality(v_ids) > v_limit then
      insert into public.catalog_search_documents_pending (tenant_id, product_id)
      select v_tenant, later.product_id
        from unnest(v_ids[v_limit + 1:]) as later(product_id);
      v_ids := v_ids[1:v_limit];
    end if;
    v_total := v_total + public.catalog_search_documents_build_internal_v1(v_tenant, v_ids);
    -- The store's facets of the same products, in the same transaction
    -- (20261209203700).
    perform public.catalog_public_facets_store_internal_v1(v_tenant, v_ids);
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_reconcile_v1(p_limit integer DEFAULT 2000, p_max_age interval DEFAULT '1 day'::interval)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant uuid;
  v_ids uuid[];
  v_total integer := 0;
begin
  for v_tenant, v_ids in
    select p.tenant_id,
      (array_agg(p.id order by p.id))[1:greatest(coalesce(p_limit, 2000), 1)]
    from public.products p
    left join public.catalog_search_documents d
      on d.tenant_id = p.tenant_id
     and d.product_id = p.id
    where public.catalog_search_document_wanted_internal_v1(p)
      and (
        d.product_id is null
        or d.version <> 1
        or d.source_md5 <> public.catalog_search_source_md5_v1(p)
        or d.built_at < now() - coalesce(p_max_age, interval '1 day')
      )
    group by p.tenant_id
  loop
    v_total := v_total + public.catalog_search_documents_build_internal_v1(v_tenant, v_ids);
    perform public.catalog_public_facets_store_internal_v1(v_tenant, v_ids);
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  for v_tenant in
    select distinct d.tenant_id
    from public.catalog_search_documents d
    where not exists (
      select 1 from public.catalog_search_words w where w.tenant_id = d.tenant_id
    )
  loop
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$function$;

drop function if exists public.catalog_search_documents_note_missing_internal_v1(uuid, uuid);

commit;
