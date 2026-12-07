-- Read-back de 20261207100000_approval_stops_freezing (B1.3).
select 1 / (case when
  position('in (''rejected'', ''expired'')' in
    pg_get_functiondef('public.guard_final_quotation_item_mutation()'::regprocedure)) > 0
  and position('in (''rejected'', ''expired'')' in
    pg_get_functiondef('public.guard_final_service_budget_bike_graph()'::regprocedure)) > 0
  and position('in (''rejected'', ''expired'')' in
    pg_get_functiondef('public.guard_canonical_mechanic_job_mode_transition()'::regprocedure)) > 0
  and position('decidida' in
    pg_get_functiondef('public.guard_final_quotation_item_mutation()'::regprocedure)) = 0
then 1 else 0 end) as aprobar_no_congela;

select 1 / (case when
  position('cambió después de aprobarse' in
    pg_get_functiondef('public.convert_mechanic_job_to_billable(uuid,text,text,boolean,uuid,uuid,uuid)'::regprocedure)) = 0
  and position('changed_after_approval' in
    pg_get_functiondef('public.convert_mechanic_job_to_billable(uuid,text,text,boolean,uuid,uuid,uuid)'::regprocedure)) > 0
then 1 else 0 end) as factura_de_venta_no_frena;

select 1 / (case when
  position('mechanic_job_approval_open_gate_internal' in
    pg_get_functiondef('public.register_mechanic_job_approval_v1(uuid,text,text,text)'::regprocedure)) > 0
  and position('mechanic_job_approval_close_gate_internal' in
    pg_get_functiondef('public.undo_mechanic_job_approval_internal(uuid,text,uuid)'::regprocedure)) > 0
  and (to_regclass('public.chat_review_actions') is null or position('mechanic_job_approval_open_gate_internal' in
    pg_get_functiondef('public.chat_review_register_approval_internal(uuid,uuid,text,text)'::regprocedure)) > 0)
  and not has_function_privilege('authenticated', 'public.mechanic_job_approval_open_gate_internal(uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mechanic_job_approval_close_gate_internal(uuid,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mechanic_job_approval_open_gate_internal(uuid,text)', 'EXECUTE')
then 1 else 0 end) as el_si_abre_la_puerta_de_facturar;
