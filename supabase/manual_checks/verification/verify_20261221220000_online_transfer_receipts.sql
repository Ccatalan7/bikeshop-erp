-- Sólo el trabajador reclama y termina. No puede invocar el pago privado.
select 1 / ((
  (select relrowsecurity from pg_class where oid='public.online_transfer_receipts'::regclass)
  and not has_table_privilege('authenticated','public.online_transfer_receipts','SELECT')
  and not has_function_privilege('authenticated','public.finish_online_transfer_receipt_v1(uuid,jsonb)','EXECUTE')
  and not has_function_privilege('anon','public.claim_online_transfer_receipt_v1()','EXECUTE')
  and has_function_privilege('service_role','public.claim_online_transfer_receipt_v1()','EXECUTE')
  and has_function_privilege('service_role','public.finish_online_transfer_receipt_v1(uuid,jsonb)','EXECUTE')
  and not has_function_privilege('service_role',
      'public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)','EXECUTE')
  and (select count(*)=2 from pg_index where indrelid='public.online_transfer_receipts'::regclass
       and indexrelid in ('public.online_transfer_one_payment_per_row'::regclass,
                          'public.online_transfer_one_payment_per_order'::regclass) and indisunique and indisvalid)
  and exists (select from pg_trigger where tgrelid='public.mail_messages'::regclass
              and tgname='online_transfer_receipt_queue' and tgenabled='O')
  and exists (select from pg_trigger where tgrelid='public.bank_statement_imports'::regclass
              and tgname='online_transfer_receipt_bank' and tgenabled='O')
  and strpos(pg_get_functiondef('public.confirm_online_order_payment(uuid,text,timestamptz)'::regprocedure),
             'online_transfer_payment_internal') > 0
  and strpos(pg_get_functiondef('public.mail_message_state_parts_internal(uuid)'::regprocedure),
             'online_transfer_receipts') > 0
  and strpos(pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure),
             'online_transfer_receipts') > 0
) is true)::integer as online_transfer_receipts_installed;
