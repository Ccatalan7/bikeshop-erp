-- 20261219060000 y 20261219062000. La cuota pertenece a bloques de reloj, no a una espera fija.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants(id, shop_name, owner_email)
values ('e6000000-0000-4000-8000-000000000001', 'Taller', 'quota@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('e6000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated',
  'quota-staff@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'e6000000-0000-4000-8000-000000000002';
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values ('e6000000-0000-4000-8000-000000000002', 'e6000000-0000-4000-8000-000000000001',
  'admin', '{}', true);
select set_config('request.jwt.claims',
  '{"sub":"e6000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'e6000000-0000-4000-8000-000000000002', true);

-- Cada prueba prepara y pide en una sola sentencia, incluso al cambiar de bloque.
create function pg_temp.admission(personal integer default null, shared integer default null)
returns text language plpgsql as $$
declare
  shop uuid := 'e6000000-0000-4000-8000-000000000001';
  actor uuid := 'e6000000-0000-4000-8000-000000000002';
  detail text;
begin
  insert into public.assistant_quota_buckets (
    tenant_id, scope, scope_id, period, window_started_at, request_count
  )
  select shop, bucket.kind, bucket.id, 'five_minutes',
         to_timestamp(floor(extract(epoch from statement_timestamp()) / 300) * 300), bucket.used
    from (values ('user', actor, personal), ('tenant', shop, shared)) bucket(kind, id, used)
   where bucket.used is not null
  on conflict (tenant_id, scope, scope_id, period, window_started_at)
    do update set request_count = excluded.request_count;
  set local role authenticated;
  begin
    perform public.assistant_begin_run_v1(gen_random_uuid(), repeat('a', 64), 'Pregunta', 'fast');
    detail := 'accepted';
  exception when sqlstate 'P0001' then
    get stacked diagnostics detail = pg_exception_detail;
    detail := sqlerrm || '|' || coalesce(detail, '');
  end;
  reset role;
  return detail;
end
$$;

select is(pg_temp.admission(20, 29), 'Assistant request quota exceeded|retry_at=' ||
  ((floor(extract(epoch from statement_timestamp()) / 300) + 1) * 300)::bigint,
  'la pregunta personal 21 recibe la hora exacta del siguiente bloque');
delete from public.assistant_quota_buckets where tenant_id = 'e6000000-0000-4000-8000-000000000001';
select is(pg_temp.admission(19, 30), 'Assistant tenant quota exceeded|retry_at=' ||
  ((floor(extract(epoch from statement_timestamp()) / 300) + 1) * 300)::bigint,
  'la pregunta 31 del taller recibe la misma hora de reinicio');
select is((select count(*) from public.assistant_runs
  where tenant_id = 'e6000000-0000-4000-8000-000000000001'), 0::bigint,
  'ningún rechazo inicia una respuesta');
update public.assistant_quota_buckets set window_started_at = window_started_at - interval '5 minutes'
where tenant_id = 'e6000000-0000-4000-8000-000000000001';
select is(pg_temp.admission(), 'accepted', 'el bloque anterior ya no impide preguntar');
select is(pg_temp.admission(19, 29), 'accepted',
  'se admiten la pregunta 20 de la persona y la 30 del taller, incluso como segunda simultánea');
select is((select max(request_count) from public.assistant_quota_buckets
  where tenant_id = 'e6000000-0000-4000-8000-000000000001' and period = 'five_minutes'
    and scope = 'user'), 20, 'la última pregunta permitida consume su cupo personal');
select is(pg_temp.admission(), 'Assistant user concurrency limit reached|',
  'la concurrencia no anuncia una hora fija');
select * from finish();
rollback;
