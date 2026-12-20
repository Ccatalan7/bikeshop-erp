-- R-129 (2026-12-18): un respaldo devuelve un trabajo aunque ya no esté uno de sus
-- archivos, por la restauración que usa la app (`restore_backup_merge`).
--
-- Lo probaba `restore_backup_missing_images` para la restauración en sitio, que desde
-- `20261218223000` no alcanzan ni la app ni la llave de servicio. La recuperación del
-- taller usa la misma función para los archivos (`backup_rows_without_missing_images`):
-- el trabajo y la bici vuelven sin la URL cuyo archivo falta, con lo omitido en la
-- respuesta, y el respaldo no cambia (si el archivo aparece, restaurar lo trae).
-- Local, un taller sintético, con rollback.
begin;
select no_plan();
do $guard$
begin
  if exists (select 1 from vault.secrets) then
    raise exception 'restore_merge_missing_files: local database only';
  end if;
end;
$guard$;

create function pg_temp.mf(p_suffix text) returns uuid language sql
as $$ select ('e2899200-0000-4000-8000-0000000000' || p_suffix)::uuid $$;
create function pg_temp.url(p_bucket text, p_path text) returns text language sql
as $$ select 'https://ref.supabase.co/storage/v1/object/public/' || p_bucket || '/' || p_path $$;
create function pg_temp.mf_claims(p_user text) returns void language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', pg_temp.mf(p_user), 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', pg_temp.mf(p_user)::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end;
$$;
create temporary table mf_results(label text primary key, result jsonb);
grant all on mf_results to authenticated;
create function pg_temp.mf_backup() returns uuid language sql
as $$ select (result ->> 'backup_id')::uuid from mf_results where label = 'backup' $$;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.tenants(id, shop_name) values (pg_temp.mf('01'), 'Archivos que faltan');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.mf('91'), 'authenticated', 'authenticated', 'mf-admin@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role) values
  (pg_temp.mf('91'), pg_temp.mf('01'), 'admin');

select pg_temp.mf_claims('91');
insert into public.customers(id, tenant_id, name, phone) values
  (pg_temp.mf('10'), pg_temp.mf('01'), 'Cliente de los archivos', '111');

-- Los archivos: todos están cuando se toma el respaldo.
insert into storage.objects(bucket_id, name) values
  ('job-images', pg_temp.mf('01') || '/' || pg_temp.mf('50') || '/presupuesto.pdf'),
  ('job-images', pg_temp.mf('01') || '/' || pg_temp.mf('50') || '/perdida.pdf'),
  ('bike-images', pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/principal.jpg'),
  ('bike-images', pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/lateral.jpg');

insert into public.bikes(id, tenant_id, customer_id, brand, model, image_url, image_urls) values
  (pg_temp.mf('20'), pg_temp.mf('01'), pg_temp.mf('10'), 'Trek', 'Marlin 5',
   pg_temp.url('bike-images', pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/principal.jpg'),
   array[pg_temp.url('bike-images', pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/principal.jpg'),
         pg_temp.url('bike-images', pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/lateral.jpg')]);
insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type, status, image_urls) values
  (pg_temp.mf('50'), pg_temp.mf('01'), pg_temp.mf('10'), pg_temp.mf('20'), 'MF-50', 'service', 'PENDIENTE',
   array[pg_temp.url('job-images', pg_temp.mf('01') || '/' || pg_temp.mf('50') || '/presupuesto.pdf'),
         pg_temp.url('job-images', pg_temp.mf('01') || '/' || pg_temp.mf('50') || '/perdida.pdf'),
         pg_temp.url('vinabike-assets', 'mechanic_jobs/cliente/job_1.jpg')]);

set local role authenticated;
insert into mf_results(label, result)
  select 'backup', public.create_backup(pg_temp.mf('01'), 'Antes de perder archivos', 'manual', null);
reset role;
select ok((select (result ->> 'success')::boolean from mf_results where label = 'backup'),
  'the backup is taken with every file in place');

-- Después faltan dos archivos: un adjunto del trabajo y la foto principal de la bici.
select set_config('storage.allow_delete_query', 'true', true);
delete from storage.objects
 where (bucket_id = 'job-images' and name = pg_temp.mf('01') || '/' || pg_temp.mf('50') || '/perdida.pdf')
    or (bucket_id = 'bike-images' and name = pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/principal.jpg');

-- Y se pierden el trabajo y su bici, sin sus efectos de borrado.
set local session_replication_role = replica;
do $lose$
declare v_table record;
begin
  for v_table in select t.table_name, t.root_column from public.workshop_restore_tables_internal() t
                  where t.policy = 'member' order by t.ord desc loop
    execute format('delete from public.%I where %I = any($1)', v_table.table_name, v_table.root_column)
      using array[pg_temp.mf('50'), pg_temp.mf('20')];
  end loop;
  delete from public.bike_technical_fact_patches where job_id = pg_temp.mf('50') or bike_id = pg_temp.mf('20');
  delete from public.mechanic_jobs where id = pg_temp.mf('50');
  delete from public.bikes where id = pg_temp.mf('20');
end;
$lose$;
set local session_replication_role = origin;
select ok(not exists (select 1 from public.mechanic_jobs where id = pg_temp.mf('50'))
    and not exists (select 1 from public.bikes where id = pg_temp.mf('20')),
  'the job and its bike are lost');

set local role authenticated;
insert into mf_results(label, result)
  select 'preflight', public.restore_backup_merge_preflight(pg_temp.mf_backup(), pg_temp.mf('01'));
insert into mf_results(label, result)
  select 'apply', public.restore_backup_merge(pg_temp.mf_backup(), pg_temp.mf('01'));
reset role;

select ok((select (result ->> 'can_restore')::boolean from mf_results where label = 'preflight'),
  'the preflight offers the recovery although two files are gone');
select is(
  (select jsonb_array_length(result -> 'omitted_attachments') from mf_results where label = 'preflight'),
  3, 'and says beforehand which three file references will be left out');
select ok((select (result ->> 'success')::boolean from mf_results where label = 'apply'),
  'the recovery completes although two files are gone');

select is(
  (select image_urls from public.mechanic_jobs where id = pg_temp.mf('50')),
  array[pg_temp.url('job-images', pg_temp.mf('01') || '/' || pg_temp.mf('50') || '/presupuesto.pdf'),
        pg_temp.url('vinabike-assets', 'mechanic_jobs/cliente/job_1.jpg')],
  'the job comes back with the file that exists and the one in another bucket, without the missing one');
select is(
  (select row(image_url, image_urls)::text from public.bikes where id = pg_temp.mf('20')),
  row(null::text, array[pg_temp.url('bike-images', pg_temp.mf('01') || '/' || pg_temp.mf('20') || '/lateral.jpg')])::text,
  'the bike comes back without the missing main photo, with the other one');

select is(
  (select array_agg((o ->> 'table') || '.' || (o ->> 'field') || ':' || regexp_replace(o ->> 'url', '^.*/', '')
                    order by o ->> 'table', o ->> 'field')
     from mf_results, jsonb_array_elements(result -> 'omitted_attachments') o
    where label = 'apply'),
  array['bikes.image_url:principal.jpg', 'bikes.image_urls:principal.jpg', 'mechanic_jobs.image_urls:perdida.pdf'],
  'the answer names each record, field and file that was left out');

select ok(
  (select string_agg(content::text, ' ') like '%perdida.pdf%' and string_agg(content::text, ' ') like '%principal.jpg%'
     from public.database_backup_parts where backup_id = pg_temp.mf_backup()),
  'the backup itself does not change: if the file comes back, restoring brings it');

select * from finish();
rollback;
