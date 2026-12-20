-- Sólo lectura. Comprueba el contrato instalado sin abrir un pedido ni leer datos del taller.
with expected(signature, checksum, definer, volatility, path, app, backend) as (values
  ('public.stock_cart_ali_internal(text, text)', '4e848c578f4b49e695a1ed1aa768e0a1', false, 'i', 'search_path=pg_catalog', false, false),
  ('public.stock_cart_ask_v1(uuid, jsonb, uuid)', '3a27b56c7cad1514533ff2c28796fa79', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_cart_identify_v1(text, text, text)', '1724b2cec2208dfb0d837f59cccfc1d6', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_cart_key_internal(jsonb)', '5500f81ac5e451f0e78f32b34a2e3a76', false, 'i', 'search_path=pg_catalog', false, false),
  ('public.stock_cart_open_internal(uuid)', '8f8343b817456c8c2d8fb8c078319f72', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_cart_paid_v1(jsonb)', '77c51a0b42bc0c7a626e2ff85d591b35', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_cart_proposals_v1(uuid, jsonb)', '25402939ae1cf0302aaa372c18b0ad48', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_cart_remove_v1(jsonb)', '87d09064b9a3d3e8d934930c15421d58', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_cart_rows_internal(uuid)', 'b8853c72c74a371a05e620e140c75b08', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_cart_save_v1(jsonb, integer)', '2a655d3f6da9d8e5ab3ac37c35395f08', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_cart_suppliers_internal(uuid)', 'e44a44391e84437a91620e46a4dfd09b', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_cart_variant_internal(jsonb, text, text)', 'd332d541a69b7c84998bc015a3566411', false, 'i', 'search_path=pg_catalog', false, false),
  ('public.stock_need_ask_cancel_v1(uuid[])', 'd1c1d1546905f5ade821cf9940dbba6b', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_need_asks_open_internal(uuid)', '09fac5ca668578ae11e4d04bb72acb2a', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_need_position_internal(uuid)', '20d836d1a66a3189ff915a470e08ef99', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_needs_v1()', '10feb6a3c502cafaa1f2031fc60c6198', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false)
), unexpected as (
  select e.signature from expected e left join pg_proc p on p.oid = to_regprocedure(e.signature)
   where p.oid is null or md5(p.prosrc) <> e.checksum or p.prosecdef <> e.definer
      or p.provolatile::text <> e.volatility or p.proconfig is distinct from
        array[e.path]
      or has_function_privilege('authenticated', p.oid, 'execute') <> e.app
      or has_function_privilege('service_role', p.oid, 'execute') <> e.backend
      or has_function_privilege('anon', p.oid, 'execute')
)
select 1 / case when not exists (select from unexpected) then 1 else 0 end as bodies_and_access;


select 1 / case when
  (select relrowsecurity from pg_class where oid='public.stock_cart_lines'::regclass)
  and not exists (select from unnest(array['anon','authenticated','service_role']) r
    where has_table_privilege(r,'public.stock_cart_lines','select,insert,update,delete,truncate'))
  and (select count(*) from pg_trigger where tgrelid='public.stock_cart_lines'::regclass
           and tgfoid='public.broadcast_table_changes()'::regprocedure and tgenabled='O'
           and tgname in ('table_changes_broadcast_insert','table_changes_broadcast_update'))=2
  and (select count(*) from pg_index where indrelid='public.stock_cart_lines'::regclass
           and indisunique and indisvalid and not indisprimary)=3
  and exists (select from public.workshop_backup_policy_internal()
               where table_name='stock_cart_lines' and disposition='exclude')
  and exists (select from pg_attribute where attrelid='public.stock_need_asks'::regclass
               and attname='product_id' and not attnotnull and not attisdropped)
  and exists (select from pg_attribute where attrelid='public.stock_need_asks'::regclass
               and attname='paid_order_ref' and not attisdropped)
  then 1 else 0 end as cart_storage_and_notifications;

select 1 / case when
  public.stock_cart_variant_internal('{"variant_key":"sku:101"}','sku:101',null)
  and not public.stock_cart_variant_internal('{"variant_key":"sku:101","variant":"160 mm"}','sku:102','160 mm')
  and not public.stock_cart_ali_internal('https://aliexpress.com.example.invalid/',null)
  then 1 else 0 end as exact_option;
