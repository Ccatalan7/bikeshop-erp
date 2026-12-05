-- Un reporte que llega por WhatsApp (20261205110000): nace en revisión a
-- nombre de la sesión que lo abre, a nombre de quien escribió, y sólo con la
-- credencial de la base.
begin;

select no_plan();

select has_function('private', 'problem_report_open_from_whatsapp_v1',
  array['uuid','uuid','text','text','text','text','integer'],
  'the Mac session can open a WhatsApp report');
select ok(
  not has_function_privilege('authenticated',
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)', 'EXECUTE'),
  'only the database credential opens a WhatsApp report');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('a1890000-0000-4000-8000-000000000001', 'WhatsApp report tenant',
   'owner-wa@example.invalid', 'America/Santiago'),
  ('a1890000-0000-4000-8000-000000000002', 'Other tenant',
   'owner-other-wa@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('a1890000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'coworker-wa@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('a1890000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'stranger-wa@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('a1890000-0000-4000-8000-000000000011', 'a1890000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb),
  ('a1890000-0000-4000-8000-000000000012', 'a1890000-0000-4000-8000-000000000002', 'admin', '{}'::jsonb);

create temp table wa_first(payload jsonb);
create temp table wa_second(payload jsonb);
insert into wa_first select private.problem_report_open_from_whatsapp_v1(
  'a1890000-0000-4000-8000-000000000001', 'a1890000-0000-4000-8000-000000000011',
  'broken', 'No guarda el diagnóstico', 'Al guardar el diagnóstico de la bici se queda pegado y no avanza.',
  'mac-whatsapp', 180);
insert into wa_second select private.problem_report_open_from_whatsapp_v1(
  'a1890000-0000-4000-8000-000000000001', 'a1890000-0000-4000-8000-000000000011',
  'data_mismatch', 'La caja no cuadra', 'La caja de hoy dice un total distinto al de las ventas.',
  'mac-whatsapp', 60);

select is((select status from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  'in_review', 'a WhatsApp report starts in review, so the usual watcher does not take it twice');
select is((select claimed_by || ' ' || attempts from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  'mac-whatsapp 1', 'it belongs to the session that opened it, as its first attempt');
select ok((select lease_expires_at between now() + interval '179 minutes' and now() + interval '181 minutes'
             from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  'it has the lease the session asked for');
select is((select reported_by::text from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  'a1890000-0000-4000-8000-000000000011', 'it is reported in the name of who wrote');
select is((select context from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  '{"screen": "WhatsApp"}'::jsonb, 'Reportes shows it as coming from WhatsApp');
select is((select jsonb_path_query_array(timeline, '$[*].kind') from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  '["agreed", "claimed"]'::jsonb, 'the timeline says it arrived and that Claude took it');
select is((select timeline->0->>'text' from public.problem_reports
            where id = (select (payload->>'id')::uuid from wa_first)),
  'Llegó por WhatsApp', 'the first step names the channel');
select is((select (payload->>'reportNo')::int from wa_second)
          - (select (payload->>'reportNo')::int from wa_first),
  1, 'WhatsApp reports share the shop numbering');

select throws_ok($$
  select private.problem_report_open_from_whatsapp_v1(
    'a1890000-0000-4000-8000-000000000001', 'a1890000-0000-4000-8000-000000000012',
    'broken', 'Algo falla', 'Una persona de otro taller no puede reportar aquí.', 'mac-whatsapp', 180)
$$, '42501', 'Reporter is not part of this shop', 'someone from another shop cannot be the reporter');
select throws_ok($$
  select private.problem_report_open_from_whatsapp_v1(
    'a1890000-0000-4000-8000-000000000001', 'a1890000-0000-4000-8000-000000000011',
    'urgent', 'Algo falla', 'Un tipo que no existe no se acepta.', 'mac-whatsapp', 180)
$$, '22023', 'Invalid WhatsApp report', 'an unknown kind is refused');
select throws_ok($$
  select private.problem_report_open_from_whatsapp_v1(
    'a1890000-0000-4000-8000-000000000001', 'a1890000-0000-4000-8000-000000000011',
    'broken', 'Algo falla', 'corto', 'mac-whatsapp', 180)
$$, '22023', 'Invalid WhatsApp report', 'a statement shorter than the table allows is refused');

select * from finish();

rollback;
