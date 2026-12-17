-- El repuesto que espera cada trabajo (20261218030000).
select 1/(case when (
    select count(*) = 3 and bool_and(p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute'))
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('job_parts_v1', 'job_part_decide_v1', 'job_part_tell_v1')) then 1 else 0 end) as las_usa_el_taller;

select 1/(case when not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')
       and p.proname in ('job_part_key_internal', 'job_is_test_internal', 'job_parts_lines_internal', 'job_part_entered_internal', 'supplier_order_units_internal',
                         'supplier_days_internal', 'workshop_next_open_day_internal', 'supplier_order_arrival_internal', 'job_part_event_internal', 'job_part_move_internal',
                         'job_parts_step_internal', 'job_parts_settle_internal', 'job_parts_read_internal', 'job_part_told_internal', 'agent_today_parts_internal',
                         'job_part_short_internal', 'job_part_spoken_internal'))
  then 1 else 0 end) as lo_de_adentro_no_se_llama;

select 1/(case when (
    select bool_and(c.relrowsecurity and not has_table_privilege('anon', c.oid, 'select') and not has_table_privilege('authenticated', c.oid, 'insert')
                    and not has_table_privilege('authenticated', c.oid, 'update') and not has_table_privilege('authenticated', c.oid, 'delete'))
      from pg_class c where c.oid in ('public.supply_need_links'::regclass, 'public.job_part_tells'::regclass)) then 1 else 0 end) as nadie_las_escribe_a_mano;

select 1/(case when not exists (select 1 from public.company_settings where key = 'job_parts_wait_mode' and value = 'on') then 1 else 0 end) as parte_sin_mover_trabajos;

select 1/(case when position('''parts''' in pg_get_functiondef('public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
    and position('supply_need_links' in pg_get_functiondef('public.agent_today_orders_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
    and position('a_mas_tardar' in pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
    and position('producto:' in pg_get_functiondef('public.stock_need_ask_v1(uuid,jsonb,uuid)'::regprocedure)) > 0 then 1 else 0 end) as hoy_los_chats_y_el_pedido_lo_saben;

-- Un repuesto, un pedido vivo.
select 1/(case when not exists (
    select 1 from public.supply_need_links where undone_at is null group by supply_need_id having count(*) > 1) then 1 else 0 end) as uno_vivo_por_repuesto;
