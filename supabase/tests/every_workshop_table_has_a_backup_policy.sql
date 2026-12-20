-- R-129. Ejercita las dos RPC de la app y la pérdida real por DELETE.
begin;
select no_plan();
do $local$
begin
  if exists (select 1 from vault.secrets) then raise exception 'local only'; end if;
end;
$local$;

select is_empty('select * from public.workshop_backup_policy_issues_internal()',
  'Cada tabla del taller tiene una decisión, razón y orden. Corregir workshop_backup_policy_internal() si falta una.');
select ok(not exists (
  select from public.workshop_backup_policy_internal() p
    left join public.workshop_backup_scope_internal() b using (table_name)
    left join public.workshop_restore_tables_internal() m using (table_name)
   where (b.table_name is not null) <> (p.disposition in ('restore', 'preserve'))
      or coalesce(m.policy in ('root','member','standalone'), false) <> (p.disposition = 'restore')
      or coalesce(m.policy = 'preserve', false) <> (p.disposition = 'preserve')
), 'Captura y mezcla cumplen la misma decisión, incluso en las claves transitorias');
select ok(not exists (
  select from pg_proc p cross join unnest(array['anon','authenticated','service_role']) role_name
   where p.pronamespace = 'public'::regnamespace and p.proname in
     ('workshop_backup_policy_internal','workshop_backup_policy_issues_internal',
      'workshop_backup_scope_internal','workshop_restore_tables_internal')
     and has_function_privilege(role_name, p.oid, 'execute')
), 'La aplicación sólo puede usar las entradas autorizadas');

-- El nombre parece de una familia excluida. No puede heredar esa decisión.
create table public.supplier_future_backup_probe (id uuid);
select is_empty('select * from public.workshop_backup_policy_issues_internal()', 'Sin taller no requiere clasificación');
alter table public.supplier_future_backup_probe add column tenant_id uuid;
select results_eq('select * from public.workshop_backup_policy_issues_internal()',
  $$values ('supplier_future_backup_probe'::text, 'sin clase'::text)$$,
  'Una columna de taller nueva obliga a decidir, aunque la tabla esté vacía');
drop table public.supplier_future_backup_probe;
create table public.workshop_future_partition (tenant_id uuid) partition by list(tenant_id);
select results_eq('select * from public.workshop_backup_policy_issues_internal()',
  $$values ('workshop_future_partition'::text, 'sin clase'::text)$$, 'También se comprueban tablas particionadas');
drop table public.workshop_future_partition;

create function pg_temp.k(n int) returns uuid language sql immutable as $$
  select ('ffbd0070-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create temp table answers(label text primary key, answer jsonb);
grant all on answers to authenticated;
create function pg_temp.answer(text) returns jsonb language sql as $$
  select answer from answers where label = $1
$$;
create function pg_temp.saved() returns uuid language sql as $$
  select (pg_temp.answer('backup')->>'backup_id')::uuid
$$;

select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
insert into public.tenants(id,shop_name) values (pg_temp.k(1),'Taller de prueba'), (pg_temp.k(2),'Otro taller de prueba');
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
  values (pg_temp.k(9),'authenticated','authenticated','backup-test@example.invalid','',now(),'{}','{}',now(),now());
insert into public.user_profiles(user_id,tenant_id,role) values (pg_temp.k(9),pg_temp.k(1),'admin');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.k(9),'role','authenticated')::text,true);
select set_config('request.jwt.claim.sub',pg_temp.k(9)::text,true);
select set_config('request.jwt.claim.role','authenticated',true);
insert into public.customers(id,tenant_id,name) values (pg_temp.k(10),pg_temp.k(1),'Contacto de prueba'),
  (pg_temp.k(12),pg_temp.k(1),'Contacto que se borra');
insert into public.loyalty(tenant_id,customer_id,points,tier)
  values (pg_temp.k(1),pg_temp.k(10),40,'bronze'), (pg_temp.k(1),pg_temp.k(12),700,'silver');
insert into public.bikes(id,tenant_id,customer_id,brand,model)
  values (pg_temp.k(11),pg_temp.k(1),pg_temp.k(10),'Prueba','Ruta');
insert into public.mechanic_jobs(id,tenant_id,bike_id,customer_id,status,client_request)
  select pg_temp.k(n),pg_temp.k(1),pg_temp.k(11),pg_temp.k(10),'EN_CURSO','Revisar la rueda'
  from generate_series(20,21) n;
-- Sólo para sembrar el chat. La pérdida y las dos recuperaciones usan las FK reales.
set local session_replication_role = replica;
insert into public.conversations(id,tenant_id,type,channel,title,status,created_by,counterparty_type,last_message_at)
  select pg_temp.k(n+30),pg_temp.k(n),'support','whatsapp','Chat de prueba','active',pg_temp.k(9),'customer',now()
    from generate_series(1,2) n;
insert into public.messages(tenant_id,conversation_id,sender_id,message_direction,type,content,created_at)
  values (pg_temp.k(1),pg_temp.k(31),pg_temp.k(9),'outbound','text','Llega el jueves 7',now());
set local session_replication_role = origin;
insert into public.job_part_tells(id,tenant_id,mechanic_job_id,conversation_id,promised_on,day_text,actor,created_at)
  select pg_temp.k(n+20),pg_temp.k(1),pg_temp.k(n),pg_temp.k(31),date '2027-01-07','jueves 7',pg_temp.k(9),now()
    from generate_series(20,21) n;
insert into public.wheel_builds(id,tenant_id,mechanic_job_id,bike_id,build_name,wheel_position,spoke_count,lacing_pattern,notes)
  select pg_temp.k(n),pg_temp.k(1),pg_temp.k(20),pg_temp.k(11),'Armado de prueba','rear',32,'3x','Medida guardada'
    from generate_series(51,52) n;
insert into public.wheel_builds(id,tenant_id,build_name,wheel_position,spoke_count,lacing_pattern)
  values (pg_temp.k(53),pg_temp.k(2),'Ajeno','front',32,'3x');
insert into public.maintenance_reminders(tenant_id,customer_id,bike_id,job_id,due_on,asked_via,asked_text)
  values(pg_temp.k(1),pg_temp.k(10),pg_temp.k(11),pg_temp.k(20),current_date+60,'person','Avisar para mantención');

set local role authenticated;
insert into answers values ('backup',public.create_backup(pg_temp.k(1),'Prueba de alcance','manual',null));
reset role;
select ok((pg_temp.answer('backup')->>'success')::boolean, 'El administrador genera el respaldo');
create temp table original as select jsonb_object_agg(table_name,content) as data from public.database_backup_parts where backup_id=pg_temp.saved();
select ok((select jsonb_array_length(data->'job_part_tells')=2
  and jsonb_array_length(data->'wheel_builds')=2
  and jsonb_array_length(data->'loyalty')=2
  and not (data->'wheel_builds' @> jsonb_build_array(jsonb_build_object('id',pg_temp.k(53))))
  and not data ?| array['maintenance_reminders','workshop_notice_document_tokens','workshop_customer_notices',
                       'mechanic_job_line_gate_deferrals','supplier_credentials','database_backups']
  from original), 'El respaldo contiene sólo el taller solicitado y ninguna orden de contacto ni credencial');

delete from public.job_part_tells where id=pg_temp.k(41); -- el trabajo 21 sigue vivo
delete from public.wheel_builds where id=pg_temp.k(51);
delete from public.mechanic_jobs where id=pg_temp.k(20);
select ok(not exists (select from public.job_part_tells where id=pg_temp.k(40))
  and not exists (select from public.maintenance_reminders where job_id=pg_temp.k(20))
  and exists (select from public.wheel_builds where id=pg_temp.k(52) and mechanic_job_id is null),
  'El borrado real pierde la promesa y el recordatorio, conserva la rueda y suelta su enlace');
update public.wheel_builds set notes='Medida corregida' where id=pg_temp.k(52);
delete from public.customers where id=pg_temp.k(12);
update public.loyalty set points=55 where customer_id=pg_temp.k(10);
select ok(not exists (select from public.loyalty where customer_id=pg_temp.k(12)),
  'Los puntos se borran con su cliente');

-- Una conversación de otro taller no puede completar el registro.
insert into public.database_backups(id,tenant_id,backup_name,backup_type,status,backup_data)
  select pg_temp.k(70),pg_temp.k(1),'Otro chat','manual','completed',
    jsonb_set(data,'{job_part_tells}',(select jsonb_agg(x || jsonb_build_object('conversation_id',pg_temp.k(32)))
      from jsonb_array_elements(data->'job_part_tells') x)) from original
  union all
  select pg_temp.k(71),pg_temp.k(1),'Formato anterior','manual','completed',data-'job_part_tells'-'wheel_builds'-'loyalty' from original
  union all
  select pg_temp.k(72),pg_temp.k(1),'Sin chat','manual','completed',
    jsonb_set(data,'{job_part_tells}',(select jsonb_agg(x || jsonb_build_object('conversation_id',pg_temp.k(99)))
      from jsonb_array_elements(data->'job_part_tells') x)) from original;
set local role authenticated;
insert into answers values
  ('wrong',public.restore_backup_merge_preflight(pg_temp.k(70),pg_temp.k(1))),
  ('refused',public.restore_backup_merge(pg_temp.k(70),pg_temp.k(1))),
  ('legacy',public.restore_backup_merge_preflight(pg_temp.k(71),pg_temp.k(1))),
  ('missing',public.restore_backup_merge_preflight(pg_temp.k(72),pg_temp.k(1))),
  ('preview',public.restore_backup_merge_preflight(pg_temp.saved(),pg_temp.k(1)));
reset role;
select ok(pg_temp.answer('wrong')#>>'{refusal,code}'='other_tenant_parent'
  and pg_temp.answer('wrong')#>>'{refusal,table}'='job_part_tells'
  and pg_temp.answer('refused')->>'error_code'='restore_merge_not_safe',
  'Vista previa y recuperación rechazan el chat de otro taller');
select ok((pg_temp.answer('legacy')->>'can_restore')::boolean, 'Siguen abriendo los respaldos que no traen las claves nuevas');
select ok(pg_temp.answer('missing')->'not_restored' @> '[{"table":"job_part_tells","reason":"parent_missing"}]',
  'Sin el chat se informa la omisión y no se inventa una promesa');
select ok((pg_temp.answer('preview')->>'can_restore')::boolean and
  pg_temp.answer('preview')->'restored' @> '[{"table":"job_part_tells","rows":1},{"table":"wheel_builds","rows":1},{"table":"loyalty","rows":1}]',
  'La consulta previa cuenta el armado, la promesa del trabajo perdido y los puntos del cliente');
select ok(not exists (select from public.mechanic_jobs where id=pg_temp.k(20))
  and not exists (select from public.job_part_tells where id=pg_temp.k(40))
  and not exists (select from public.wheel_builds where id=pg_temp.k(51)),
  'Ni el rechazo ni la consulta previa dejan filas escritas');

set local role authenticated;
insert into answers values ('apply',public.restore_backup_merge(pg_temp.saved(),pg_temp.k(1)));
reset role;
select ok((pg_temp.answer('apply')->>'success')::boolean
  and pg_temp.answer('preview')->'restored'=pg_temp.answer('apply')->'restored'
  and pg_temp.answer('preview')->'not_restored'=pg_temp.answer('apply')->'not_restored',
  'La mezcla hace exactamente lo anunciado');
select ok(exists (select from public.mechanic_jobs where id=pg_temp.k(20))
  and exists (select from public.job_part_tells t,original where t.id=pg_temp.k(40)
      and data->'job_part_tells' @> jsonb_build_array(to_jsonb(t)))
  and public.job_part_told_internal(pg_temp.k(1),pg_temp.k(20),'-infinity')->>'on'='2027-01-07',
  'El trabajo recupera la fecha comunicada y el lector la reconoce en el mensaje real');
select ok(exists (select from public.wheel_builds b,original where b.id=pg_temp.k(51)
                   and data->'wheel_builds' @> jsonb_build_array(to_jsonb(b)))
  and exists (select from public.wheel_builds where id=pg_temp.k(52) and notes='Medida corregida' and mechanic_job_id is null),
  'Vuelve completo el armado perdido. Una rueda viva no se sobrescribe ni se reasigna');
select results_eq($$select customer_id, points, tier from public.loyalty where tenant_id=pg_temp.k(1) order by customer_id$$,
  $$values (pg_temp.k(10),55,'bronze'::text), (pg_temp.k(12),700,'silver'::text)$$,
  'El cliente borrado vuelve con sus puntos y los de uno vivo quedan como están');
select ok(not exists (select from public.job_part_tells where id=pg_temp.k(41))
  and not exists (select from public.maintenance_reminders where job_id=pg_temp.k(20))
  and (select count(*)=1 from public.messages where conversation_id=pg_temp.k(31))
  and not exists (select from public.workshop_customer_notices where job_id=pg_temp.k(20)),
  'No vuelve la promesa borrada de un trabajo vivo, no se reactiva el permiso ni se mandan avisos');
set local role authenticated;
insert into answers values ('again',public.restore_backup_merge(pg_temp.saved(),pg_temp.k(1)));
reset role;
select ok((pg_temp.answer('again')->>'success')::boolean and pg_temp.answer('again')->>'changed_rows'='0',
  'Recuperar otra vez no duplica filas');
select * from finish();
rollback;
