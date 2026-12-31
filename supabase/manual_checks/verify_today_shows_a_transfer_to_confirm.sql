-- Cada línea falla con «division by zero» si no quedó puesto.
select 1/(case when position('transfer_in' in pg_get_functiondef('public.agent_today_cash_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
  and position('transfer_in' in pg_get_functiondef('public.agent_today_v1()'::regprocedure)) > 0 then 1 else 0 end) as sale_en_hoy;
select 1/(case when public.agent_today_kind_reaches_internal('cashier', '{}', 'transfer_in') and public.agent_today_kind_reaches_internal('mechanic', '{"access_pos": true}', 'transfer_in')
  and not public.agent_today_kind_reaches_internal('mechanic', '{}', 'transfer_in') then 1 else 0 end) as a_quien_puede_cobrar;
select 1/(case when (select count(*) from pg_trigger where tgrelid = 'public.bank_notice_payments'::regclass and tgfoid = 'public.broadcast_table_changes()'::regprocedure and tgenabled = 'O') = 2 then 1 else 0 end) as la_tabla_avisa;
select 1/(case when public.agent_today_title_internal('transfer_in', '{"transfer": {"payer": "Ana Prueba"}}') = 'Transferencia de Ana Prueba' then 1 else 0 end) as con_su_titulo;
