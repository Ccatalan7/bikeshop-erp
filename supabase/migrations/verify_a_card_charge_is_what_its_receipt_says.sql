select 1 / (case when public.mail_service_charge_internal('Importe facturado$11,25Intervalo de fechas30 nov. 2026, 12:00 a. m. - 31 dic. 2026, 11:59 p. m.', 'noreply@business.whatsapp.com')->>'usd' = '11.25' then 1 else 0 end) as reads_the_receipt;
select 1 / (case when position('bank_note_service_charges_internal' in pg_get_functiondef('public.bank_prepare_internal(public.bank_autopilot_jobs)'::regprocedure)) > 0 then 1 else 0 end) as runs_before_the_look;
select 1 / (case when not has_function_privilege('authenticated', 'public.service_charge_note_internal(uuid,uuid,numeric,date)', 'execute')
  and not has_function_privilege('anon', 'public.bank_note_service_charges_internal(uuid,uuid)', 'execute') then 1 else 0 end) as internal_only;
select 1 / (case when not exists (select 1 from public.mail_messages m where m.kind = 'service_invoice' and m.direction = 'in' and not m.facts ? 'charge'
  and public.mail_service_charge_internal(m.body_text, m.from_address) is not null) then 1 else 0 end) as receipts_already_read;
