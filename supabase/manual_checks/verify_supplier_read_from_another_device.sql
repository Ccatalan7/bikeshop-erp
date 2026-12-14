-- Read-back de 20261214070000_supplier_read_from_another_device.sql.
-- Cada fila debe decir ok = true.

select 'la tabla de pedidos existe, con RLS y sin escritura a mano' as check_name,
       coalesce((
         select class.relrowsecurity
         from pg_class class
         join pg_namespace namespace on namespace.oid = class.relnamespace
         where namespace.nspname = 'public'
           and class.relname = 'supplier_store_read_requests'
       ), false)
       and not exists (
         select 1 from information_schema.role_table_grants granted
         where granted.table_schema = 'public'
           and granted.table_name = 'supplier_store_read_requests'
           and granted.grantee in ('anon', 'authenticated')
           and granted.privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')
       ) as ok
union all
select 'las apps de la tienda se enteran de un pedido nuevo',
       exists (
         select 1 from pg_trigger trigger
         join pg_class class on class.oid = trigger.tgrelid
         join pg_proc proc on proc.oid = trigger.tgfoid
         where class.relname = 'supplier_store_read_requests'
           and trigger.tgname = 'table_changes_broadcast_insert'
           and proc.proname = 'broadcast_table_changes'
           and trigger.tgenabled = 'O'
       )
union all
select 'pedir, tomar y anotar la muestra: sólo con sesión',
       (select count(*) = 3 and bool_and(
           has_function_privilege('authenticated', proc.oid, 'execute')
           and not has_function_privilege('anon', proc.oid, 'execute')
           and proc.prosecdef)
         from pg_proc proc
         join pg_namespace namespace on namespace.oid = proc.pronamespace
         where namespace.nspname = 'public'
           and proc.proname in (
             'assistant_request_supplier_read_v1',
             'assistant_supplier_read_request_v1',
             'assistant_note_unreadable_supplier_page_v1'
           ))
union all
select 'la lectura de otro equipo sólo llega a quien la pidió, del que la tomó',
       pg_get_functiondef(
         'public.assistant_supplier_browser_readings_v1(uuid)'::regprocedure
       ) like '%v_elsewhere then reading.created_by = v_request.claimed_by%'
       and pg_get_functiondef(
         'public.assistant_supplier_browser_readings_v1(uuid)'::regprocedure
       ) like '%request.requested_by = v_authority.actor_user_id%'
union all
select 'el estado de la cuenta no lo ejecuta un usuario',
       coalesce((
         select not has_function_privilege('authenticated', proc.oid, 'execute')
         from pg_proc proc
         join pg_namespace namespace on namespace.oid = proc.pronamespace
         where namespace.nspname = 'public'
           and proc.proname = 'supplier_account_state_internal_v1'
       ), false)
union all
select 'cabe la muestra de una página que no se entendió',
       (select count(*) = 2 from information_schema.columns
         where table_schema = 'public' and table_name = 'supplier_store_sources'
           and column_name in ('unreadable_page', 'unreadable_page_at'));
