-- Vuelta atrás de 20261231026000: el comprobante vuelve a ser sólo una imagen. Lo normal es apagarlo con `transfer_receipt_mode` y no llegar aquí.
-- Con un comprobante ya anotado no sigue: su pago está en el libro, y sin esta tabla no se sabría cuál fue.
begin;

set local lock_timeout = '3s';

do $$
begin
  if exists (select 1 from public.transfer_receipts) then
    raise exception 'Hay comprobantes anotados: apaga transfer_receipt_mode en vez de volver atrás';
  end if;
end;
$$;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.bank_candidates_internal(uuid, uuid, uuid, date, date)', jsonb_build_array(
  jsonb_build_array($b$    -- Con su comprobante, también el nombre que imprime el banco (20261231026000).
    kept.candidate || public.transfer_receipt_names_internal(v_tenant_id, kept.candidate->>'target_kind', (kept.candidate->>'target_id')::uuid,
      public.bank_reconciliation_candidate_identity(
        v_tenant_id,
        kept.candidate->>'target_kind',
        (kept.candidate->>'target_id')::uuid
      )
    )$b$, $a$    kept.candidate || public.bank_reconciliation_candidate_identity(
      v_tenant_id,
      kept.candidate->>'target_kind',
      (kept.candidate->>'target_id')::uuid
    )$a$)));
select pg_temp.patch_function('public.workshop_backup_policy_internal()', jsonb_build_array(
  jsonb_build_array($b$'bill_settlements', 'supplier_advances', 'transfer_receipts'$b$, $a$'bill_settlements', 'supplier_advances'$a$)));

create or replace function public.post_cash_expense_internal(
  p_tenant_id uuid, p_actor uuid, p_account public.accounts, p_category_id uuid,
  p_supplier_id uuid, p_supplier_name text, p_supplier_rut text,
  p_document_type text, p_document_number text, p_reference text,
  p_at timestamptz, p_total numeric, p_tax_rate numeric, p_note text
)
returns public.expenses
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_method public.payment_methods%rowtype;
  v_expense public.expenses%rowtype;
  v_id uuid := gen_random_uuid();
  v_net numeric := round(p_total / (1 + coalesce(p_tax_rate, 0) / 100));
begin
  select method.* into v_method
    from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'cash' and method.account_id is not null
   order by method.is_active desc, method.sort_order limit 1;
  if not found then
    raise exception using errcode = '23514', message = 'cash_account_missing';
  end if;
  if (p_account).id is null or (p_account).tenant_id <> p_tenant_id then
    raise exception using errcode = '23514', message = 'cash_expense_account_missing';
  end if;
  insert into public.expenses (
    id, tenant_id, expense_number, category_id, supplier_id, supplier_name, supplier_rut,
    document_type, document_number, issue_date, currency, exchange_rate, posting_status,
    payment_status, subtotal, tax_amount, total_amount, amount_paid, balance, notes, reference,
    approval_status, approved_by, approved_at, payment_account_id, payment_method_id, created_by
  ) values (
    v_id, p_tenant_id, '', p_category_id, p_supplier_id, p_supplier_name, p_supplier_rut,
    p_document_type, p_document_number, p_at, 'CLP', 1, 'draft', 'paid', 0, 0, 0, 0, 0, p_note, p_reference,
    'approved', p_actor, now(), v_method.account_id, v_method.id, p_actor
  );
  insert into public.expense_lines (
    tenant_id, expense_id, line_index, account_id, account_code, account_name, description,
    quantity, unit_price, subtotal, tax_rate, tax_amount, total
  ) values (
    p_tenant_id, v_id, 0, (p_account).id, (p_account).code, (p_account).name, p_note,
    1, v_net, v_net, coalesce(p_tax_rate, 0), p_total - v_net, p_total
  );
  update public.expenses expense
     set posting_status = 'posted', posted_at = now(), updated_at = now()
   where expense.id = v_id
  returning * into v_expense;
  return v_expense;
end;
$function$;

drop function public.transfer_receipt_open_v1();
drop function public.transfer_receipt_undo_v1(uuid);
drop function public.transfer_receipt_proof_v1(uuid, uuid);
drop function public.transfer_receipt_note_v1(text, jsonb, jsonb);
drop function public.transfer_receipt_sheet_v1(numeric, date, text, text);
drop function public.transfer_receipt_same_word_internal(text, jsonb);
drop function public.transfer_receipt_names_internal(uuid, text, uuid, jsonb);
drop function public.transfer_receipt_json_internal(public.transfer_receipts);
drop function public.transfer_receipt_lives_internal(public.transfer_receipts);
drop function public.post_paid_expense_internal(public.payment_methods, uuid, public.accounts, uuid, uuid, text, text, text, text, text, timestamptz, numeric, numeric, text);
drop function public.transfer_method_internal(uuid);
drop function public.transfer_receipt_on_internal(uuid);
drop table public.transfer_receipts;

commit;
