-- 20261229180000: las tres lecturas del repaso de chats usan la regla de venta, y la de los créditos de un
-- proveedor pregunta el taller una vez.
select 1/(case when count(*) = 3
              and bool_and(p.prosrc !~ 'voided_at is (not )?null' and p.prosrc ~ 'sales_invoice_(is_sale|state)_internal')
            then 1 else 0 end) as el_repaso_no_decide_solo_quien_debe
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('redeem_chat_review', 'chat_review_lookup', 'chat_review_job_card_internal');
select 1/(case when p.prosrc ~ '\(select public\.user_tenant_id\(\)\)' then 1 else 0 end) as pregunta_el_taller_una_vez
  from pg_proc p where p.oid = 'public.supplier_credit_sums_internal(uuid)'::regprocedure;
