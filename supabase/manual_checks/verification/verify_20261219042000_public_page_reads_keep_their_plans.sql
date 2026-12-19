-- Verifica 20261219042000_public_page_reads_keep_their_plans.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (count(*) = 11 and bool_and(l.lanname = 'plpgsql'))::integer as todas_guardan_su_plan
  from (values
    ('public.spec_payload_display_internal_v1(jsonb)'),
    ('public.spec_product_scope_payload_internal_v1(uuid,text)'),
    ('public.spec_coherence_fields_internal_v1(uuid)'),
    ('public.spec_coherence_pairs_internal_v1(jsonb,jsonb)'),
    ('public.spec_option_display_internal_v1(uuid,text,uuid)'),
    ('public.spec_template_resolution_internal_v1(uuid,uuid,uuid)'),
    ('public.get_public_product_technical_specs(uuid,uuid)'),
    ('public.product_on_order_offer_internal_v1(uuid,uuid[])'),
    ('public.customer_quote_sold_out_modes_internal(uuid,uuid[])'),
    ('public.get_public_sold_out_offers_v1(uuid,uuid[])'),
    ('public.get_public_product_page_v2(uuid,text,uuid,boolean)')
  ) expected(fn)
  join pg_proc p on p.oid = expected.fn::regprocedure
  join pg_language l on l.oid = p.prolang;

select 1 / (bool_and(has_function_privilege(r, f, 'execute')))::integer as la_tienda_sigue_pudiendo_pedirlas
  from unnest(array['anon', 'authenticated', 'service_role']) r
  cross join unnest(array['public.get_public_product_page_v2(uuid,text,uuid,boolean)',
                          'public.get_public_product_technical_specs(uuid,uuid)',
                          'public.get_public_sold_out_offers_v1(uuid,uuid[])']) f;
