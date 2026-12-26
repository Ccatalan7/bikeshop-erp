begin;
select no_plan();

-- «Hoy» y el asistente dejan fuera lo mismo (20261226230000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('5a5c0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Hoy', 'duenio-hoy@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-hoy@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 14) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 14) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{"access_pos": true}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{"access_accounting": true}', true);

create function pg_temp.reaches(p_who integer) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  return (select string_agg(kind, ' ' order by ordinal)
            from unnest(array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'chat_reply']) with ordinality listed(kind, ordinal)
           where public.agent_today_kind_reaches_me_internal(pg_temp.id(1), kind));
end $$;
select is(pg_temp.reaches(11), 'stock_buy web_transfer cash_count freight_pay chat_reply', 'quien administra, todo');
select is(pg_temp.reaches(14), 'stock_buy web_transfer cash_count freight_pay chat_reply', 'con acceso contable, también');
select is(pg_temp.reaches(12), 'cash_count freight_pay chat_reply', 'quien cobra: la caja y el flete, no las compras');
select is(pg_temp.reaches(13), 'chat_reply', 'los demás, lo del taller');

select * from finish();
rollback;
