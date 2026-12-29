-- Los documentos que nombra una respuesta del asistente (R-238).
--
-- La app convierte cada número en algo que se toca. Cuál es de verdad un documento, y de qué clase,
-- lo dice la base: «factura 583» puede ser la compra 583 o la boleta 583 anotada en un gasto, y un
-- número que no existe no se toca. Con dos posibles tampoco: abrir uno sería adivinar.

create or replace function public.assistant_document_named_internal_v1(
  p_tenant_id uuid, p_capabilities jsonb, p_name text)
returns table (kind text, id uuid)
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with asked as (
    select p_name ~* '^(compra|factura)\s' as by_noun,
           btrim(regexp_replace(p_name, '^(compra|factura)\s+', '', 'i')) as number
  ), purchase as (
    select invoice.id
      from asked join public.purchase_invoices invoice
        on asked.by_noun and invoice.tenant_id = p_tenant_id
       and asked.number in (invoice.invoice_number, invoice.supplier_invoice_number)
     where public.assistant_reference_visible_internal_v1('purchaseInvoice', p_capabilities)
  ), expense as (
    select spent.id
      from asked join public.expenses spent
        on asked.by_noun and spent.tenant_id = p_tenant_id
       and spent.document_number = asked.number and spent.posting_status <> 'void'
     where public.assistant_reference_visible_internal_v1('expense', p_capabilities)
  )
  (select folio.kind, folio.id
     from asked, public.assistant_documents_numbered_internal_v1(
       p_tenant_id, p_capabilities, asked.number) folio
    where not asked.by_noun
    order by folio.place, folio.number desc limit 1)
  union all
  select 'purchaseInvoice', purchase.id from purchase
   where (select count(*) from purchase) = 1
  union all
  select 'expense', expense.id from expense
   where not exists (select from purchase) and (select count(*) from expense) = 1
$function$;

create or replace function public.assistant_named_documents_v1(p_names text[])
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '5s'
as $function$
declare
  v_authority record;
begin
  select authority.tenant_id, authority.capabilities
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.operational') authority;

  if cardinality(coalesce(p_names, '{}')) > 60 or exists (
    select from unnest(p_names) asked(name)
     where asked.name is null or octet_length(asked.name) not between 3 and 60
  ) then
    raise exception 'Invalid document names' using errcode = '22023';
  end if;

  return jsonb_build_object('v', 1, 'items', coalesce((
    select jsonb_agg(jsonb_build_object('name', asked.name, 'kind', found.kind, 'id', found.id)
                     order by asked.name)
      from (select distinct one.name from unnest(p_names) one(name)) asked
      cross join lateral public.assistant_document_named_internal_v1(
        v_authority.tenant_id, v_authority.capabilities, asked.name) found
  ), '[]'::jsonb));
end;
$function$;

comment on function public.assistant_named_documents_v1(text[]) is
  'De los números que nombra una respuesta, cuáles son un documento de este taller y cuál: sólo ésos se tocan en la app.';

revoke all on function public.assistant_document_named_internal_v1(uuid, jsonb, text)
  from public, anon, authenticated, service_role;
revoke all on function public.assistant_named_documents_v1(text[]) from public, anon, service_role;
grant execute on function public.assistant_named_documents_v1(text[]) to authenticated;
