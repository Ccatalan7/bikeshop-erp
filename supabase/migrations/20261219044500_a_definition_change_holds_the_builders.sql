-- R-132 · Mientras una definición cambia, nadie arma documentos del buscador (2026-12-19).
--
-- Tercera carrera de los documentos del buscador, vista por GPT al revisar `20261219044000`. Al
-- cambiar una definición se borran todos los documentos y se anota lo que la tienda muestra en
-- ese instante. Si después de esa pasada, y antes de confirmarse el cambio, otra sesión publica
-- un producto, la pasada de cada minuto lo armaba con la definición de antes y gastaba su nota.
-- Ahora el cambio toma el mismo candado de los constructores y lo suelta al confirmarse: la de
-- cada minuto deja sus notas para la próxima y la nocturna espera.
--
-- Lo que se acepta: un documento armado justo antes de un cambio queda anotado como viejo, y los
-- filtros no lo usan, pero el buscador y los relacionados sí lo leen hasta la pasada siguiente,
-- un minuto como mucho.
-- Prueba: `supabase/tests/search_documents_never_keep_an_old_sheet.sql`.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219044500_a_definition_change_holds_the_builders.sql

begin;

set local lock_timeout = '5s';

do $guard$
begin
  if (select md5(prosrc) from pg_proc
       where oid = 'public.catalog_search_documents_forget_all_internal_v1()'::regprocedure)
     is distinct from 'd092671b9daed5fe6dba987a08657f4d' then
    raise exception 'catalog_search_documents_forget_all_internal_v1 changed since 2026-12-19: review before patching';
  end if;
end;
$guard$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_forget_all_internal_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- The builders wait until this change is seen by all: a product published
  -- after the sweep below would otherwise be built with the definitions as
  -- they were, and its own note spent (20261219044500).
  perform pg_advisory_xact_lock(hashtextextended('catalog_search_documents_build', 0));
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

commit;
