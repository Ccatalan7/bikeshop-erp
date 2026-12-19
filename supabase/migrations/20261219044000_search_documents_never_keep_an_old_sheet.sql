-- R-132 · Un documento del buscador no se queda con la ficha de antes (2026-12-19).
--
-- El documento de cada producto (lo que leen el buscador, los filtros y los relacionados de la
-- tienda) se borra cuando cambia su ficha técnica, y la pasada de cada minuto lo rearma. Había
-- dos carreras, vistas por GPT al revisar R-132, que dejaban lo viejo hasta la noche:
--
-- 1. **Cambiar la ficha mientras se arma un documento que no existía.** El borrado no encuentra
--    fila, así que nadie lo anota, y la pasada guarda lo que leyó antes del cambio. Pasa al
--    guardar dos veces seguidas la misma ficha. Ahora un cambio sin documento que borrar se
--    anota igual, y la lectura lo trata como viejo hasta que se rearma. Lo mismo cuando cambia
--    una definición, que borra todos los documentos.
-- 2. **Dos constructores a la vez.** La pasada nocturna tarda segundos: podía leer una ficha,
--    dejar que la de cada minuto escribiera la nueva y escribirle la vieja encima. Ahora toman
--    el mismo candado antes de leer; la de cada minuto no espera, deja su nota para la próxima.
--
-- Prueba: `supabase/tests/search_documents_never_keep_an_old_sheet.sql`, con dos sesiones.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219044000_search_documents_never_keep_an_old_sheet.sql

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.catalog_search_documents_forget_fact_internal_v1()', '44a1718c002fe8244c5432c3ec8a29db'),
      ('public.catalog_search_documents_forget_fact_value_internal_v1()', '8b0ae45d14293770400b6fcd05561beb'),
      ('public.catalog_search_documents_forget_all_internal_v1()', '74281d08d734a9f932134e662fab270d'),
      ('public.catalog_search_documents_refresh_v1(integer)', '931e07e5ce31c83b7fafa6d99d44033a'),
      ('public.catalog_search_documents_reconcile_v1(integer,interval)', 'a597b8ba0e30f16a9e943f628daf9af6')
    ) expected(fn, body)
   where (select md5(p.prosrc) from pg_proc p where p.oid = expected.fn::regprocedure)
         is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_note_missing_internal_v1(p_tenant_id uuid, p_product_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- A product of the store whose sheet changed and has no document to forget:
  -- maybe one is being built right now from the sheet as it was. Once per
  -- transaction: a sheet is saved fact by fact.
  insert into public.catalog_search_documents_pending (tenant_id, product_id)
  select p.tenant_id, p.id
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id = p_product_id
     and public.catalog_search_document_wanted_internal_v1(p)
     and not exists (
       select 1
         from public.catalog_search_documents_pending noted
        where noted.tenant_id = p_tenant_id
          and noted.product_id = p_product_id
          and noted.xmin = pg_current_xact_id()::xid
     );
$function$;

revoke all on function public.catalog_search_documents_note_missing_internal_v1(uuid, uuid) from public, anon, authenticated, service_role;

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
    if not found then
      perform public.catalog_search_documents_note_missing_internal_v1(old.tenant_id, old.subject_id);
    end if;
  end if;
  if tg_op in ('INSERT', 'UPDATE') and new.subject_type = 'product' then
    delete from public.catalog_search_documents d
    where d.tenant_id = new.tenant_id and d.product_id = new.subject_id;
    if not found then
      perform public.catalog_search_documents_note_missing_internal_v1(new.tenant_id, new.subject_id);
    end if;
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
  if not found then
    perform public.catalog_search_documents_note_missing_internal_v1(f.tenant_id, f.subject_id)
      from public.spec_facts f
     where f.id in (
         case when tg_op in ('UPDATE', 'DELETE') then old.fact_id end,
         case when tg_op in ('INSERT', 'UPDATE') then new.fact_id end
       )
       and f.subject_type = 'product';
  end if;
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
  -- What has no document is noted as well: one may be being built right now
  -- with the definitions as they were. The delete notes the rest.
  insert into public.catalog_search_documents_pending (tenant_id, product_id)
  select p.tenant_id, p.id
    from public.products p
   where public.catalog_search_document_wanted_internal_v1(p)
     and not exists (
       select 1
         from public.catalog_search_documents d
        where d.tenant_id = p.tenant_id
          and d.product_id = p.id
     );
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

  -- One builder at a time, taken before anything is read: the nightly one,
  -- slower, could otherwise write over this one with the sheets it read
  -- before a change. Busy, the notes wait for the next minute.
  if not pg_try_advisory_xact_lock(hashtextextended('catalog_search_documents_build', 0)) then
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
  -- One builder at a time (catalog_search_documents_refresh_v1).
  perform pg_advisory_xact_lock(hashtextextended('catalog_search_documents_build', 0));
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

commit;
