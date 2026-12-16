-- Verificación de 20261216104123_supplier_orders_in_transit: cada consulta
-- divide por cero si falta algo.

-- Las cuatro tablas, con su candado por taller y sin escritura desde la app.
select 1 / case when (
  select count(*) from pg_class c
   where c.oid in ('public.supplier_orders'::regclass, 'public.supplier_order_lines'::regclass,
                   'public.supplier_order_events'::regclass, 'public.supplier_order_reads'::regclass)
     and c.relrowsecurity
     and not has_table_privilege('anon', c.oid, 'select, insert, update, delete, truncate, references, trigger')
     and not has_table_privilege('authenticated', c.oid, 'insert, update, delete, truncate, references, trigger')
     and has_table_privilege('authenticated', c.oid, 'select') = (c.relname <> 'supplier_order_reads')
) = 4 then 1 else 0 end as tablas_cerradas;

select 1 / case when (
  select count(*) from pg_policies p
   where p.schemaname = 'public'
     and p.tablename in ('supplier_orders', 'supplier_order_lines', 'supplier_order_events')
     and p.cmd = 'SELECT' and p.roles = '{authenticated}' and p.qual like '%user_tenant_id()%'
) = 3 then 1 else 0 end as cada_taller_lo_suyo;

-- La app sólo alcanza los tres comandos; lo demás, nadie.
select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.supplier_orders_in_transit_v1()'::regprocedure,
     'public.supplier_order_close_v1(uuid, text, text)'::regprocedure,
     'public.record_supplier_portal_orders_v1(uuid, jsonb)'::regprocedure)
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
) = 3 then 1 else 0 end as comandos_de_la_app;

select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.supplier_order_clean_text_internal(text)'::regprocedure,
     'public.supplier_order_lines_read_internal(text)'::regprocedure,
     'public.supplier_order_mail_read_internal(text, text)'::regprocedure,
     'public.supplier_order_freight_read_internal(text, text)'::regprocedure,
     'public.supplier_order_supplier_by_name_internal(uuid, text)'::regprocedure,
     'public.supplier_order_save_internal(uuid, uuid, text, timestamptz, jsonb)'::regprocedure,
     'public.supplier_order_pick_internal(uuid, uuid, timestamptz, text[], text)'::regprocedure,
     'public.supplier_orders_settle_internal(uuid)'::regprocedure,
     'public.supplier_orders_settle_all_v1()'::regprocedure,
     'public.supplier_order_json_internal(public.supplier_orders)'::regprocedure,
     'public.supplier_orders_in_transit_internal(uuid)'::regprocedure)
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
) = 11 then 1 else 0 end as puertas_cerradas;

-- El lector suma lo que el correo declara, y una promoción no es un pedido.
select 1 / case when public.supplier_order_mail_read_internal(
    'Hemos recibido su pedido #700101',
    E'K100\n2\nCandado Espiral\n$3.000\n$6.000\n\nNeto\n$6.000\n\nTotal\n$7.140')
  = '{"kind": "ordered", "ref": "700101", "net": 6000, "total": 7140, "lines_state": "ok",
      "lines": [{"code": "K100", "quantity": 2, "description": "Candado Espiral", "unit": 3000, "total": 6000}]}'::jsonb
  then 1 else 0 end as lee_un_pedido;
select 1 / case when public.supplier_order_mail_read_internal('Llegó lo nuevo, asegura tu stock', 'Pedido mínimo $50.000') is null
  then 1 else 0 end as ignora_una_promocion;

-- La agenda.
select 1 / case when (
  select count(*) from cron.job
   where jobname = 'vinabike_supplier_orders' and active and schedule = '4-59/10 * * * *'
     and command = 'select public.supplier_orders_settle_all_v1();'
) = 1 then 1 else 0 end as agenda_puesta;
