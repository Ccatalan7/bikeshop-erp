-- 20261219072000. Igualdad de la respuesta completa, incluidos orden,
-- campos nulos omitidos, cuerpo, etiquetas y visibilidad. Datos sintéticos.
begin;
select no_plan();

-- Dos talleres, tres casillas, los siete tipos de vínculo y un registro ajeno.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.mail_id(n integer) returns uuid language sql immutable as $$
  select ('aa720000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.mail_id(n), 'Correo '||n, 'mail-'||n||'@example.invalid', 'America/Santiago', true
from generate_series(1,2) n;
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.mail_id(10+n), 'authenticated', 'authenticated',
  'mail-user-'||n||'@example.invalid', '', now(), '{}', '{}', now(), now()
from generate_series(1,3) n;
delete from public.user_profiles where user_id in (pg_temp.mail_id(11),pg_temp.mail_id(12),pg_temp.mail_id(13));
insert into public.user_profiles (user_id,tenant_id,role,permissions,is_active)
select pg_temp.mail_id(10+n),pg_temp.mail_id(n),'admin','{}',true from generate_series(1,2) n;

set local session_replication_role = replica;
insert into public.customers(id,tenant_id,name,phone,image_url) values
  (pg_temp.mail_id(31),pg_temp.mail_id(1),'Registro A','111111111','https://example.invalid/a'),
  (pg_temp.mail_id(32),pg_temp.mail_id(2),'Registro B','222222222','https://example.invalid/b');
insert into public.suppliers(id,tenant_id,name,email,image_url)
values (pg_temp.mail_id(33),pg_temp.mail_id(1),'Hexagonal','s@example.invalid','https://example.invalid/s');
insert into public.mechanic_jobs(id,tenant_id,customer_id,job_number,job_type,
  workflow_kind,intake_kind,status,approved_by_customer,client_request,total_cost)
values (pg_temp.mail_id(34),pg_temp.mail_id(1),pg_temp.mail_id(31),'PG-90501',
        'service','service','bike','PENDIENTE',false,'Revisión',1000);
insert into public.purchase_invoices(id,tenant_id,supplier_id,invoice_number,total,status,created_at)
values (pg_temp.mail_id(35),pg_temp.mail_id(1),pg_temp.mail_id(33),'40505',1000,'paid',now());
insert into public.online_orders(id,tenant_id,order_number,customer_name,customer_email,total,status,is_test)
values (pg_temp.mail_id(36),pg_temp.mail_id(1),'WEB-1','Registro A','c@example.invalid',1000,'pending',false);
insert into public.expenses(id,tenant_id,expense_number,document_number,created_at)
values (pg_temp.mail_id(37),pg_temp.mail_id(1),'GS-01',null,now());
insert into public.sales_invoices(id,tenant_id,invoice_number,total,balance,customer_id)
values (pg_temp.mail_id(38),pg_temp.mail_id(1),'V-01',1000,0,pg_temp.mail_id(31));
insert into public.mail_mailboxes(id,tenant_id,provider,address,is_active)
select pg_temp.mail_id(20+n),pg_temp.mail_id(case n when 2 then 2 else 1 end),
       'gmail','mailbox-'||n||'@example.invalid',n<>3
from generate_series(1,3) n;
insert into public.mail_messages(id,tenant_id,mailbox_id,provider_message_id,provider_thread_id,
  direction,kind,from_address,subject,body_text,received_at)
select pg_temp.mail_id(100+n),pg_temp.mail_id(case n when 4 then 2 else 1 end),
       pg_temp.mail_id(case n when 4 then 22 when 5 then 23 else 21 end),
       'message-'||n,'thread-'||n,'in',case n when 3 then 'review' else 'other' end,
       'from@example.invalid','Mensaje '||n,'Texto '||n,now()-make_interval(mins=>n)
from generate_series(1,5) n;
insert into public.mail_message_links(tenant_id,message_id,record_type,record_id,is_primary,source,confidence,created_at)
select pg_temp.mail_id(case msg when 104 then 2 else 1 end),pg_temp.mail_id(msg),kind,pg_temp.mail_id(link_id),
       main,'person',0.95,now()-make_interval(mins=>age)
from (values
  (101,'job',34,true,1), (101,'customer',31,false,2), (101,'supplier',33,false,3),
  (101,'purchase_invoice',35,false,4), (101,'online_order',36,false,5),
  (101,'expense',37,false,6), (101,'sales_invoice',38,false,7),
  (103,'customer',32,true,1), (104,'customer',32,true,1), (105,'supplier',33,true,1)
) links(msg,kind,link_id,main,age);
set local session_replication_role = origin;

create function pg_temp.as_staff(n integer) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub',pg_temp.mail_id(n)::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object(
    'sub',pg_temp.mail_id(n),'role','authenticated')::text,true);
end;
$$;
select pg_temp.as_staff(11);

-- Versiones SQL de 20261106200000 y 20261204040000 sólo para esta prueba.
create or replace function pg_temp.original_links(p_message_id uuid)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public
as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
    'type', l.record_type,
    'id', l.record_id,
    'primary', l.is_primary,
    'source', l.source,
    'confidence', l.confidence,
    'label', case l.record_type
      when 'job' then (select j.job_number from public.mechanic_jobs j where j.id = l.record_id and j.tenant_id = l.tenant_id)
      when 'customer' then (select c.name from public.customers c where c.id = l.record_id and c.tenant_id = l.tenant_id)
      when 'supplier' then (select s.name from public.suppliers s where s.id = l.record_id and s.tenant_id = l.tenant_id)
      when 'purchase_invoice' then (select 'Factura ' || pi.invoice_number from public.purchase_invoices pi where pi.id = l.record_id and pi.tenant_id = l.tenant_id)
      when 'online_order' then (select o.order_number from public.online_orders o where o.id = l.record_id and o.tenant_id = l.tenant_id)
      when 'expense' then (select 'Gasto ' || coalesce(e.document_number, e.expense_number) from public.expenses e where e.id = l.record_id and e.tenant_id = l.tenant_id)
    end,
    'detail', case l.record_type
      when 'job' then (select concat_ws(' · ', c.name, j.status)
                         from public.mechanic_jobs j left join public.customers c on c.id = j.customer_id and c.tenant_id = j.tenant_id
                        where j.id = l.record_id and j.tenant_id = l.tenant_id)
      when 'online_order' then (select concat_ws(' · ', o.customer_name, o.status) from public.online_orders o where o.id = l.record_id and o.tenant_id = l.tenant_id)
      when 'purchase_invoice' then (select concat_ws(' · ', s.name, pi.status) from public.purchase_invoices pi left join public.suppliers s on s.id = pi.supplier_id and s.tenant_id = pi.tenant_id where pi.id = l.record_id and pi.tenant_id = l.tenant_id)
    end,
    'image_url', case l.record_type
      when 'supplier' then (select s.image_url from public.suppliers s where s.id = l.record_id and s.tenant_id = l.tenant_id)
      when 'customer' then (select c.image_url from public.customers c where c.id = l.record_id and c.tenant_id = l.tenant_id)
    end
  )) order by l.is_primary desc, l.created_at), '[]'::jsonb)
    from public.mail_message_links l
   where l.message_id = p_message_id;
$$;

create or replace function pg_temp.original_message(p_message_id uuid, p_with_body boolean)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', m.id,
    'mailbox', (select mb.address from public.mail_mailboxes mb where mb.id = m.mailbox_id),
    'provider', (select mb.provider from public.mail_mailboxes mb where mb.id = m.mailbox_id),
    'provider_message_id', m.provider_message_id,
    'provider_folder_id', m.provider_folder_id,
    'thread', m.provider_thread_id,
    'direction', m.direction,
    'from_address', m.from_address,
    'from_name', m.from_name,
    'to', to_jsonb(m.to_addresses),
    'subject', m.subject,
    'snippet', m.snippet,
    'body_text', case when p_with_body then m.body_text end,
    'has_attachments', m.has_attachments,
    'attachments', m.attachments,
    'received_at', m.received_at,
    'read', (m.read_at is not null or m.provider_read),
    'archived', (m.archived_at is not null or (m.kind = 'promo' and m.received_at < now() - interval '7 days')),
    'archive_reason', m.archive_reason,
    'kind', m.kind,
    'kind_source', m.kind_source,
    'space', public.mail_space_internal(m.kind, m.sender_party_type),
    'party_type', m.sender_party_type,
    'party_id', m.sender_party_id,
    'party_label', m.sender_label,
    'facts', m.facts,
    'case_key', m.case_key,
    'links', pg_temp.original_links(m.id),
    'state', public.mail_message_state_internal(m.id)
  ))
    from public.mail_messages m
   where m.id = p_message_id;
$$;

-- Las dos proyecciones se contrastan con su SQL anterior. El mensaje de
-- referencia llama a los vínculos anteriores, sin pasar por el auxiliar nuevo.
select is((select count(*)::integer
  from pg_proc p join pg_language l on l.oid=p.prolang
  where p.oid='public.mail_links_json_internal(uuid)'::regprocedure
    and l.lanname='plpgsql' and p.provolatile='s' and p.prosecdef
    and 'search_path=pg_catalog, public'=any(p.proconfig)
    and not has_function_privilege('anon',p.oid,'execute')
    and not has_function_privilege('authenticated',p.oid,'execute')
    and not has_function_privilege('service_role',p.oid,'execute')),
  1, 'la lectura de vínculos guarda el plan y sigue siendo interna');

select is(public.mail_links_json_internal(pg_temp.mail_id(i)),
          pg_temp.original_links(pg_temp.mail_id(i)),
          'vínculos en el mismo orden para el correo '||i)
from generate_series(101,106) i;
select is(public.mail_message_json_internal(pg_temp.mail_id(i),body),
          pg_temp.original_message(pg_temp.mail_id(i),body),
          'mismo mensaje '||i||case when body then ' en detalle' else ' en lista' end)
from generate_series(101,106) i cross join (values(true),(false)) as requests(body);

select is((select array_agg(link->>'type' order by pos)
             from jsonb_array_elements(public.mail_links_json_internal(pg_temp.mail_id(101)))
               with ordinality as items(link,pos)),
          array['job','sales_invoice','expense','online_order','purchase_invoice','supplier','customer'],
          'primero el principal, luego los enlaces por fecha de creación');
select is(public.mail_links_json_internal(pg_temp.mail_id(102)),'[]'::jsonb,
          'sin vínculos se conserva la lista vacía');
select ok(not ((public.mail_links_json_internal(pg_temp.mail_id(103))->0)
                ?| array['label','detail','image_url']),
          'una referencia ajena no aporta nombre, detalle ni imagen');
select ok(not (public.mail_message_json_internal(pg_temp.mail_id(101),false) ? 'body_text'),
          'la bandeja no incorpora el cuerpo del mensaje');

-- Comparar también a través de las RPC visibles, en una sola conexión que
-- cambia de actor con los planes ya preparados.
set local role authenticated;
select is(public.mail_inbox_v2('inbox'),
          (select jsonb_agg(pg_temp.original_message(pg_temp.mail_id(i),false) order by i)
             from generate_series(101,103) i), 'la bandeja omite la casilla apagada y el otro taller');
select is(public.mail_inbox_v2('inbox',p_query=>'hexagonal'),
          jsonb_build_array(pg_temp.original_message(pg_temp.mail_id(101),false)),
          'una palabra que sólo aparece en un vínculo permite encontrar el correo');
select is(public.mail_record_messages_v1('supplier',pg_temp.mail_id(33)),
          jsonb_build_array(pg_temp.original_message(pg_temp.mail_id(101),false)),
          'los mensajes del registro también conservan sus vínculos');
select is(public.mail_message_v1(pg_temp.mail_id(101)),
          pg_temp.original_message(pg_temp.mail_id(101),true)||'{"case":[]}'::jsonb,
          'el detalle sí trae el cuerpo y conserva el caso');
select throws_ok('select public.mail_message_v1(pg_temp.mail_id(105))','P0002','mail_not_found',
                 'no se abre el mensaje de la casilla apagada');
select pg_temp.as_staff(12);
select is(public.mail_inbox_v2('inbox'),
          jsonb_build_array(pg_temp.original_message(pg_temp.mail_id(104),false)),
          'cambiar de taller en la misma conexión cambia la bandeja');
select throws_ok('select public.mail_message_v1(pg_temp.mail_id(101))','P0002','mail_not_found',
                 'el taller anterior deja de verse');
select pg_temp.as_staff(13);
select throws_ok('select public.mail_inbox_v2(''inbox'')','42501','mail_forbidden',
                 'sin personal habilitado no hay bandeja');
reset role;
select * from finish();
rollback;
