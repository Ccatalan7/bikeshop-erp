-- Vuelve a las reglas de octubre de 2025. Úsese sólo si alguien del taller no puede guardar una foto, y por el
-- rato que tome arreglar la regla: ver R-377.
begin;
set local lock_timeout = '3s';
drop policy if exists "vinabike-assets read" on storage.objects;
drop policy if exists "vinabike-assets insert" on storage.objects;
drop policy if exists "vinabike-assets update" on storage.objects;
drop policy if exists "vinabike-assets delete" on storage.objects;
-- Aun volviendo atrás, sólo con cuenta activa en un taller.
create policy "vinabike-assets read" on storage.objects for select to authenticated using (bucket_id = 'vinabike-assets' and (select public.user_tenant_id()) is not null);
create policy "vinabike-assets insert" on storage.objects for insert to authenticated with check (bucket_id = 'vinabike-assets' and (select public.user_tenant_id()) is not null);
create policy "vinabike-assets update" on storage.objects for update to authenticated using (bucket_id = 'vinabike-assets' and (select public.user_tenant_id()) is not null) with check (bucket_id = 'vinabike-assets' and (select public.user_tenant_id()) is not null);
create policy "vinabike-assets delete" on storage.objects for delete to authenticated using (bucket_id = 'vinabike-assets' and (select public.user_tenant_id()) is not null);
drop policy if exists bug_screenshots_select on storage.objects;
drop policy if exists bug_screenshots_insert on storage.objects;
drop policy if exists bug_screenshots_delete on storage.objects;
create policy bug_screenshots_select on storage.objects for select to authenticated using (bucket_id = 'bug-screenshots' and (select public.user_tenant_id()) is not null);
create policy bug_screenshots_insert on storage.objects for insert to authenticated with check (bucket_id = 'bug-screenshots' and (select public.user_tenant_id()) is not null);
create policy bug_screenshots_delete on storage.objects for delete to authenticated using (bucket_id = 'bug-screenshots' and (select public.user_tenant_id()) is not null);
drop function if exists private.photo_names_no_shop(text);
commit;
