-- Read-back de 20261207180000 (B5.1 y B5.2 en sombra): el registro guarda la
-- puerta contable, los dos disparadores están puestos, el interruptor lo lee
-- una sesión del taller y la lectura de la puerta no se llama desde afuera.
select 1/(case
  when (select count(*) from information_schema.columns
         where table_schema = 'public'
           and table_name = 'mechanic_job_status_transitions'
           and column_name in ('accounting_gate', 'accounting_gate_action',
                               'accounting_gate_invoice_status', 'accounting_gate_mode')) = 4
  then 1 else 0 end) as el_registro_guarda_la_puerta;

select 1/(case
  when exists (select 1 from pg_trigger
                where tgrelid = 'public.mechanic_jobs'::regclass
                  and tgname = 'trg_mechanic_jobs_capture_accounting_gate'
                  and tgenabled = 'O')
   and exists (select 1 from pg_trigger
                where tgrelid = 'public.mechanic_job_status_transitions'::regclass
                  and tgname = 'trg_mechanic_job_status_transitions_accounting_gate'
                  and tgenabled = 'O')
  then 1 else 0 end) as los_dos_disparadores_estan_puestos;

select 1/(case
  when has_function_privilege('authenticated', 'public.job_accounting_gates_mode_v1()', 'EXECUTE')
   and not has_function_privilege('anon', 'public.job_accounting_gates_set_mode_v1(text)', 'EXECUTE')
   and not has_function_privilege('authenticated',
         'public.mechanic_job_accounting_gate_action(uuid,uuid,text)', 'EXECUTE')
  then 1 else 0 end) as el_interruptor_es_del_taller;

select 1/(case
  when public.job_accounting_gates_mode('5443b130-cc28-45af-a420-cd500b288890') = 'shadow'
  then 1 else 0 end) as parte_en_sombra;
