-- 20261231210000 · Sólo lectura: divide por cero si algo falta. Sin encabezado, cada taller sigue como dice su interruptor.
select 1 / (case when (select p.prosrc from pg_proc p where p.oid = 'public.transfer_receipt_on_internal(uuid)'::regprocedure) like '%trying_new_things_internal(p_tenant_id)%'
                  and not exists (select 1 from public.tenants t where public.transfer_receipt_on_internal(t.id) is distinct from exists (
                        select 1 from public.company_settings s where s.tenant_id = t.id and s.key = 'transfer_receipt_mode' and lower(btrim(s.value)) = 'on'))
                  and not exists (select 1 from unnest(array['anon', 'authenticated']) r where has_function_privilege(r, 'public.transfer_receipt_on_internal(uuid)', 'execute'))
                  then 1 else 0 end) as la_app_de_prueba;
