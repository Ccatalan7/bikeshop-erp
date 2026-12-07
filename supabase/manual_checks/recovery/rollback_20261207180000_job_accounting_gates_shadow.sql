-- Vuelta atrás de 20261207180000 (B5.1 y B5.2 en sombra). Quita los dos
-- disparadores, la lectura de la puerta y el interruptor. Las columnas del
-- registro se quedan con lo que anotaron. Nada de esto movió una factura,
-- stock ni un asiento: no hay reverso contable que hacer.

drop trigger if exists trg_mechanic_job_status_transitions_accounting_gate
  on public.mechanic_job_status_transitions;
drop function if exists public.mechanic_job_status_transitions_accounting_gate();

drop trigger if exists trg_mechanic_jobs_capture_accounting_gate
  on public.mechanic_jobs;
drop function if exists public.mechanic_jobs_capture_accounting_gate();

drop function if exists public.mechanic_job_accounting_gate_action(uuid, uuid, text);
drop function if exists public.job_accounting_gates_set_mode_v1(text);
drop function if exists public.job_accounting_gates_mode_v1();
drop function if exists public.job_accounting_gates_mode(uuid);
-- La fila del interruptor en company_settings, si alguien la puso, se queda:
-- sin las funciones no hace nada.
