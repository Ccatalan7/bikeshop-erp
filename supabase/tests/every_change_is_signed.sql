-- Cada cambio queda firmado por la base (20261231161000). Datos sintéticos, con rollback.
--   * Una fila por cada autor posible y por cada camino: su cuenta, la puerta, la firma puesta a mano, nadie.
--   * Un permiso prestado dentro de la base no es una firma.
--   * Nadie escribe una firma desde afuera, y una firma no se reescribe.
--   * Una firma que falla no detiene el cambio.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('f12a0000-0000-4000-8000-000000000001', 'Taller Firma', 'firma@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('f12a0000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'f' || n || '@example.invalid', '', now(),
       case when n = '91' then '{"account_type": "erp_staff"}'::jsonb else '{}'::jsonb end, '{}', now(), now()
  from unnest(array['91', '92', '93']) n;
delete from public.user_profiles where user_id::text like 'f12a0000-%';

create function pg_temp.t() returns uuid language sql immutable as $$ select 'f12a0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.id(n text) returns uuid language sql immutable as $$ select ('f12a0000-0000-4000-8000-000000000' || n)::uuid $$;
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.id('201'), pg_temp.t(), 'Marta', 'Ejemplo'), (pg_temp.id('202'), pg_temp.t(), 'Portal', 'Ejemplo');
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.id('091'), pg_temp.t(), pg_temp.id('201'), 'admin', '{}', true);
insert into public.employee_portal_accounts (tenant_id, employee_id, auth_user_id, username, login_email, is_active) values
  (pg_temp.t(), pg_temp.id('202'), pg_temp.id('092'), 'portal', 'portal@example.invalid', true);
insert into public.customers (id, tenant_id, name, is_active, auth_user_id) values
  (pg_temp.id('301'), pg_temp.t(), 'Cliente Ejemplo', true, pg_temp.id('093'));
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, client_request) values
  (pg_temp.id('401'), pg_temp.t(), 'FIRMA-1', pg_temp.id('301'), 'service', 'PENDIENTE', 'Revisión');
-- Una fila de antes: sin firma.
insert into public.mechanic_job_timeline (id, tenant_id, job_id, event_type, new_value) values
  (pg_temp.id('501'), pg_temp.t(), pg_temp.id('401'), 'created', 'antes');
set local session_replication_role = origin;

-- Entrar por una puerta, con un permiso de verdad (con vencimiento) o prestado (sin él).
create function pg_temp.entra(p_user text, p_door text default null, p_role text default 'authenticated', p_real boolean default true)
returns void language sql as $$
  select set_config('request.path', coalesce('/rpc/' || p_door, ''), true),
         set_config('vinabike.change_actor', '', true),
         set_config('request.jwt.claims', case when p_user is null and p_role is null then ''
           else jsonb_strip_nulls(jsonb_build_object('sub', pg_temp.id(p_user), 'role', p_role,
                                    'exp', case when p_real then 4102444800 end))::text end, true) $$;
create function pg_temp.anota() returns jsonb language sql as $$
  insert into public.mechanic_job_timeline (tenant_id, job_id, event_type, new_value)
  values (pg_temp.t(), pg_temp.id('401'), 'note_added', 'x') returning change_actor $$;
create function pg_temp.firma() returns text language sql as $$
  select coalesce(a->>'kind', '-') || '/' || coalesce(a->>'source', '-') || coalesce(' ' || (a->>'name'), '')
         || coalesce(' puerta:' || (a->>'door'), '') || case when (a->>'auto')::boolean then ' solo' else '' end
    from (select pg_temp.anota() as a) x $$;

select is((select change_actor from public.mechanic_job_timeline where id = pg_temp.id('501')), null, 'lo de antes queda sin firma');

-- La persona.
select pg_temp.entra('091', 'un_comando_cualquiera');
select is(pg_temp.firma(), 'person/app Marta Ejemplo', 'con su cuenta firma ella, con su nombre');
select pg_temp.entra('092');
select is(pg_temp.firma(), 'person/app Portal Ejemplo', 'quien trabaja desde el portal también tiene nombre');
select pg_temp.entra('091', 'chat_review_action_command_v1');
select is(pg_temp.firma(), 'person/proposal Marta Ejemplo', 'aceptar lo que propuso Claude lo firma quien aceptó');
select pg_temp.entra('091', 'assistant_apply_approval_v2');
select is(pg_temp.firma(), 'person/assistant Marta Ejemplo', 'lo que confirma en el asistente también es suyo');

-- Desde qué aparato.
select pg_temp.entra('091');
select set_config('request.headers', '{"x-client-info": "supabase-flutter/2.18.3; platform=macOS; platform-version=1; runtime=dart", "user-agent": "Dart/3.9 (dart:io)"}', true);
select is(pg_temp.anota()->>'on', 'macos', 'la app dice en qué equipo corre');
select set_config('request.headers', '{"x-client-info": "supabase-flutter/2.18.3; runtime=dart", "user-agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)"}', true);
select is(pg_temp.anota()->>'on', 'web_phone', 'en el navegador de un teléfono, el navegador');
select set_config('request.headers', '', true);
select is(pg_temp.anota()->>'on', null, 'sin cabeceras no se sabe');

-- Las puertas.
select pg_temp.entra(null, 'finish_chat_review', 'service_role');
select is(pg_temp.firma(), 'claude/chat', 'lo que se decide leyendo un chat lo firma Claude');
select pg_temp.entra(null, 'apply_whatsapp_job_action', 'service_role');
select is(pg_temp.firma(), 'customer/whatsapp', 'el botón lo firma el cliente');
select pg_temp.entra(null, 'sign_job_reception_by_link_v1', 'anon');
select is(pg_temp.firma(), 'customer/link', 'el enlace, también');
select pg_temp.entra(null, 'store_aliexpress_reading', 'service_role');
select is(pg_temp.firma(), 'supplier/portal', 'lo que dice el portal es del proveedor');
select pg_temp.entra(null, 'finish_online_transfer_receipt_v1', 'service_role');
select is(pg_temp.firma(), 'system/bank', 'el aviso del banco es del banco');
select pg_temp.entra(null, 'algo_nuevo', 'service_role');
select is(pg_temp.firma(), 'system/function puerta:algo_nuevo', 'una puerta que no está en la lista queda anotada, sin autor');
select pg_temp.entra(null, 'chat_review_action_command_v1', 'service_role');
select is(pg_temp.firma(), 'system/function puerta:chat_review_action_command_v1', 'una puerta de personas sin persona no inventa una');
select pg_temp.entra('093', 'pedir_algo');
select is(pg_temp.firma(), 'customer/account', 'con su cuenta de la tienda firma el cliente');

-- El permiso prestado.
select pg_temp.entra('091', null, 'authenticated', false);
select is(pg_temp.firma(), 'system/rule', 'una función que se presta la cuenta de alguien no firma por esa persona');
select pg_temp.entra('091', 'finish_chat_after_hours', 'authenticated', false);
select is(pg_temp.firma(), 'claude/after_hours', 'aunque adentro se preste una cuenta, la puerta dice quién fue');

-- Nadie.
select pg_temp.entra(null, null, null);
set local application_name = 'pg_cron';
select is(pg_temp.firma(), 'system/clock', 'un reloj es un reloj');
set local application_name = 'Supavisor';
select is(pg_temp.firma(), 'claude/maintenance', 'un arreglo por los guiones del repositorio es de Claude');

-- La firma a mano gana sobre la puerta, y se repone.
select pg_temp.entra(null, 'finish_chat_review', 'service_role');
select is(public.change_sign_internal('person', 'app', 'mensaje', pg_temp.id('091')), '', 'devuelve la firma que había');
select is(pg_temp.firma(), 'person/app Marta Ejemplo', 'firma quien se indicó');
select is(pg_temp.anota()->>'ref', 'mensaje', 'con su referencia');
select public.change_sign_back_internal('');
select is(pg_temp.firma(), 'claude/chat', 'repuesta la anterior, vuelve la puerta');
select is(public.change_sign_internal('marciano'), '', 'un autor que no existe no cambia nada');
select is(pg_temp.firma(), 'claude/chat', 'y sigue la firma de antes');
select public.change_sign_internal('system', 'rule', 'claude_act_undone_twice');
select is(pg_temp.firma(), 'system/rule', 'una regla puede firmar dentro de otra puerta');

-- Lo que se movió solo.
select pg_temp.entra(null, 'apply_whatsapp_job_action', 'service_role');
select set_config('vinabike.job_step_source', 'accion', true);
select is(pg_temp.firma(), 'customer/whatsapp solo', 'la consecuencia dice que se movió sola');
select set_config('vinabike.job_step_source', '', true);

-- Una operación, una historia.
select ok((select (pg_temp.anota()->>'tx') = (pg_temp.anota()->>'tx')), 'lo que se hace de una vez lleva la misma operación');

-- Un respaldo trae sus firmas.
select pg_temp.entra('091', 'restore_backup_merge');
select is(pg_temp.anota(), null, 'restaurar no firma lo restaurado');

-- Nadie la escribe desde afuera ni la reescribe.
select pg_temp.entra('091');
set local role authenticated;
insert into public.mechanic_job_timeline (tenant_id, job_id, event_type, new_value, change_actor)
values (pg_temp.t(), pg_temp.id('401'), 'note_added', 'falsa', '{"kind": "claude", "source": "chat"}');
select is((select (change_actor->>'kind') || ' ' || (change_actor->>'name') from public.mechanic_job_timeline
            where new_value = 'falsa' and job_id = pg_temp.id('401')), 'person Marta Ejemplo', 'una firma inventada se cambia por la de verdad');
update public.mechanic_job_timeline set change_actor = '{"kind": "claude"}' where new_value = 'falsa' and job_id = pg_temp.id('401');
reset role;
select is((select change_actor->>'kind' from public.mechanic_job_timeline where new_value = 'falsa' and job_id = pg_temp.id('401')), 'person', 'una firma no se reescribe');
set local role authenticated;
select throws_ok($$ select public.change_sign_internal('claude') $$, '42501', null, 'nadie firma a mano desde afuera');
reset role;

-- Un dato ilegible no detiene el cambio.
select set_config('request.jwt.claims', '{"sub": "no-es-un-id", "exp": 1, "role": "authenticated"}', true);
select is(pg_temp.anota(), null, 'si la firma falla, el cambio pasa sin firma');
select set_config('request.jwt.claims', '{}', true), set_config('vinabike.change_actor', '{esto no es json', true);
select is(pg_temp.anota(), null, 'ni con una firma puesta a mano que no se puede leer');
select set_config('vinabike.change_actor', '', true);

-- El interruptor.
select pg_temp.entra('091');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'change_sign_mode', 'off');
select is(pg_temp.anota(), null, 'apagada, no firma');
update public.company_settings set value = 'on' where tenant_id = pg_temp.t() and key = 'change_sign_mode';
select is(pg_temp.firma(), 'person/app Marta Ejemplo', 'encendida, vuelve a firmar');
delete from public.company_settings where tenant_id = pg_temp.t() and key = 'change_sign_mode';

-- Un guardado repetido y un reverso no firman por quien no fue. Con el comando de siempre: Marta termina el trabajo;
-- el mismo guardado llega otra vez desde la cuenta de Nora; Nora deshace.
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values (pg_temp.id('204'), pg_temp.t(), 'Nora', 'Ejemplo');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id('094'), 'authenticated', 'authenticated', 'f94@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.id('094'), pg_temp.t(), pg_temp.id('204'), 'admin', '{}', true);
set local session_replication_role = origin;
create function pg_temp.estado(p_code text) returns uuid language sql stable as $$
  select id from public.job_statuses where tenant_id = pg_temp.t() and code = p_code $$;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, client_request, status, status_id) values
  (pg_temp.id('402'), pg_temp.t(), 'FIRMA-2', pg_temp.id('301'), 'Mantención', 'PENDIENTE', pg_temp.estado('PENDIENTE'));
create function pg_temp.mueve(p_to text, p_key text, p_undoes uuid default null) returns jsonb language sql as $$
  select public.transition_mechanic_job_status_v2(pg_temp.id('402'), pg_temp.estado(p_to), p_key, null, null, p_undoes) $$;
create function pg_temp.pasos() returns text language sql stable as $$
  select string_agg(t.from_status || '→' || t.to_status || ' ' || coalesce(split_part(t.change_actor->>'name', ' ', 1), '-'), ', ' order by t.created_at, t.occurred_at)
    from public.mechanic_job_status_transitions t where t.job_id = pg_temp.id('402') and t.from_status is not null $$;
select pg_temp.entra('091', 'transition_mechanic_job_status_v2');
create temp table movido on commit drop as select pg_temp.mueve('EN_CURSO', 'firma-paso-1') as r;
select is(pg_temp.pasos(), 'PENDIENTE→EN_CURSO Marta', 'el cambio es de quien lo hizo');
select pg_temp.entra('094', 'transition_mechanic_job_status_v2');
select is((pg_temp.mueve('EN_CURSO', 'firma-paso-1')->>'replay')::boolean, true, 'el mismo guardado, otra vez');
select is(pg_temp.pasos(), 'PENDIENTE→EN_CURSO Marta', 'repetirlo no le cambia el autor ni agrega otro');
select ok(pg_temp.mueve('PENDIENTE', 'firma-paso-2', (select (r->>'transition_id')::uuid from movido)) is not null, 'otra persona lo deshace');
select is(pg_temp.pasos(), 'PENDIENTE→EN_CURSO Marta, EN_CURSO→PENDIENTE Nora', 'el reverso es de quien deshizo; lo deshecho sigue siendo de quien lo hizo');

-- El camino entero: el cliente aprueba y el trabajo se mueve.
select pg_temp.entra(null, 'apply_whatsapp_job_action', 'service_role');
select set_config('vinabike.job_step', 'approve', true), set_config('vinabike.job_step_source', 'accion', true);
update public.mechanic_jobs set status = 'EN_CURSO' where id = pg_temp.id('401');
select set_config('vinabike.job_step', '', true), set_config('vinabike.job_step_source', '', true);
select is((select string_agg(distinct (change_actor->>'kind') || '/' || (change_actor->>'source') || ' ' || coalesce(change_actor->>'auto', ''), ',')
             from public.mechanic_job_status_transitions where job_id = pg_temp.id('401')), 'customer/whatsapp true', 'el estado que se movió solo dice por quién');

-- Todas las historias firman.
select is((select string_agg(t.name, ', ') from unnest(array['mechanic_job_timeline', 'mechanic_job_status_transitions',
    'mechanic_job_approvals', 'mechanic_job_declined_items', 'mechanic_job_delivery_events', 'mechanic_job_mode_events',
    'mechanic_job_quote_versions', 'smart_task_events', 'supplier_order_events', 'inventory_accounting_operations',
    'product_price_changes', 'workshop_customer_notices', 'chat_review_actions', 'supplier_dues', 'bike_events']) t(name)
   where not exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.' || t.name) and g.tgname = 'zz_sign_change' and g.tgenabled = 'O')),
  null, 'ninguna historia se quedó sin firma');

select * from finish();
rollback;
