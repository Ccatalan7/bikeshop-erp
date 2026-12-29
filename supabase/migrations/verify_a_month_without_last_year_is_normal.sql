select 1/(case when pg_get_functiondef('public.purchase_month_internal(uuid, timestamptz)'::regprocedure) like '%least(greatest(coalesce((v_season%nullif(v_base, 0), 1), 0.6), 1.15) as amount%'
           then 1 else 0 end) as sin_ano_pasado_va_a_su_ritmo;
