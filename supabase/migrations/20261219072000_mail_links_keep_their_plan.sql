-- mail_message_json_internal pide los vínculos de cada mensaje visible.
-- Con SET y SECURITY DEFINER, PostgreSQL 17 vuelve a planificar este SQL al
-- llamarlo desde el armado de cada correo. PL/pgSQL conserva el plan de la
-- consulta sin cambiar campos, orden ni permisos.
-- Prueba: supabase/tests/mail_links_keep_their_plan.sql
-- Vuelta atrás: rollback_20261219072000_mail_links_keep_their_plan.sql

begin;
set local lock_timeout = '5s';

-- Aceptar la función de 20261106200000 o la que deja esta migración.
do $guard$
begin
  if not exists (
    select 1 from pg_proc p join pg_language l on l.oid = p.prolang
    where p.oid = 'public.mail_links_json_internal(uuid)'::regprocedure
      and p.prorettype = 'jsonb'::regtype and p.provolatile = 's' and p.prosecdef
      and not p.proisstrict and p.proconfig = array['search_path=pg_catalog, public']
      and not has_function_privilege('anon', p.oid, 'execute')
      and not has_function_privilege('authenticated', p.oid, 'execute')
      and not has_function_privilege('service_role', p.oid, 'execute')
      and ((l.lanname = 'sql' and md5(p.prosrc) = '6ecc3ea5ffc352f7ee2c93eeea6331da')
        or (l.lanname = 'plpgsql' and md5(p.prosrc) = '9ab28211b41d4e9eb98ce60550ab50bf'))
  ) then
    raise exception 'Cambió la lectura de los vínculos de correo. Revisar antes de continuar.';
  end if;
end;
$guard$;

create or replace function public.mail_links_json_internal(p_message_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
begin
  return (
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'type', l.record_type,
      'id', l.record_id,
      'primary', l.is_primary,
      'source', l.source,
      'confidence', l.confidence,
      'label', case l.record_type
        when 'job' then (select j.job_number from public.mechanic_jobs j where j.id = l.record_id and j.tenant_id = l.tenant_id)
        when 'customer' then (select c.name from public.customers c where c.id = l.record_id and c.tenant_id = l.tenant_id)
        when 'supplier' then (select s.name from public.suppliers s where s.id = l.record_id and s.tenant_id = l.tenant_id)
        when 'purchase_invoice' then (select 'Factura ' || pi.invoice_number from public.purchase_invoices pi where pi.id = l.record_id and pi.tenant_id = l.tenant_id)
        when 'online_order' then (select o.order_number from public.online_orders o where o.id = l.record_id and o.tenant_id = l.tenant_id)
        when 'expense' then (select 'Gasto ' || coalesce(e.document_number, e.expense_number) from public.expenses e where e.id = l.record_id and e.tenant_id = l.tenant_id)
      end,
      'detail', case l.record_type
        when 'job' then (select concat_ws(' · ', c.name, j.status)
                           from public.mechanic_jobs j left join public.customers c on c.id = j.customer_id and c.tenant_id = j.tenant_id
                          where j.id = l.record_id and j.tenant_id = l.tenant_id)
        when 'online_order' then (select concat_ws(' · ', o.customer_name, o.status) from public.online_orders o where o.id = l.record_id and o.tenant_id = l.tenant_id)
        when 'purchase_invoice' then (select concat_ws(' · ', s.name, pi.status) from public.purchase_invoices pi left join public.suppliers s on s.id = pi.supplier_id and s.tenant_id = pi.tenant_id where pi.id = l.record_id and pi.tenant_id = l.tenant_id)
      end,
      'image_url', case l.record_type
        when 'supplier' then (select s.image_url from public.suppliers s where s.id = l.record_id and s.tenant_id = l.tenant_id)
        when 'customer' then (select c.image_url from public.customers c where c.id = l.record_id and c.tenant_id = l.tenant_id)
      end
    )) order by l.is_primary desc, l.created_at), '[]'::jsonb)
      from public.mail_message_links l
     where l.message_id = p_message_id
  );
end;
$$;

commit;
