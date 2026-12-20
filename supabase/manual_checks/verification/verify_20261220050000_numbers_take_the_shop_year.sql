-- Verificación de 20261220050000_numbers_take_the_shop_year.sql. Sólo lee.
with expected(signature, checksum) as (values
    ('public.customer_quote_order_prepare_purchases_internal(uuid)', '98b73ded4b9ca3d15dcefae7cdaa278f'),
    ('public.generate_online_order_number(uuid,timestamp with time zone)', 'fa2064f586da7c3975163fc8a59f3f65'),
    ('public.process_online_order_internal(uuid)', '1e1cb79f932bf0b13983300dc18c4f2f'))
select 1 / (case when count(*) filter (
           where md5(coalesce(p.prosrc, '')) = e.checksum and p.prosecdef
             and not has_function_privilege('anon', p.oid, 'execute')
             and not has_function_privilege('authenticated', p.oid, 'execute')) = 3
         then 1 else 0 end) as las_tres_funciones_quedaron_como_se_publicaron
  from expected e left join pg_proc p on p.oid = to_regprocedure(e.signature);

-- La última noche del año: 21:30 de Chile ya es enero en UTC.
select 1 / (case when to_char('2031-01-01 00:30+00'::timestamptz at time zone
                   public.workshop_time_zone_internal(t.id), 'YY') = '30' then 1 else 0 end) as la_ultima_noche_es_de_ese_ano
  from public.tenants t
 where public.workshop_time_zone_internal(t.id) = 'America/Santiago' order by t.id limit 1;
