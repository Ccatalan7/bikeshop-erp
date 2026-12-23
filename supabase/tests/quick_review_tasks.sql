-- 20261222012000. Una tarea por bici, incluso antes de anotar la primera marca.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is(public.quick_review_progress_internal(v.request, '{}')->>'total', '0',
          'pedido directo sin tarea: ' || v.request)
  from (values ('Una cámara'), ('Cadena'), ('Cambio de cadena'), ('Regulación de frenos'),
               ('Mantención de maza y regulación de frenos'), ('Limpieza de transmisión'),
               ('Mantención general'), ('Guardar bici hasta mañana'), ('No requiere revisión'),
               ('Cambiar cadena sin diagnóstico'), ('Freno ya revisado')) v(request);
select is(public.quick_review_progress_internal(E' \n\t ', null)->>'total', '3',
          'sin pedido toca la rutina de tres partes');
select is(public.quick_review_progress_internal('Cambio de cámara trasera.', '{}')->>'total',
  '0','Ingreso A · Faucon, la cámara sigue derecho');
-- Una queja no dice la causa: se mira lo mismo que en una bici sin pedido.
select is(public.quick_review_progress_internal(v.request, '{}')->>'kind', 'routine', 'queja: ' || v.request)
  from (values ('Frena poco y suena al pedalear'), ('Los cambios no entran bien'), ('SALTOS EN TRANSMISIÓN'), ('suena la cadena + cambio de cámara'),
               ('Crujido proveniente del pedaleo. Aparece con torque alto.'), ('rueda chueca'), ('pierde líquido'), ('la cadena se sale'),
               ('Cambio de pastillas, y un crujido en el motor')) v(request);
select is((select string_agg(p->>'key', ' ' order by n) from jsonb_array_elements(
    public.quick_review_progress_internal('frena poco', '{}')->'parts') with ordinality x(p, n)), 'drive brake wheel tire', 'y pregunta los tres sistemas y los neumáticos');
-- Con el trabajo pedido no hace falta: ya se sabe qué hacer.
select is(public.quick_review_progress_internal(v.request, '{}')->>'kind', 'direct', 'pedido: ' || v.request)
  from (values ('cambiar pedal suelto'), ('centrar rueda doblada'), ('regular cambios que saltan'), ('cámaras pinchadas'), ('mantención general'),
               ('reajustar frenos y pernos sueltos'), ('reposición de rayo trasero'), ('Cambio de maza en mal estado')) v(request);
select is(public.quick_review_progress_internal('Revisar frenos, suenan', '{}')->>'kind', 'specific', 'quien pide revisar algo sigue recibiendo eso');
select ok(not has_function_privilege('authenticated', 'public.request_is_a_complaint_internal(text)', 'execute'), 'leer una queja es cosa de la base');
select ok(public.quick_review_progress_internal(
  'Revisión de maza trasera por juego. Revisión de freno delantero.', '{}')
  @> '{"kind":"specific","total":2,"parts":[{"key":"hub","missing_sides":["front","rear"]},
        {"key":"brake","missing_sides":["front","rear"]}]}',
  'Ingreso B · Bianchi, sólo mazas y frenos, se anotan ambos lados');
select is(public.quick_review_progress_internal('Diagnóstico completo.', '{}')->>'missing',
  '6','Ingreso C · Scott, las seis partes');
select is(public.quick_review_progress_internal('Cambio de cámara + diagnóstico completo', '{}')->>'missing',
          '6', 'el diagnóstico pedido además de una cámara sí abre revisión');
select ok(public.quick_review_progress_internal(v.request, '{}')
          @> '{"kind":"specific","total":1,"parts":[{"key":"brake"}]}',
          'sólo la parte pedida para diagnóstico: ' || v.request)
  from (values ('Una cadena + revisar frenos'), ('Revisar frenos + una cadena'),
               (E'Cadena\nRevisar frenos'), ('Cadena y revisar frenos'),
               ('Sin revisión de maza + revisar frenos')) v(request);

create function pg_temp.partial_sheet() returns jsonb language sql immutable as $$
  select '{"drivetrain":{"chain_lubrication_status":"dirty","chain_wear_percent":75},
           "front_brake":{"symptom_keys":["none"]},"rear_brake":{"symptom_keys":["low_power","rubbing"]},
           "front_wheel":{"rim_condition":"ok"},"rear_wheel":{"spoke_condition":"uneven"}}'::jsonb
$$;
select ok(public.quick_review_progress_internal('Diagnóstico completo', pg_temp.partial_sheet())
          @> '{"kind":"full","missing":2,"total":6,"parts":[{"key":"gears","done":false},{"key":"shift","done":false}]}',
          'XC 270: faltan 2 de 6, piñones y cambios. Dos síntomas en un freno cuentan una vez');
-- Los neumáticos se preguntan, pero no dejan pendiente lo que una app anterior no sabe mostrar (20261223140000).
select is((select string_agg(p->>'key', ' ' order by n) from jsonb_array_elements(public.quick_review_progress_internal(null, '{}')->'parts') with ordinality x(p, n)),
          'drive brake wheel tire', 'la rutina pregunta también por los neumáticos');
select is((select concat_ws(' ', p->>'kind', p->>'total', p->>'missing') from public.quick_review_progress_internal('Revisar neumáticos', '{"front_wheel":{"tire_condition":"worn"}}') p),
          'specific 1 1', 'pedidos, sí cuentan: falta un lado');
select is(public.quick_review_progress_internal('Revisar neumáticos', '{"front_wheel":{"tire_condition":"worn"},"rear_wheel":{"tire_condition":"ok"}}')->>'missing', '0', 'y con los dos lados quedan');
select is(public.quick_review_progress_internal('Revisar neumáticos', '{"front_wheel":{"tube_condition":"flat"},"rear_wheel":{"tire_condition":"ok"}}')->>'missing', '0', 'uno pinchado ya se miró');
select is((select string_agg((p->>'done') || (p->>'missing_sides'), ' ') from jsonb_array_elements(public.quick_review_progress_internal('Revisar frenos', '{"front_brake":{"pad_wear_percent":60},"rear_brake":{"pad_wear_percent":20}}')->'parts') p),
          'false["rear"]', 'un freno gastado ya se miró; unas pastillas buenas no dicen cómo frena');
select is(public.quick_review_progress_internal(null, pg_temp.partial_sheet())->>'missing', '0',
          'la misma hoja termina una rutina');
select is(public.quick_review_progress_internal('Revisión completa',
          '{"drivetrain":{"chain_lubrication_status":"unknown","chain_wear_percent":"","cable_condition":"ok"},
            "front_brake":{"symptom_keys":[]},"rear_brake":{"symptom_keys":["none"]}}')->>'missing',
          '6', 'vacío y desconocido no son una marca. Una piola buena tampoco confirma los cambios');
select ok(public.quick_review_progress_internal('Revisión de mazas, ruedas y frenos',
          '{"front_brake":{"symptom_keys":["none"]},"rear_wheel":{"rim_condition":"ok","hub_bearing_condition":"play"}}')
          @> '{"total":3,"missing":3,"parts":[{"key":"brake","missing_sides":["rear"]},
                {"key":"wheel","missing_sides":["front"]},{"key":"hub","missing_sides":["front"]}]}',
          'cada pareja identifica el lado pendiente');
select is(public.quick_review_progress_internal('Revisar maza trasera',
          '{"front_wheel":{"hub_bearing_condition":"ok"},"rear_wheel":{"hub_bearing_condition":"rough"}}')->>'missing',
          '0', 'la maza se completa con las dos marcas');
select is(public.quick_review_progress_internal('Revisar cambios', jsonb_build_object('drivetrain', v.mark))->>'missing',
          '0', 'la marca de cambios cuenta: ' || v.mark::text)
  from (values ('{"shifting_condition":"ok"}'::jsonb), ('{"rear_derailleur_condition":"attention"}'),
               ('{"cable_condition":"high_friction"}'), ('{"cable_condition":"frayed"}')) v(mark);
select is(public.quick_review_progress_internal('Revisión de cadena',
          '{"drivetrain":{"chain_wear_band":"below_50"}}')->>'missing', '0', 'el intervalo acredita revisión');

select throws_ok($$ select * from public.quick_review_today_v1() $$, '42501', 'agent_today_forbidden',
                 'no hay lectura sin sesión');
select ok(not has_function_privilege('authenticated', 'public.quick_review_progress_internal(text,jsonb)', 'EXECUTE')
      and not has_function_privilege('anon', 'public.quick_review_today_v1()', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.quick_review_today_v1()', 'EXECUTE'),
      'sólo se expone la lectura del equipo');

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('a1710000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.id(n), 'Taller ' || n, 'rapida' || n || '@example.invalid', 'America/Santiago', true
  from generate_series(1, 2) n;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(3), 'authenticated', 'authenticated', 'meson-rapida@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(3);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.id(3), pg_temp.id(1), 'admin', '{}', true);

-- Sólo datos de entrada, sin automatizaciones ni avisos.
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, employee_number, first_name, last_name, job_title, user_id, status) values
  (pg_temp.id(4), pg_temp.id(1), 'RR-01', 'Mecánico', 'Local', 'Mecánico', null, 'active'),
  (pg_temp.id(5), pg_temp.id(2), 'RR-02', 'Otra', 'Persona', 'Mecánico', null, 'active');
insert into public.customers (id, tenant_id, name, is_active)
select pg_temp.id(n+10), pg_temp.id(n), 'Persona ' || n, true from generate_series(1,2) n;
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n+20), pg_temp.id(t), pg_temp.id(t+10), 'Marca', 'Modelo ' || n, '29'
  from (values (1,1),(2,1),(3,1),(4,2),(5,1),(6,1),(7,1)) v(n,t);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind,
  intake_kind, quotation_status, quotation_valid_until, status, client_request, total_cost, arrival_date)
select pg_temp.id(n+30), pg_temp.id(t), 'PG-RAP-' || n, pg_temp.id(t+10), pg_temp.id(n+20),
       'quotation', 'quotation', intake, 'pending', now() + interval '7 days', stage, 'Diagnóstico completo',
       0, now() - interval '2 days'
  from (values (1,1,'bike','DIAGNOSTICO'), (4,2,'bike','PENDIENTE'),
               (5,1,'component','PENDIENTE'), (6,1,'bike','FINALIZADO'), (7,1,'bike','DIAGNOSTICO')) v(n,t,intake,stage);
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index, work_requested, diagnosis_sheet_data)
select pg_temp.id(40+n), b.tenant_id, pg_temp.id(case when n <= 3 then 31 else 30+n end), b.id, n,
       case n when 2 then 'Cambio de cámara' when 3 then 'Revisar maza' end,
       case n when 1 then pg_temp.partial_sheet() else '{}'::jsonb end
  from generate_series(1,7) n join public.bikes b on b.id = pg_temp.id(n+20);
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, first_sent_at, last_sent_at, source)
values (pg_temp.id(1), pg_temp.id(37), 1, 900, now(), now(), 'historia');
set local session_replication_role = origin;

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(3))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(3)::text, true);
select is((select count(*) from public.quick_review_today_v1()), 0::bigint, 'sin activar, nada llega a Hoy');
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'quick_review', 'on'), (pg_temp.id(1), 'shop_quick_reviewer', pg_temp.id(5)::text)
on conflict (tenant_id, key) do update set value = excluded.value;
select is((select array_agg(job_bike_id order by job_bike_id) from public.quick_review_today_v1()),
          array[pg_temp.id(41),pg_temp.id(43)], 'dos bicis del mismo trabajo; sin pedido directo, vecino, componente, cierre ni enviado');
select is((select count(reviewer_id) from public.quick_review_today_v1()), 0::bigint,
          'la ficha del otro taller no se muestra, las tareas siguen');
update public.company_settings set value = pg_temp.id(4)::text where tenant_id = pg_temp.id(1) and key = 'shop_quick_reviewer';
select is((select reviewer_name || ' ' || (progress->>'missing') from public.quick_review_today_v1()
            where job_bike_id = pg_temp.id(41)), 'Mecánico 2', 'revisa la persona configurada aunque no tenga cuenta');
update public.mechanic_job_bikes set diagnosis_sheet_data = jsonb_set(diagnosis_sheet_data, '{drivetrain}',
  diagnosis_sheet_data->'drivetrain' || '{"cassette_condition":"ok","shifting_condition":"ok"}')
  where id = pg_temp.id(41);
select is((select array_agg(job_bike_id) from public.quick_review_today_v1()), array[pg_temp.id(43)],
          'terminar saca sólo esa bici de Hoy');
update public.mechanic_job_bikes set diagnosis_sheet_data = diagnosis_sheet_data #- '{drivetrain,shifting_condition}'
  where id = pg_temp.id(41);
select is((select arrived_at from public.quick_review_today_v1()
            where job_bike_id = pg_temp.id(41) and progress->>'missing' = '1'), now() - interval '2 days',
          'deshacer la última respuesta devuelve la tarea con sus dos días de espera');
select * from finish();
rollback;
