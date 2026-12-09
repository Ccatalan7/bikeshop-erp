-- Read-back de 20261207190000 (B5.3): ninguna factura con un nombre viejo, el
-- traductor está puesto y el disparador del trabajo quedó sin código muerto.
select 1/(case
  when not exists (
    select 1 from public.sales_invoices invoice
     where invoice.status is distinct from public.sales_invoice_status_canonical(invoice.status))
  then 1 else 0 end) as un_solo_nombre_por_estado;

select 1/(case
  when exists (select 1 from pg_trigger
                where tgrelid = 'public.sales_invoices'::regclass
                  and tgname = 'a00_sales_invoices_status_one_name'
                  and tgenabled = 'O')
   and public.sales_invoice_status_canonical('Cancelado') = 'cancelled'
   and public.sales_invoice_status_canonical('enviado') = 'sent'
  then 1 else 0 end) as el_traductor_esta_puesto;

select 1/(case
  when position('v_should_' in pg_get_functiondef('public.handle_mechanic_job_change()'::regprocedure)) = 0
   and position('''cancelado''' in pg_get_functiondef('public.handle_mechanic_job_change()'::regprocedure)) = 0
   and position('''enviado''' in pg_get_functiondef('public.handle_mechanic_job_change()'::regprocedure)) = 0
  then 1 else 0 end) as el_disparador_viejo_sin_codigo_muerto;

-- Los otros disparadores de la factura quedaron encendidos.
select 1/(case
  when not exists (select 1 from pg_trigger
                    where tgrelid = 'public.sales_invoices'::regclass
                      and not tgisinternal
                      and tgenabled = 'D')
  then 1 else 0 end) as los_disparadores_de_la_factura_siguen_encendidos;
