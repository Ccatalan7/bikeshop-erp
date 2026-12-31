-- Sólo quedan con 40001 las cuatro que pasan si se repiten.
select 1 / (count(*) = 4)::integer as quedan_cuatro
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname in ('public', 'private')
   and p.prokind = 'f'
   and p.prosrc ~* $re$errcode\s*=\s*'(40001|serialization_failure)'$re$
   and p.proname in ('classify_mechanic_job_as_sale', 'create_billable_invoice_from_mechanic_job',
                     'decide_mechanic_job_warranty_claim', 'sync_job_to_invoice');

select 1 / (count(*) = 4)::integer as ninguna_mas
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname in ('public', 'private')
   and p.prokind = 'f'
   and p.prosrc ~* $re$errcode\s*=\s*'(40001|serialization_failure)'$re$;

-- Las tareas, los carros y las cotizaciones de un cliente, que son las que más se tocan de a dos.
select 1 / (count(*) = 3)::integer as contestan_al_tiro
  from pg_proc p
 where p.oid in ('public.smart_task_apply_command'::regproc,
                 'public.stock_cart_ask_v1'::regproc,
                 'public.accept_public_customer_quote_v1'::regproc)
   and p.prosrc ~* $re$errcode\s*=\s*'PT409'$re$;
