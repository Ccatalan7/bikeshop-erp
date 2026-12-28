-- El estado de un trabajo es uno: el texto sale del elegido (20261228060000). Todo inventado.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(9);

insert into public.tenants (id, shop_name) values ('e2280000-0000-4000-8000-000000000001', 'Taller de un solo estado');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, triggers_delivery)
values ('e2280000-0000-4000-8000-000000000001', 'Pendiente', 'PENDIENTE', 'todo', 1, false),
       ('e2280000-0000-4000-8000-000000000001', 'En Pausa', 'EN_PAUSA', 'in_progress', 2, false),
       ('e2280000-0000-4000-8000-000000000001', 'Terminado', 'FINALIZADO', 'complete', 3, false),
       ('e2280000-0000-4000-8000-000000000001', 'Entregado', 'ENTREGADO', 'complete', 4, true)
on conflict (tenant_id, code) do nothing;
insert into public.customers (id, tenant_id, name) values ('e2280000-0000-4000-8000-000000000010', 'e2280000-0000-4000-8000-000000000001', 'Cliente');

create function pg_temp.st(p_code text) returns uuid language sql as $$
  select id from public.job_statuses where tenant_id = 'e2280000-0000-4000-8000-000000000001' and code = p_code $$;
create function pg_temp.says(p_job integer) returns text language sql as $$
  select job.status || ' ' || coalesce(status.code, '-') from public.mechanic_jobs job
    left join public.job_statuses status on status.id = job.status_id
   where job.id = ('e2280000-0000-4000-8000-00000000005' || p_job)::uuid $$;
create function pg_temp.make(p_job integer, p_text text, p_code text) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, client_request, status, status_id)
  values (('e2280000-0000-4000-8000-00000000005' || p_job)::uuid, 'e2280000-0000-4000-8000-000000000001',
          'e2280000-0000-4000-8000-000000000010', 'PG-EST-' || p_job, 'Regulación', p_text, pg_temp.st(p_code)) $$;

-- Nace.
select pg_temp.make(1, 'PENDIENTE', 'EN_PAUSA');
select is(pg_temp.says(1), 'EN_PAUSA EN_PAUSA', 'un estado propio del taller no nace como «Pendiente» en el texto');
select pg_temp.make(2, 'FINALIZADO', null);
select is(pg_temp.says(2), 'FINALIZADO FINALIZADO', 'el que trae sólo el texto toma su estado');
select pg_temp.make(3, 'ESTADO_QUE_NO_EXISTE', null);
select is(pg_temp.says(3), 'ESTADO_QUE_NO_EXISTE -', 'un texto sin estado se guarda igual: no se frena nada');

-- Cambia por un solo lado.
update public.mechanic_jobs set status_id = pg_temp.st('FINALIZADO') where id = 'e2280000-0000-4000-8000-000000000051';
select is(pg_temp.says(1), 'FINALIZADO FINALIZADO', 'cambiar el elegido cambia el texto');
select isnt((select completed_at from public.mechanic_jobs where id = 'e2280000-0000-4000-8000-000000000051'), null,
  'y las fechas ven el estado nuevo');
update public.mechanic_jobs set status = 'ENTREGADO' where id = 'e2280000-0000-4000-8000-000000000051';
select is(pg_temp.says(1), 'ENTREGADO ENTREGADO', 'cambiar el texto cambia el elegido');
select is((select count(*)::integer from public.mechanic_job_delivery_events where job_id = 'e2280000-0000-4000-8000-000000000051'), 1,
  'con una sola entrega');

-- Los dos a la vez y distintos: manda el elegido.
update public.mechanic_jobs set status = 'ENTREGADO', status_id = pg_temp.st('EN_PAUSA') where id = 'e2280000-0000-4000-8000-000000000052';
select is(pg_temp.says(2), 'EN_PAUSA EN_PAUSA', 'si dicen cosas distintas, vale el elegido');
update public.mechanic_jobs set notes = 'Llamar antes' where id = 'e2280000-0000-4000-8000-000000000052';
select is(pg_temp.says(2), 'EN_PAUSA EN_PAUSA', 'otro cambio no lo toca');

select * from finish();
rollback;
