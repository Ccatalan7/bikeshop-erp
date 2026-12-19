-- Vuelta atrás de 20261219044500_a_definition_change_holds_the_builders.sql: el cuerpo de 20261219044000.
begin;
set local lock_timeout = '5s';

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

commit;
