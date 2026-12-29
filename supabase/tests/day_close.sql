-- El reloj, las cifras y los avisos del cierre. Talleres sintéticos,
-- sábado 19, dos turnos y la semana siguiente con el lunes cerrado.
begin;
select no_plan();
create function pg_temp.k(n int) returns uuid language sql immutable as $$
  select ('cc5e0000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.at_local(h text, offset_days int default 0) returns timestamptz language sql stable as $$
  select ((date '2026-12-19'+offset_days)+h::time) at time zone 'America/Santiago'
$$;
create function pg_temp.sign_in(n int) returns void language sql as $$
  select set_config('request.jwt.claim.sub',pg_temp.k(n)::text,true),
         set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.k(n))::text,true)
$$;

-- Interceptar el último paso. No se encola ninguna llamada de red.
create temp table heard(shop uuid, notice uuid);
create or replace function public.ring_erp_notice_internal(p_tenant_id uuid, p_notice_id uuid)
returns void language sql as $$ insert into pg_temp.heard values(p_tenant_id,p_notice_id) $$;

select ok('day_close'=any(public.work_workers_internal()),'el cierre usa el reloj existente');
select ok((select relrowsecurity from pg_class where oid='public.day_closes'::regclass),'la tabla tiene RLS');
select ok(not exists(
    select from unnest(array['anon','authenticated','service_role']) r, unnest(array['SELECT','UPDATE','INSERT','DELETE','TRUNCATE']) priv
     where has_table_privilege(r,'public.day_closes',priv)), 'no se escribe ni se usa el resumen antiguo como cifra actual');
select ok(not has_function_privilege('anon','public.day_close_v1(date)','execute')
       and has_function_privilege('authenticated','public.day_close_v1(date)','execute'),'lectura sólo con sesión');
select ok(not exists(select from pg_proc p, unnest(array['anon','authenticated','service_role']) r
     where p.pronamespace='public'::regnamespace and p.proname like 'day_close%internal'
       and has_function_privilege(r,p.oid,'execute')), 'los auxiliares del trabajador no se exponen');
select ok(exists(select from assistant_runtime.data_calculations_internal_v1()
   where name='day_close_v1' and what ilike '%cierre%'),'el asistente descubre el cierre con la misma función de la página');
select throws_ok('select public.day_close_v1()', '42501','day_close_forbidden','sin sesión no hay cierre');

insert into public.tenants(id,shop_name,timezone,is_active)
select pg_temp.k(n),'Banco de pruebas '||n,'America/Santiago',true from generate_series(1,2) n;
set local session_replication_role = replica;
insert into auth.users(id,instance_id,aud,role,email,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
select pg_temp.k(n),'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
       'fixture-'||n||'@example.invalid',now(),now(),'{}','{}' from generate_series(71,73) n;
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.k(n),pg_temp.k(case when n=72 then 2 else 1 end),'admin','{}',n<>73 from generate_series(71,73) n;
insert into public.company_settings(tenant_id,key,value) values(pg_temp.k(1),'agent_today_owner',pg_temp.k(71)::text);
insert into public.website_settings(tenant_id,key,value)
values(pg_temp.k(1),'business_hours_json','{"periods":[{"open":{"day":6,"time":"0900"},"close":{"day":6,"time":"1200"}},{"open":{"day":6,"time":"1300"},"close":{"day":6,"time":"1530"}},{"open":{"day":1,"time":"1030"},"close":{"day":1,"time":"1700"}}]}');
delete from public.workshop_calendar_days where tenant_id=pg_temp.k(1);
insert into public.workshop_calendar_days(tenant_id,day,closed,name,origin)
values (pg_temp.k(1),'2026-12-21',true,'Sin turno','workshop'),(pg_temp.k(1),'2026-12-12',true,'Sin turno','workshop');

insert into public.employees(id,tenant_id,first_name,last_name,status)
select pg_temp.k(n),pg_temp.k(1), 'Puesto',n::text,'active' from generate_series(11,12) n;
insert into public.attendances(tenant_id,employee_id,check_in,status)
select pg_temp.k(1),pg_temp.k(n),pg_temp.at_local('09:00'),'ongoing' from generate_series(11,12) n;
insert into public.customers(id,tenant_id,name,is_active) values(pg_temp.k(21),pg_temp.k(1),'Ficha sintética',true);
insert into public.mechanic_jobs(tenant_id,customer_id,job_number,job_type,workflow_kind,intake_kind,client_request,
                                 arrival_date,completed_at,delivered_at)
select pg_temp.k(1),pg_temp.k(21),'PG-C'||n,'service','service','bike','Ajuste',
       pg_temp.at_local('10:00'),case when n<=2 then pg_temp.at_local('11:00') end,
       case when n=1 then pg_temp.at_local('14:00') end from generate_series(1,3)n;

-- Mediana de las ocho aperturas anteriores: 200, 300, 400, 500, 600,
-- 700, 800, 0. El noveno sábado abierto queda fuera, igual que el cerrado.
insert into public.sales_payments(tenant_id,invoice_id,payment_method_id,amount,date,deleted_at)
select pg_temp.k(1),gen_random_uuid(),gen_random_uuid(),n*100,pg_temp.at_local('12:00',-7*n),null::timestamptz
  from generate_series(1,10)n where n<>9
union all select pg_temp.k(1),gen_random_uuid(),gen_random_uuid(),300,pg_temp.at_local('15:42'),null
union all select pg_temp.k(2),gen_random_uuid(),gen_random_uuid(),400,pg_temp.at_local('14:15'),null
union all select pg_temp.k(1),gen_random_uuid(),gen_random_uuid(),500,pg_temp.at_local('14:15'),now()
union all select pg_temp.k(1),gen_random_uuid(),gen_random_uuid(),600,pg_temp.at_local('00:00',1),null;
set local session_replication_role = origin;
select is(public.work_next_due_internal('day_close',pg_temp.at_local('13:00')), null::timestamptz,'sin ajuste queda apagado');
select is(public.day_close_run_internal(pg_temp.at_local('16:45')), '{"closed":0}'::jsonb,'apagado no escribe');
delete from public.work_wakeups where worker='day_close';
insert into public.company_settings(tenant_id,key,value) values(pg_temp.k(1),'day_close_mode','on');
select ok(exists(select from public.work_wakeups where worker='day_close'),'al encenderlo se programa');
select is(public.day_close_next_due_internal(pg_temp.at_local('12:30')),pg_temp.at_local('15:30'),'la pausa no cierra la jornada');
select is(public.day_close_next_due_internal(pg_temp.at_local('15:31')),pg_temp.at_local('16:30'),'con dos dentro se anuncia el tope');
delete from public.work_wakeups where worker='day_close';
update public.attendances set check_out=pg_temp.at_local('15:34'),status='completed' where employee_id=pg_temp.k(11);
select ok(exists(select from public.work_wakeups where worker='day_close' and source='write'),'una salida despierta al trabajador');
select is(public.day_close_run_internal(pg_temp.at_local('15:34')), '{"closed":0}'::jsonb,'una persona sigue dentro');
select is(public.day_close_run_internal(pg_temp.at_local('16:29')), '{"closed":0}'::jsonb,'la hora de espera no se acorta');
update public.attendances set check_out=pg_temp.at_local('16:07'),status='completed' where employee_id=pg_temp.k(12);
select is(public.day_close_run_internal(pg_temp.at_local('16:07')), '{"closed":1}'::jsonb,'salió la última');
select is((select reason from public.day_closes where tenant_id=pg_temp.k(1)), 'last_out','la causa es la última salida');
select is((select closed_at from public.day_closes where tenant_id=pg_temp.k(1)),pg_temp.at_local('16:07'),'hora de la foto');
select is((select summary->>'collected' from public.day_closes where tenant_id=pg_temp.k(1))::numeric,300::numeric,'el pago después del horario y antes de la salida cuenta');
select is((select summary->>'normal' from public.day_closes where tenant_id=pg_temp.k(1))::numeric,450::numeric,'mediana de ocho sábados abiertos, un voto por día');
select ok((select summary @> '{"received":3,"finished":2,"delivered":1,"payments":1,"incomplete":false,"next_day":"2026-12-26","next_opens_hm":"09:00"}' from public.day_closes where tenant_id=pg_temp.k(1)),
   'los hitos del taller, sin duplicar turnos, y la próxima apertura después del feriado');
select is((select count(*) from heard),1::bigint,'un solo timbre');
select ok(exists(select from public.day_closes d join public.erp_notifications n on n.id=d.notice_id
                    join heard h on h.notice=n.id and h.shop=d.tenant_id
    where n.type='day_closed' and n.title='Cerró el sábado · $300' and n.recipient_user_id=pg_temp.k(71)
      and n.route='/accounting/cash/day-close?day=2026-12-19' and n.data->>'day'='2026-12-19'),
    'campana, destinatario, cifra original y ruta del cierre');
update public.attendances set check_out=pg_temp.at_local('15:58') where employee_id=pg_temp.k(12);
select is(public.day_close_run_internal(pg_temp.at_local('16:20')), '{"closed":0}'::jsonb,'corregir la salida no cierra de nuevo');
select is((select count(*) from heard),1::bigint,'sin segundo aviso');

set local session_replication_role = replica;
-- Ya es domingo UTC. Para el taller sigue siendo sábado.
insert into public.sales_payments(tenant_id,invoice_id,payment_method_id,amount,date)
values(pg_temp.k(1),gen_random_uuid(),gen_random_uuid(),700,pg_temp.at_local('23:59'));
update public.mechanic_jobs set delivered_at=pg_temp.at_local('16:12') where tenant_id=pg_temp.k(1) and job_number='PG-C2';
set local session_replication_role = origin;
select pg_temp.sign_in(71);
set local role authenticated;
select ok(public.day_close_v1() @> '{"day":"2026-12-19","collected":1000,"payments":2,"delivered":2}', 'la página relee pagos y entregas aunque se anotaran después');
select is(public.day_close_v1('2026-12-19'),public.day_close_v1(),'por día y por último');
select throws_ok('select * from public.day_closes','42501',null,'la foto no se entrega como tabla');
reset role;
select pg_temp.sign_in(72);
set local role authenticated;
select is(public.day_close_v1('2026-12-19'),null::jsonb,'otro taller no ve la jornada');
reset role;
select pg_temp.sign_in(73);
select throws_ok('select public.day_close_v1()', '42501','day_close_forbidden','un perfil inactivo no lee Caja');
select is((select summary->>'payments' from public.day_closes where tenant_id=pg_temp.k(1)),'1','la foto quedó intacta');

-- Otra fecha no se vuelve un cierre por el solo paso del reloj.
select is(public.day_close_run_internal(pg_temp.at_local('19:00',1)), '{"closed":0}'::jsonb,'domingo cerrado con un pago');
insert into public.attendances(tenant_id,employee_id,check_in,status)
values(pg_temp.k(1),pg_temp.k(11),pg_temp.at_local('11:00',2),'ongoing');
select is(public.day_close_run_internal(pg_temp.at_local('19:00',2)), '{"closed":0}'::jsonb,'el cierre del calendario gana incluso a una marca');
select is(public.day_close_run_internal(pg_temp.at_local('16:45',7)), '{"closed":0}'::jsonb,'abierto sin actividad ni marcas');
select is(public.day_close_next_due_internal(pg_temp.at_local('16:45',7)),pg_temp.at_local('17:00',9),'el reloj sale del día vacío y espera al próximo turno');
update public.attendances set check_out=pg_temp.at_local('15:00',2), status='completed'
where employee_id=pg_temp.k(11) and check_out is null;
update public.company_settings set value='shadow' where tenant_id=pg_temp.k(1) and key='day_close_mode';
insert into public.attendances(tenant_id,employee_id,check_in,status)
values(pg_temp.k(1),pg_temp.k(11),pg_temp.at_local('11:00',9),'ongoing');
select is(public.day_close_run_internal(pg_temp.at_local('17:59',9)), '{"closed":0}'::jsonb,'con marca abierta espera');
select is(public.day_close_run_internal(pg_temp.at_local('18:00',9)), '{"closed":1}'::jsonb,'cierra en el minuto sesenta');
select is((select reason from public.day_closes where tenant_id=pg_temp.k(1) and day='2026-12-28'),'limit','explica la marca olvidada');
select ok((select notice_id is null from public.day_closes where tenant_id=pg_temp.k(1) and day='2026-12-28'),'shadow no deja aviso');
select is((select count(*) from heard),1::bigint,'shadow no suena');
update public.company_settings set value='on' where tenant_id=pg_temp.k(1) and key='day_close_mode';
select is(public.day_close_run_internal(pg_temp.at_local('18:30',9)), '{"closed":0}'::jsonb,'encender después de la foto no la reenvía');

-- Salida antes del horario y conteo en la ventana de Hoy.
insert into public.attendances(tenant_id,employee_id,check_in,check_out,status)
values(pg_temp.k(1),pg_temp.k(12),pg_temp.at_local('11:00',14),pg_temp.at_local('15:00',14),'completed');
select is(public.day_close_run_internal(pg_temp.at_local('15:29',14)), '{"closed":0}'::jsonb,'la salida temprana no adelanta el cierre');
set local session_replication_role = replica;
insert into public.cash_counts(tenant_id,cash_account_id,counted_at,counted_by,counted,expected,operation_key)
values(pg_temp.k(1),public.tenant_cash_account_internal(pg_temp.k(1)),pg_temp.at_local('14:00',14),pg_temp.k(71),1000,1000,'closing-fixture');
set local session_replication_role = origin;
select is(public.day_close_run_internal(pg_temp.at_local('15:30',14)), '{"closed":1}'::jsonb,'el cierre llega a la hora prevista');
select ok((select summary->'cash' @> '{"used":true,"counted":true,"difference":0}'
  from public.day_closes where tenant_id=pg_temp.k(1) and day='2027-01-02'),'conteo desde noventa minutos antes, como en Hoy');
-- Una vez por semana: el cierre sólo la pide si ya tocaba (20261230130000).
create function pg_temp.caja(p_dias integer) returns jsonb language sql as $$
  select public.day_close_cash_internal(pg_temp.k(1), pg_temp.at_local('19:00',14 + p_dias), pg_temp.at_local('19:00',14 + p_dias)) - 'last_at' - 'last_day'
$$;
select is(pg_temp.caja(3), '{"used":true,"counted":false,"difference":null,"due":false,"days":3}'::jsonb, 'contada hace tres días: no se pide');
select is(pg_temp.caja(7), '{"used":true,"counted":false,"difference":null,"due":true,"days":7}'::jsonb, 'a los siete, sí');
select is((select count(*) from heard),2::bigint,'un timbre por cada jornada en on');
delete from public.work_wakeups where worker='day_close';
update public.website_settings set value=value where key='business_hours_json' and tenant_id=pg_temp.k(1);
select ok(exists(select from public.work_wakeups where worker='day_close'),'el horario vuelve a programar la pasada');
delete from public.work_wakeups where worker='day_close';
delete from public.workshop_calendar_days where tenant_id=pg_temp.k(1) and day='2026-12-21';
select ok(exists(select from public.work_wakeups where worker='day_close'),'el calendario vuelve a programar la pasada');

-- La asistencia no es la única evidencia de apertura.
set local session_replication_role = replica;
insert into public.sales_payments(tenant_id,invoice_id,payment_method_id,amount,date)
values(pg_temp.k(1),gen_random_uuid(),gen_random_uuid(),700,pg_temp.at_local('11:30',16));
insert into public.mechanic_jobs(tenant_id,customer_id,job_number,job_type,workflow_kind,intake_kind,client_request,
                                 arrival_date,completed_at,delivered_at)
values(pg_temp.k(1),pg_temp.k(21),'PG-C4','service','service','bike','Ajuste',
       pg_temp.at_local('11:00',21),pg_temp.at_local('12:00',21),pg_temp.at_local('14:00',21));
set local session_replication_role = origin;
select is(public.day_close_run_internal(pg_temp.at_local('17:00',16)), '{"closed":1}'::jsonb,'basta un pago aunque no haya entrada');
select is(public.day_close_run_internal(pg_temp.at_local('15:30',21)), '{"closed":1}'::jsonb,'basta una entrega aunque no haya pago ni entrada');
select is((select count(*) from heard),4::bigint,'un solo timbre por cada día en on');

-- Estas mismas palabras quedan en la campana y el push.
create function pg_temp.words(p_data jsonb) returns text language sql as $$
  select n.title||' / '||n.body from public.day_close_notice_internal('2026-12-19',
   '{"delivered":0,"payments":0,"waiting":[],"later":[],"other":[],"next_day":"2026-12-21","cash":{"used":false}}'::jsonb || p_data) n
$$;
select is(pg_temp.words('{}'),'Cerró el sábado · sin cobros / Todo contestado.','no inventa caja, cobros ni entregas');
select is(pg_temp.words('{"payments":1,"collected":12345,"delivered":1,"waiting":[{}]}'),
 'Cerró el sábado · $12.345 / 1 entrega. Quedó 1 cliente sin respuesta.','singular');
select is(pg_temp.words('{"delivered":3,"waiting":[{},{},{},{}],"cash":{"used":true,"counted":false}}'),
 'Cerró el sábado · sin cobros / 3 entregas. Quedaron 4 clientes sin respuesta y la caja sin contar.','plural con caja pendiente');
select is(pg_temp.words('{"delivered":3,"cash":{"used":true,"counted":true,"difference":0}}'),
 'Cerró el sábado · sin cobros / 3 entregas. Todo contestado y la caja calza.','todo al día');
select is(pg_temp.words('{"later":[{},{}]}'),'Cerró el sábado · sin cobros / 2 quedaron para el lunes.','la decisión de dejar se cuenta aparte');
select is(pg_temp.words('{"cash":{"used":true,"counted":true,"difference":-500}}'),
 'Cerró el sábado · sin cobros / Todo contestado y faltan $500 en caja.','una diferencia real no se anuncia como cuadrada');
select is(pg_temp.words('{"other":[{"kind":"not_delivered"}]}'),
 'Cerró el sábado · sin cobros / 1 mensaje sin entregar.', 'un aviso rebotado no es todo contestado');
select is(pg_temp.words('{"later":[{}],"cash":{"used":true,"counted":false}}'),
 'Cerró el sábado · sin cobros / 1 quedó para el lunes y falta contar la caja.', 'una decisión y un conteo pendiente');
select ok(pg_temp.words('{"incomplete":true}') not like '%Todo contestado%', 'sin fuente no asegura que esté todo contestado');
select is(pg_temp.words('{"delivered":3,"cash":{"used":true,"counted":false,"due":false,"days":3}}'),
 'Cerró el sábado · sin cobros / 3 entregas. Todo contestado.','contada hace poco: el aviso no la nombra');
select is(pg_temp.words('{"delivered":3,"cash":{"used":true,"counted":false,"due":true,"days":20}}'),
 'Cerró el sábado · sin cobros / 3 entregas. Todo contestado y la caja lleva 20 días sin contar.','si ya tocaba, dice cuánto lleva');
select is(pg_temp.words('{"waiting":[{},{}],"cash":{"used":true,"counted":false,"due":true,"days":8}}'),
 'Cerró el sábado · sin cobros / Quedaron 2 clientes sin respuesta y la caja lleva 8 días sin contar.','también con clientes esperando');
select is(pg_temp.words('{"cash":{"used":true,"counted":false,"due":true,"days":null}}'),
 'Cerró el sábado · sin cobros / Todo contestado y falta contar la caja.','a quien nunca contó no le inventa días');

-- Ejercicio de extremo a extremo del reloj real, sin cambiar su hora y
-- sin ejecutar otras colas. Es mediodía en la zona fija del segundo taller.
delete from public.work_wakeups;
delete from public.work_runs;
update public.company_settings set value='off' where tenant_id=pg_temp.k(1) and key='day_close_mode';
update public.tenants set timezone='Etc/GMT'||(extract(hour from now() at time zone 'UTC')::int-12)::text
where id=pg_temp.k(2);
-- Los husos positivos de Etc/GMT llevan el signo explícito.
update public.tenants set timezone=replace(timezone,'GMT','GMT+')
where id=pg_temp.k(2) and timezone~'GMT[1-9]';
insert into public.website_settings(tenant_id,key,value)
select pg_temp.k(2),'business_hours_json',jsonb_build_object('periods',jsonb_agg(jsonb_build_object(
  'open',jsonb_build_object('day',d,'time','0900'),
  'close',jsonb_build_object('day',d,'time','1200'))))::text from generate_series(0,6)d
on conflict (tenant_id,key) do update set value=excluded.value;
delete from public.workshop_calendar_days where tenant_id=pg_temp.k(2);
insert into public.company_settings(tenant_id,key,value) values(pg_temp.k(2),'day_close_mode','shadow');
insert into public.employees(id,tenant_id,first_name,last_name,status)
values(pg_temp.k(19),pg_temp.k(2),'Puesto','19','active');
insert into public.attendances(tenant_id,employee_id,check_in,status)
values(pg_temp.k(2),pg_temp.k(19),clock_timestamp()-interval '2 hours','ongoing');
delete from public.work_wakeups where worker<>'day_close';
select is(public.run_due_work_v1(),1,'un solo trabajador para los cambios acumulados');
select ok(exists(select from public.work_wakeups where worker='day_close' and source='rearm'
   and due_at=public.day_close_next_due_internal(clock_timestamp())), 'dejó anunciado el minuto límite');
update public.attendances set check_out=now(),status='completed' where employee_id=pg_temp.k(19);
insert into public.work_wakeups(worker,source) values('day_close','heartbeat');
select is(public.run_due_work_v1(),1,'la defensa coincide con una salida real');
select ok(exists(select from public.day_closes where tenant_id=pg_temp.k(2) and reason='last_out'),
 'el reloj ejecutó el cierre por salida');
select ok(not exists (select from public.work_runs where worker='day_close' and (unannounced or error is not null)),
 'el respaldo de cinco minutos no encontró nada sin anunciar');
-- La antigua espera al minuto sesenta ya está en la lista. El reloj NO
-- duplica una alarma anterior que volverá a programar el día siguiente.
select ok(exists(select from public.work_wakeups where worker='day_close' and source='rearm'
   and due_at<=public.day_close_next_due_internal(clock_timestamp())), 'hay alarma antes o a la hora siguiente');
update public.work_wakeups set due_at=clock_timestamp() where worker='day_close' and source='rearm';
select is(public.run_due_work_v1(),0,'el límite obsoleto no ejecuta otro cierre');
select ok(exists(select from public.work_wakeups where worker='day_close' and source='rearm'
   and due_at=public.day_close_next_due_internal(clock_timestamp())), 'al vencer deja anunciado el siguiente día');
select * from finish();
rollback;
