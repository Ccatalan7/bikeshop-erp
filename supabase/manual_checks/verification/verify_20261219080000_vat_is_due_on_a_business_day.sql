-- Sólo lectura. El IVA vence en un día hábil: la función nueva está puesta, con
-- los mismos permisos, y el 20 de diciembre de 2026 (domingo) pasa al lunes 21.
select 1 / (
    p.prosrc like '%chile_business_day_internal%'
    and p.prosrc not like '%+ 19; paid_on%'
    and p.prosecdef and p.provolatile = 's' and p.proretset
    and p.proconfig = array['search_path=pg_catalog, public']
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute')
    and not public.chile_business_day_internal(date '2026-12-20')
    and public.chile_business_day_internal(date '2026-12-21')
  )::integer as vat_is_due_on_a_business_day
from pg_proc p
where p.oid = to_regprocedure('public.vat_months_internal(uuid, date, date, timestamptz)');

-- El cierre del mes lo busca hasta fin del mes siguiente.
select 1 / (
    prosrc like '%bills_ahead_internal(p_tenant_id, v_ends + 31, p_now)%'
    and prosrc not like '%v_ends + 20%'
    and not has_function_privilege('anon', oid, 'execute')
    and not has_function_privilege('authenticated', oid, 'execute')
  )::integer as the_month_review_still_finds_it
from pg_proc
where oid = to_regprocedure('public.month_checks_internal(uuid, jsonb, timestamptz)');
