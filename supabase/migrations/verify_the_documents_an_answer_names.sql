-- Los documentos que nombra una respuesta (20261229235700).
select 1/(case when has_function_privilege('authenticated', 'public.assistant_named_documents_v1(text[])', 'execute')
  and not has_function_privilege('anon', 'public.assistant_named_documents_v1(text[])', 'execute')
  and not has_function_privilege('service_role', 'public.assistant_named_documents_v1(text[])', 'execute')
  and not has_function_privilege('authenticated', 'public.assistant_document_named_internal_v1(uuid,jsonb,text)', 'execute')
  and not has_function_privilege('anon', 'public.assistant_document_named_internal_v1(uuid,jsonb,text)', 'execute') then 1 else 0 end) as solo_quien_entra;
-- Con los documentos de verdad: cada gasto se encuentra por su folio.
select 1/(case when not exists (
  select from (select e.tenant_id, e.id, e.expense_number from public.expenses e order by e.created_at desc limit 25) one
  where not exists (select from public.assistant_document_named_internal_v1(one.tenant_id,
    '["ai.read.operational","ai.read.accounting"]'::jsonb, one.expense_number) f where f.kind = 'expense' and f.id = one.id)) then 1 else 0 end) as cada_gasto_por_su_folio;
