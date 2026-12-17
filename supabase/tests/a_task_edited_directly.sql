begin;
select no_plan();

-- Una tarea corregida fuera de los comandos guarda su cambio (20261217150000). Antes el
-- rastro botaba la escritura entera. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('7a5c0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Directo', 'directo@example.invalid', 'America/Santiago', true);
insert into public.smart_tasks (id, tenant_id, title, task_kind, visibility, status, priority) values
  (pg_temp.id(2), pg_temp.id(1), 'Antes', 'task', 'team', 'pending', 'normal');

select lives_ok($$ update public.smart_tasks
     set title = 'Después', description = 'Con detalle', priority = 'high', due_date = now() + interval '1 day', version = version + 1
   where id = pg_temp.id(2) $$, 'se corrige el título, el detalle, la prioridad y la fecha');
select is((select title || ' · ' || priority::text from public.smart_tasks where id = pg_temp.id(2)), 'Después · high', 'y queda');
select is((select payload from public.smart_task_events where task_id = pg_temp.id(2) and event_type = 'details_updated'),
  '{"source": "direct", "fields": ["title", "description", "priority", "due_date"]}'::jsonb, 'con su rastro');
update public.smart_tasks set updated_at = now() where id = pg_temp.id(2);
select is((select count(*)::int from public.smart_task_events where task_id = pg_temp.id(2) and event_type = 'details_updated'),
  1, 'lo que no cambia nada no deja otro');

select * from finish();
rollback;
